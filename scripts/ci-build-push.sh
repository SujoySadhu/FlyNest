#!/usr/bin/env bash
# One step of the FlyNest image pipeline for one service (ADR-0011, ADR-0012, ADR-0013).
# Usage, from the repository root:  scripts/ci-build-push.sh <build|scan|sbom|push|sign> <service>
#   build  builds the image locally as flynest/<service>:<short commit>
#   scan   Trivy: stops on any Critical vulnerability or any secret; High goes to a report
#   sbom   Syft: writes the image's software list (SPDX JSON) to reports/
#   push   pushes it to ECR with the same tag; writes <repository>@<digest> to reports/<service>.image
#   sign   signs that digest with Cosign, then checks the signature with the public key in Git
# push and sign need the ECR login; sign also needs COSIGN_KEY_FILE and COSIGN_PASSWORD.
set -euo pipefail

STEP="${1:?usage: ci-build-push.sh <build|scan|sbom|push|sign> <service>}"
SERVICE="${2:?usage: ci-build-push.sh <build|scan|sbom|push|sign> <service>}"
COMMIT="$(git rev-parse --short HEAD)"
LOCAL="flynest/${SERVICE}:${COMMIT}"
REGION="us-east-1"
REPO_NAME="trainee-30259-flynest-ecr-${SERVICE}"

case "$STEP" in
  build)
    echo "=== Building ${SERVICE} at commit ${COMMIT}"
    # --no-cache: the base images are pinned, so only a fresh build picks up new security fixes.
    # --provenance=false: push one image, not an image index with extra attestation objects.
    docker build --no-cache --provenance=false \
      --build-arg APP_VERSION="$COMMIT" \
      --build-arg GIT_COMMIT="$COMMIT" \
      --build-arg BUILD_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      -t "$LOCAL" "apps/${SERVICE}"
    ;;

  scan)
    # The rules are in ADR-0012. Reviewed exceptions, each with a reason and an end date: .trivyignore
    echo "=== ${SERVICE}: Critical vulnerabilities (the build stops on any)"
    trivy image --quiet --scanners vuln --severity CRITICAL \
      --ignorefile .trivyignore --exit-code 1 "$LOCAL"
    echo "=== ${SERVICE}: secrets baked into the image (the build stops on any)"
    trivy image --quiet --scanners secret --exit-code 1 "$LOCAL"
    echo "=== ${SERVICE}: High vulnerabilities, recorded for the triage table (they do not stop the build)"
    trivy image --quiet --scanners vuln --severity HIGH \
      --format table --output "reports/${SERVICE}-trivy-high.txt" "$LOCAL"
    echo "=== ${SERVICE}: High report saved as reports/${SERVICE}-trivy-high.txt"
    ;;

  sbom)
    echo "=== ${SERVICE}: SBOM (software bill of materials)"
    syft scan "docker:${LOCAL}" --quiet --output "spdx-json=reports/${SERVICE}-sbom.spdx.json"
    echo "=== ${SERVICE}: saved as reports/${SERVICE}-sbom.spdx.json"
    ;;

  push)
    ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
    REPO_URL="${ACCOUNT}.dkr.ecr.${REGION}.amazonaws.com/${REPO_NAME}"
    # Tags in ECR cannot be overwritten. If this commit is already there, there is nothing to push.
    if aws ecr describe-images --region "$REGION" --repository-name "$REPO_NAME" \
         --image-ids imageTag="$COMMIT" >/dev/null 2>&1; then
      echo "=== ${SERVICE}:${COMMIT} is already in ECR, push skipped"
    else
      echo "=== Pushing ${SERVICE}"
      docker tag "$LOCAL" "${REPO_URL}:${COMMIT}"
      docker push "${REPO_URL}:${COMMIT}"
    fi
    # The digest ECR holds for this tag: the exact image that is signed and deployed.
    DIGEST="$(aws ecr describe-images --region "$REGION" --repository-name "$REPO_NAME" \
                --image-ids imageTag="$COMMIT" --query 'imageDetails[0].imageDigest' --output text)"
    echo "${REPO_URL}@${DIGEST}" > "reports/${SERVICE}.image"
    echo "=== Digest: ${REPO_URL}@${DIGEST}"
    ;;

  sign)
    IMAGE="$(cat "reports/${SERVICE}.image")"
    # Up to 3 tries, 20 seconds apart. Cosign v3 stops with "409 createLogEntryConflict" when
    # the transparency log answers slowly and its own retry meets the entry it just wrote
    # (Cosign issue #4711; build #10, 14 Dec). Each try makes a new signature with the same key,
    # so a second try goes through. Nothing is weakened: every try uses our key and the public
    # log, and the check below still stops the build if the image is not signed.
    for attempt in 1 2 3; do
      # A digest already signed (the same commit built again) is not signed twice.
      if cosign verify --key infra/cosign/cosign.pub "$IMAGE" >/dev/null 2>&1; then
        echo "=== ${SERVICE} is signed"
        break
      fi
      echo "=== Signing ${IMAGE} (try ${attempt} of 3)"
      if cosign sign --yes --key "$COSIGN_KEY_FILE" "$IMAGE"; then
        break
      fi
      if [ "$attempt" -lt 3 ]; then
        echo "=== Signing failed; trying again in 20 seconds" >&2
        sleep 20
      fi
    done
    # The real gate: the build stops here unless the public key in Git verifies the signature.
    echo "=== ${SERVICE}: checking the signature with the public key in Git"
    cosign verify --key infra/cosign/cosign.pub "$IMAGE"
    ;;

  *)
    echo "usage: ci-build-push.sh <build|scan|sbom|push|sign> <service>" >&2
    exit 1
    ;;
esac
