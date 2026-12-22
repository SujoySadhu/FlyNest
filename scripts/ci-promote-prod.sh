#!/usr/bin/env bash
# Release to PROD, or roll PROD's images back, after my approval (T3.1.3, T4.2.3, ADR-0021).
# Run by the flynest-promote-prod job (Jenkinsfile.promote), never by flynest-build.
# Usage, from the repository root:  scripts/ci-promote-prod.sh <check|verify|update>
# ACTION=release (the default) or ACTION=rollback says what the job does.
#
# PROD's Argo CD follows the branch release/prod. Only this script moves that branch:
#   release   main moves to PROD: the commit DEV runs and tested, with exactly DEV's images.
#             Configuration (deploy/) and images are released together.
#   rollback  PROD's images go back to the ones before the last image release. Nothing else
#             changes: the commit is made on release/prod itself, so no waiting change of main
#             comes along, and DEV does not have to be healthy.
#
#   check   finds out what would change, and stops when it is not safe. Changes nothing.
#   verify  release: each new image must carry our Cosign signature.
#           rollback: each older image must still be in ECR. Needs the ECR login.
#   update  pushes the release commit. Needs PUSH_KEY and APPROVER. Runs only after the approval.
# Files in reports/ (kept with the build):
#   promote.base     the commit the release commit is made on; no such file = nothing to do
#   promote.images   one "<service> <image@digest>" line per image that changes in PROD
#   promote.summary  what the approval step shows
# Jenkins never changes a cluster: Argo CD on the PROD server deploys what release/prod says.
set -euo pipefail

STEP="${1:?usage: ci-promote-prod.sh <check|verify|update>}"
ACTION="${ACTION:-release}"
DEV_OVERLAY="deploy/overlays/dev"
PROD_OVERLAY="deploy/overlays/prod"
BASE="reports/promote.base"
LIST="reports/promote.images"
SUMMARY="reports/promote.summary"

case "$ACTION" in
  release | rollback) ;;
  *) echo "ACTION must be release or rollback, not '${ACTION}'" >&2; exit 1 ;;
esac

stop() {
  echo "=== $*: nothing is changed in PROD" >&2
  exit 1
}

# The images an overlay names in a given commit, as "<repository>@<digest>", one per line.
# "kustomize edit set image" always writes the digest line before the newName line.
images_in() {  # $1 commit, $2 overlay
  git show "$1:$2/kustomization.yaml" \
    | awk '$1 == "-" && $2 == "digest:" {digest = $3} $1 == "newName:" {print $2 "@" digest}' | sort -u
}

# The service an image belongs to: the repository name ends in "-ecr-<service>".
service_of() {
  local repository="${1%@*}"
  echo "${repository##*-ecr-}"
}

# Write the images that are in $1 but not in $2 (two sorted files) to the list.
write_list() {
  comm -23 "$1" "$2" | while read -r image; do
    echo "$(service_of "$image") $image"
  done > "$LIST"
}

# The image part of the summary: "<service>: <digest now> -> <new digest>".
show_images() {
  if [ ! -s "$LIST" ]; then
    echo "Images: no change"
    return
  fi
  echo "Images (PROD now -> new):"
  while read -r service image; do
    current="$(grep -F -- "-ecr-${service}@" reports/prod.images || echo "none@none")"
    echo "  ${service}: ${current#*@} -> ${image#*@}"
  done < "$LIST"
}

# Every Argo CD app in DEV must be Synced and Healthy, and the apps that read our repository
# must have deployed exactly the commit we want to release ($1).
check_dev_apps() {
  kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.source.repoURL}{" "}{.status.sync.revision}{" "}{.status.sync.status}{" "}{.status.health.status}{"\n"}{end}' \
    > reports/dev-apps.txt
  [ -s reports/dev-apps.txt ] || stop "No Argo CD app found in DEV"
  while read -r name repo revision sync health; do
    echo "=== DEV app ${name}: ${revision:0:7} ${sync} ${health}"
    [ "$sync $health" = "Synced Healthy" ] || stop "DEV app ${name} is not Synced and Healthy"
    case "$repo" in
      *SujoySadhu/FlyNest.git)
        [ "$revision" = "$1" ] \
          || stop "DEV app ${name} runs ${revision:0:7}, not the newest main ${1:0:7} (wait about 3 minutes)" ;;
    esac
  done < reports/dev-apps.txt
}

check_release() {
  export KUBECONFIG=/run/secrets/dev-kubeconfig
  local main
  main="$(git rev-parse origin/main)"

  if [ "$main" = "$PROD" ]; then
    echo "=== PROD already follows the newest main (${main:0:7}). Nothing to promote."
    exit 0
  fi
  # release/prod may only move forward along main, never sideways.
  git merge-base --is-ancestor "$PROD" "$main" \
    || stop "release/prod has a commit that main does not have (Runbook 9.7)"
  check_dev_apps "$main"

  # PROD gets DEV's images. Whatever PROD does not run yet is new, and is checked below.
  images_in "$main" "$DEV_OVERLAY" > reports/dev.images
  write_list reports/dev.images reports/prod.images

  # DEV must really run each new image, so PROD gets only what was tested in DEV.
  # booking-service, flight-service and web are Rollouts (T3.1.4), the rest Deployments.
  kubectl -n flynest get deployments,rollouts \
    -o jsonpath='{range .items[*]}{range .spec.template.spec.containers[*]}{.image}{"\n"}{end}{end}' \
    | sort -u > reports/dev-running.images
  while read -r service image; do
    grep -qxF "$image" reports/dev-running.images || stop "DEV does not run ${image}"
    echo "=== ${service}: DEV runs ${image#*@}"
  done < "$LIST"

  echo "$main" > "$BASE"
  {
    echo "RELEASE: PROD moves from ${PROD:0:7} to ${main:0:7}"
    echo "DEV: every app Synced and Healthy on ${main:0:7}"
    show_images
    echo "Files that change in PROD:"
    git diff --name-status "$PROD" "$main" -- deploy \
      ':(exclude)deploy/overlays/dev' ':(exclude)deploy/argocd/dev' > reports/promote.files
    if [ -s reports/promote.files ]; then sed 's/^/  /' reports/promote.files; else echo "  none"; fi
    echo "Commits since the last release:"
    git log --first-parent --format='  %h %s' "$PROD..$main"
  } > "$SUMMARY"
}

check_rollback() {
  local commit
  # Walk back through the commits that changed PROD's overlay, to the newest one with other images.
  for commit in $(git log --format=%H "$PROD" -- "$PROD_OVERLAY/kustomization.yaml"); do
    images_in "$commit" "$PROD_OVERLAY" > reports/older.images
    if ! cmp -s reports/older.images reports/prod.images; then
      write_list reports/older.images reports/prod.images
      echo "$PROD" > "$BASE"
      {
        echo "ROLLBACK: PROD's images go back to those of commit $(git log -1 --format='%h %s' "$commit")"
        show_images
        echo "Configuration: no change. Changes waiting on main stay there."
      } > "$SUMMARY"
      return
    fi
  done
  stop "No earlier images found in the history of release/prod"
}

case "$STEP" in
  check)
    git rev-parse --verify --quiet origin/release/prod > /dev/null \
      || stop "The branch release/prod does not exist (Runbook 9.7)"
    PROD="$(git rev-parse origin/release/prod)"
    images_in "$PROD" "$PROD_OVERLAY" > reports/prod.images
    "check_${ACTION}"
    cat "$SUMMARY"
    ;;

  verify)
    while read -r service image; do
      if [ "$ACTION" = "release" ]; then
        # Only images signed by our pipeline go to PROD: the same check as the build (ADR-0013).
        echo "=== ${service}: checking the signature with the public key in Git"
        cosign verify --key infra/cosign/cosign.pub "$image" > /dev/null
      else
        # ECR keeps the newest 10 images of each service, so an old one may be gone.
        echo "=== ${service}: checking that the older image is still in ECR"
        repository="${image%@*}"
        aws ecr describe-images --region us-east-1 --repository-name "${repository#*/}" \
          --image-ids "imageDigest=${image#*@}" > /dev/null
      fi
      echo "=== ${service}: OK"
    done < "$LIST"
    if [ ! -s "$LIST" ]; then
      echo "=== No new image: nothing to verify"
    elif [ "$ACTION" = "release" ]; then
      echo "Signatures of the new images: verified with infra/cosign/cosign.pub" >> "$SUMMARY"
    else
      echo "Older images: all still in ECR" >> "$SUMMARY"
    fi
    ;;

  update)
    : "${APPROVER:?APPROVER is set by the approval step}"
    mkdir -p "$HOME/.ssh"
    export GIT_SSH_COMMAND="ssh -i $PUSH_KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
    export GIT_AUTHOR_NAME="FlyNest Jenkins" GIT_AUTHOR_EMAIL="jenkins@flynest.invalid"
    export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

    git fetch origin "+refs/heads/main:refs/remotes/origin/main" \
      "+refs/heads/release/prod:refs/remotes/origin/release/prod"
    base="$(cat "$BASE")"
    prod="$(git rev-parse origin/release/prod)"

    # What was approved must still be true: nobody merged or released in the meantime.
    if [ "$ACTION" = "release" ]; then
      [ "$base" = "$(git rev-parse origin/main)" ] \
        || stop "main moved on after the check. Run the job again to see and approve the new state"
      # The ticket of the newest commit in this release that names one.
      ticket="$(git log --format=%s "$prod..$base" | sed -n 's/^refs #\([0-9][0-9]*\).*/\1/p' | sed -n 1p)"
    else
      [ "$base" = "$prod" ] || stop "release/prod moved on after the check. Run the job again"
      ticket=""
    fi
    ticket="${ticket:-664309}"
    services="$(cut -d' ' -f1 "$LIST" | tr '\n' ' ')"
    services="${services% }"

    git checkout -B ci-prod-release "$base"
    while read -r service image; do
      (cd "$PROD_OVERLAY" && kustomize edit set image "flynest/${service}=${image}")
    done < "$LIST"

    if [ "$ACTION" = "release" ]; then
      message="refs #${ticket} Promote ${base:0:7} to PROD: ${services:-configuration only}"
    else
      message="refs #${ticket} Roll back PROD: ${services}"
    fi
    # --allow-empty: a release without a new image also gets its commit, which names the approver.
    git commit --allow-empty -m "$message" -m "Approved by ${APPROVER} in ${BUILD_URL:-a Jenkins build}" \
      -- "$PROD_OVERLAY/kustomization.yaml"

    if [ "$ACTION" = "release" ]; then
      # --atomic: main and release/prod both move, or neither does. Never a forced push.
      git push --atomic origin HEAD:refs/heads/main HEAD:refs/heads/release/prod
    else
      # PROD first: this is the urgent part.
      git push origin HEAD:refs/heads/release/prod
    fi
    echo "=== release/prod is now $(git rev-parse --short HEAD): Argo CD on the PROD server deploys it"
    echo "    (within about 3 minutes while the server runs, 08:00-17:00 on working days)."

    if [ "$ACTION" = "rollback" ]; then
      # Record the rollback on main too, so that release/prod can move forward again later.
      rolled_back="$(git rev-parse HEAD)"
      git checkout -B ci-prod-rollback origin/main
      if git merge --no-ff -m "refs #${ticket} Record the PROD rollback ${rolled_back:0:7} on main" "$rolled_back" \
           && git push origin HEAD:refs/heads/main; then
        echo "=== The rollback is recorded on main"
      else
        echo "=== PROD is rolled back, but main could not be updated: merge release/prod into main" >&2
        echo "    with a pull request before the next release (Runbook 9.7)" >&2
        exit 1
      fi
    fi
    ;;

  *)
    echo "usage: ci-promote-prod.sh <check|verify|update>" >&2
    exit 1
    ;;
esac
