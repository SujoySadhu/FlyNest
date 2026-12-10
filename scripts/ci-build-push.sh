#!/usr/bin/env bash
# One step of the FlyNest image pipeline for one service (ADR-0011).
# Usage, from the repository root:  scripts/ci-build-push.sh <build|scan|push> <service>
#   build  builds the image locally as flynest/<service>:<short commit>
#   scan   Trivy scan of that image; fails on any Critical vulnerability
#   push   pushes it to ECR with the same tag and prints the digest (needs AWS credentials)
set -euo pipefail

STEP="${1:?usage: ci-build-push.sh <build|scan|push> <service>}"
SERVICE="${2:?usage: ci-build-push.sh <build|scan|push> <service>}"
COMMIT="$(git rev-parse --short HEAD)"
LOCAL="flynest/${SERVICE}:${COMMIT}"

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
    echo "=== Scanning ${SERVICE}: the build stops on any Critical vulnerability"
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache \
      aquasec/trivy:0.77.0 image --quiet --scanners vuln --severity CRITICAL --exit-code 1 "$LOCAL"
    ;;

  push)
    REGION="us-east-1"
    REPO_NAME="trainee-30259-flynest-ecr-${SERVICE}"
    ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
    REMOTE="${ACCOUNT}.dkr.ecr.${REGION}.amazonaws.com/${REPO_NAME}:${COMMIT}"
    # Tags in ECR cannot be overwritten. If this commit is already there, there is nothing to do.
    if aws ecr describe-images --region "$REGION" --repository-name "$REPO_NAME" \
         --image-ids imageTag="$COMMIT" >/dev/null 2>&1; then
      echo "=== ${SERVICE}:${COMMIT} is already in ECR, skipped"
      exit 0
    fi
    echo "=== Pushing ${SERVICE}"
    docker tag "$LOCAL" "$REMOTE"
    docker push "$REMOTE"
    echo "=== Digest: $(docker inspect --format '{{index .RepoDigests 0}}' "$REMOTE")"
    ;;

  *)
    echo "usage: ci-build-push.sh <build|scan|push> <service>" >&2
    exit 1
    ;;
esac
