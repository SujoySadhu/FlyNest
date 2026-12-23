#!/usr/bin/env bash
# Release the images of this build to DEV (T3.1.2, ADR-0006). Run by Jenkins on main only.
# Usage, from the repository root:  scripts/ci-deploy-dev.sh <update|wait|smoke>
#   update  writes the new digests into deploy/overlays/dev and pushes that commit to main.
#           Needs PUSH_KEY (the deploy key that may push) and the reports/<service>.image files.
#   wait    waits until Argo CD has deployed that commit and every changed service runs the
#           new digest. Uses /run/secrets/dev-kubeconfig: read-only access to DEV.
#   smoke   runs tests/smoke/smoke_test.py against DEV.
# Jenkins never changes the cluster: Argo CD deploys what Git says.
set -euo pipefail

STEP="${1:?usage: ci-deploy-dev.sh <update|wait|smoke>}"
OVERLAY="deploy/overlays/dev"
DEV_URL="http://192.168.56.10"

# The DEV deployments that run a service's image. booking-service's image also runs hold-expiry.
deployments_of() {
  if [ "$1" = "booking-service" ]; then
    echo "booking-service hold-expiry"
  else
    echo "$1"
  fi
}

# booking-service, flight-service and web are Argo Rollouts: they are released as a canary
# (T3.1.4, ADR-0014). The other services are Deployments.
kind_of() {
  case "$1" in
    booking-service|flight-service|web) echo "rollout" ;;
    *) echo "deployment" ;;
  esac
}

# Only services that DEV runs are released. data-generator is built but not deployed.
in_overlay() {
  grep -q "name: flynest/$1\$" "$OVERLAY/kustomization.yaml"
}

case "$STEP" in
  update)
    # Push over SSH with the deploy key that has write access (github-push-key).
    # accept-new: trust GitHub's host key on the first connection, then keep it (as Jenkins does).
    mkdir -p "$HOME/.ssh"
    export GIT_SSH_COMMAND="ssh -i $PUSH_KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"

    # The ticket of the commit that started this build, so the release commit refers to it too.
    ISSUE="$(git log -1 --format=%s "$GIT_COMMIT" | sed -n 's/^refs #\([0-9][0-9]*\).*/\1/p')"
    ISSUE="${ISSUE:-660041}"
    SHORT="$(git rev-parse --short "$GIT_COMMIT")"

    # Someone may push to main while this build runs. Then our push is refused, so we start
    # again from the newest main: up to 3 times.
    for attempt in 1 2 3; do
      git fetch origin main
      git checkout -B ci-dev-release origin/main

      released=""
      for service in $SERVICES; do
        if ! in_overlay "$service"; then
          echo "=== ${service}: not deployed in DEV, skipped"
          continue
        fi
        IMAGE="$(cat "reports/${service}.image")"
        echo "=== ${service}: ${IMAGE}"
        (cd "$OVERLAY" && kustomize edit set image "flynest/${service}=${IMAGE}")
        released="$released $service"
      done

      if git diff --quiet -- "$OVERLAY"; then
        echo "=== DEV already has these digests: nothing to commit"
        git rev-parse HEAD > reports/dev-release.commit
        exit 0
      fi

      git -c user.name="FlyNest Jenkins" -c user.email="jenkins@flynest.invalid" \
        commit -m "refs #${ISSUE} Release ${SHORT} to DEV:${released}" -- "$OVERLAY/kustomization.yaml"
      if git push origin HEAD:main; then
        git rev-parse HEAD > reports/dev-release.commit
        echo "=== Pushed $(git rev-parse --short HEAD) to main: Argo CD deploys it to DEV"
        exit 0
      fi
      echo "=== main moved on while this build ran (attempt ${attempt}); trying again" >&2
      sleep 5
    done
    echo "=== Could not push the DEV release after 3 attempts" >&2
    exit 1
    ;;

  wait)
    export KUBECONFIG=/run/secrets/dev-kubeconfig
    TARGET="$(cat reports/dev-release.commit)"
    echo "=== Waiting for Argo CD to deploy commit ${TARGET:0:7} to DEV (at most 15 minutes)"
    # Argo CD checks Git about every 3 minutes, then rolls out the new pods.
    for try in $(seq 1 90); do
      STATE="$(kubectl -n argocd get application flynest \
                 -o jsonpath='{.status.sync.revision} {.status.sync.status} {.status.health.status}')"
      read -r revision sync health <<< "$STATE"
      echo "    ${revision:0:7} ${sync} ${health}"
      if [ "$revision" = "$TARGET" ] && [ "$sync" = "Synced" ] && [ "$health" = "Healthy" ]; then
        break
      fi
      # A canary that failed its check is rolled back by Argo Rollouts, and Argo CD shows the app as
      # Degraded. Waiting longer would not change that, so the build stops at once (Runbook 4.5).
      if [ "$revision" = "$TARGET" ] && [ "$health" = "Degraded" ]; then
        echo "=== DEV is Degraded: a release failed, most likely a canary check (Runbook 4.5)" >&2
        kubectl -n flynest get rollouts,analysisruns 2>/dev/null || true
        exit 1
      fi
      if [ "$try" -eq 90 ]; then
        echo "=== DEV did not reach commit ${TARGET:0:7}, Synced and Healthy within 15 minutes" >&2
        exit 1
      fi
      sleep 10
    done

    # Proof that DEV runs exactly the digests this build pushed and signed.
    for service in $SERVICES; do
      if ! in_overlay "$service"; then
        continue
      fi
      IMAGE="$(cat "reports/${service}.image")"
      for deployment in $(deployments_of "$service"); do
        kind="$(kind_of "$deployment")"
        if [ "$kind" = "rollout" ]; then
          # Argo CD reports Healthy only after the canary has passed every step, so this
          # only confirms it: Healthy means the new version took over.
          PHASE="$(kubectl -n flynest get rollout "$deployment" -o jsonpath='{.status.phase}')"
          if [ "$PHASE" != "Healthy" ]; then
            echo "=== ${deployment}: the canary release is ${PHASE}, not Healthy (Runbook 4.5)" >&2
            exit 1
          fi
        else
          kubectl -n flynest rollout status "deployment/${deployment}" --timeout=300s
        fi
        RUNNING="$(kubectl -n flynest get "$kind" "$deployment" \
                     -o jsonpath='{.spec.template.spec.containers[0].image}')"
        if [ "$RUNNING" != "$IMAGE" ]; then
          echo "=== ${deployment} runs ${RUNNING}, expected ${IMAGE}" >&2
          exit 1
        fi
        echo "=== ${deployment} runs the new digest. Pods and the image they pulled:"
        kubectl -n flynest get pods -l "app=${deployment}" \
          -o jsonpath='{range .items[*]}    {.metadata.name} {.status.containerStatuses[0].imageID}{"\n"}{end}'
      done
    done
    ;;

  smoke)
    # The same smoke test as after a rebuild (Runbook 13.3), in a throw-away Python container.
    # Mailpit is not reachable from outside DEV, so its check is skipped (SMOKE_MAILPIT_URL empty).
    # Up to 3 tries, 30 seconds apart: the new pods may still be warming up.
    for try in 1 2 3; do
      echo "=== Smoke test against ${DEV_URL} (try ${try})"
      container="$(docker create --workdir /smoke \
        -e SMOKE_BASE_URL="$DEV_URL" -e SMOKE_MAILPIT_URL= -e SMOKE_VERIFY_TLS=true \
        python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 \
        sh -c "pip install --no-cache-dir --quiet --root-user-action=ignore -r requirements.txt && python smoke_test.py")"
      docker cp tests/smoke/. "$container:/smoke"
      result=0
      docker start --attach "$container" || result=$?
      docker rm "$container" >/dev/null
      if [ "$result" -eq 0 ]; then
        echo "=== DEV smoke test passed"
        exit 0
      fi
      sleep 30
    done
    echo "=== DEV smoke test FAILED" >&2
    exit 1
    ;;

  *)
    echo "usage: ci-deploy-dev.sh <update|wait|smoke>" >&2
    exit 1
    ;;
esac
