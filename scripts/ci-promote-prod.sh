#!/usr/bin/env bash
# Promote to PROD exactly the images DEV runs (T3.1.3, ADR-0011, ADR-0006).
# Run by the flynest-promote-prod job (Jenkinsfile.promote), never by flynest-build.
# Usage, from the repository root:  scripts/ci-promote-prod.sh <check|verify|update>
#   check   lists the images DEV runs that PROD does not run yet, after proving that DEV really
#           runs them and is Synced and Healthy. Uses /run/secrets/dev-kubeconfig (read-only).
#   verify  checks the Cosign signature of each of those images with the public key in Git.
#           Needs the ECR login.
#   update  writes those digests into deploy/overlays/prod and pushes that commit to main.
#           Needs PUSH_KEY and APPROVER. Runs only after the approval step.
# Files in reports/ (kept with the build):
#   promote.images   one "<service> <image@digest>" line per image to promote
#   promote.summary  what the approval step shows
# Jenkins never changes a cluster: Argo CD on the PROD server deploys what Git says.
set -euo pipefail

STEP="${1:?usage: ci-promote-prod.sh <check|verify|update>}"
DEV_OVERLAY="deploy/overlays/dev"
PROD_OVERLAY="deploy/overlays/prod"
LIST="reports/promote.images"
SUMMARY="reports/promote.summary"

# Every image an overlay deploys, as "<repository>@<digest>", one per line.
# kustomize build renders the overlay the same way Argo CD does (bootstrap.sh, step 6).
images_of() {
  kustomize build --load-restrictor LoadRestrictionsNone "$1" \
    | grep -oE '[^ ]+\.amazonaws\.com/[^ ]+@sha256:[0-9a-f]+' | sort -u
}

# The service an image belongs to: the repository name ends in "-ecr-<service>".
service_of() {
  local repository="${1%@*}"
  echo "${repository##*-ecr-}"
}

case "$STEP" in
  check)
    export KUBECONFIG=/run/secrets/dev-kubeconfig

    # The DEV release in Git: the last commit that changed the DEV overlay.
    git log -1 --format='%H' -- "$DEV_OVERLAY" > reports/promote.dev-commit
    DEV_RELEASE="$(git log -1 --format='%h %s' -- "$DEV_OVERLAY")"

    # Images in DEV that PROD does not run yet. comm -23 keeps the lines only in the first list.
    images_of "$DEV_OVERLAY" > reports/dev.images
    images_of "$PROD_OVERLAY" > reports/prod.images
    comm -23 reports/dev.images reports/prod.images | while read -r image; do
      echo "$(service_of "$image") $image"
    done > "$LIST"

    if [ ! -s "$LIST" ]; then
      echo "=== PROD already runs every image DEV runs. Nothing to promote."
      exit 0
    fi

    # DEV must be Synced and Healthy...
    STATE="$(kubectl -n argocd get application flynest \
               -o jsonpath='{.status.sync.status} {.status.health.status}')"
    echo "=== DEV in Argo CD: ${STATE}"
    if [ "$STATE" != "Synced Healthy" ]; then
      echo "=== DEV is not Synced and Healthy: nothing is promoted" >&2
      exit 1
    fi
    # ...and must really run each image, so PROD gets only what was tested in DEV.
    # booking-service, flight-service and web are Rollouts (T3.1.4), the rest Deployments.
    kubectl -n flynest get deployments,rollouts \
      -o jsonpath='{range .items[*]}{range .spec.template.spec.containers[*]}{.image}{"\n"}{end}{end}' \
      | sort -u > reports/dev-running.images
    while read -r service image; do
      if ! grep -qxF "$image" reports/dev-running.images; then
        echo "=== DEV does not run ${image}: nothing is promoted" >&2
        exit 1
      fi
      echo "=== ${service}: DEV runs ${image#*@}"
    done < "$LIST"

    # What the approval step shows.
    {
      echo "DEV release in Git: ${DEV_RELEASE}"
      echo "DEV state: Synced and Healthy, running every image below."
      echo "Images to promote (PROD now -> new, from DEV):"
      while read -r service image; do
        current="$(grep -F -- "-ecr-${service}@" reports/prod.images || echo "none@none")"
        echo "  ${service}: ${current#*@} -> ${image#*@}"
      done < "$LIST"
    } > "$SUMMARY"
    cat "$SUMMARY"
    ;;

  verify)
    # Only images signed by our pipeline go to PROD: the same check as the build (ADR-0013).
    while read -r service image; do
      echo "=== ${service}: checking the signature with the public key in Git"
      cosign verify --key infra/cosign/cosign.pub "$image" > /dev/null
      echo "=== ${service}: signature verified"
    done < "$LIST"
    echo "Signatures: verified with infra/cosign/cosign.pub" >> "$SUMMARY"
    ;;

  update)
    : "${APPROVER:?APPROVER is set by the approval step}"
    mkdir -p "$HOME/.ssh"
    export GIT_SSH_COMMAND="ssh -i $PUSH_KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"

    # The promotion commit refers to the ticket of the DEV release it promotes.
    DEV_COMMIT="$(cat reports/promote.dev-commit)"
    ISSUE="$(git log -1 --format=%s "$DEV_COMMIT" | sed -n 's/^refs #\([0-9][0-9]*\).*/\1/p')"
    ISSUE="${ISSUE:-660042}"
    DEV_SHORT="$(git rev-parse --short "$DEV_COMMIT")"
    SERVICES="$(cut -d' ' -f1 "$LIST" | tr '\n' ' ')"

    # Someone may push to main meanwhile (a DEV release, for example). Then our push is refused,
    # so we start again from the newest main: up to 3 times. The digests stay the approved ones.
    for attempt in 1 2 3; do
      git fetch origin main
      git checkout -B ci-prod-release origin/main
      while read -r service image; do
        (cd "$PROD_OVERLAY" && kustomize edit set image "flynest/${service}=${image}")
      done < "$LIST"

      if git diff --quiet -- "$PROD_OVERLAY"; then
        echo "=== PROD already has these digests in Git: nothing to commit"
        exit 0
      fi

      git -c user.name="FlyNest Jenkins" -c user.email="jenkins@flynest.invalid" \
        commit -m "refs #${ISSUE} Promote ${DEV_SHORT} to PROD: ${SERVICES% }" \
               -m "Approved by ${APPROVER} in ${BUILD_URL:-a Jenkins build}" \
        -- "$PROD_OVERLAY/kustomization.yaml"
      if git push origin HEAD:main; then
        echo "=== Pushed $(git rev-parse --short HEAD) to main: Argo CD on the PROD server deploys it"
        echo "    (within about 3 minutes while the server runs, 08:00-17:00 on working days)."
        exit 0
      fi
      echo "=== main moved on while this build ran (attempt ${attempt}); trying again" >&2
      sleep 5
    done
    echo "=== Could not push the PROD promotion after 3 attempts" >&2
    exit 1
    ;;

  *)
    echo "usage: ci-promote-prod.sh <check|verify|update>" >&2
    exit 1
    ;;
esac
