#!/usr/bin/env bash
# Build, scan and push one FlyNest image to ECR, tagged with the short Git commit (ADR-0011).
# Usage, from the repository root:  scripts/ci-build-push.sh <service>
# Needs Docker and AWS credentials that can push to ECR (Jenkins provides both).
set -euo pipefail

SERVICE="${1:?usage: ci-build-push.sh <service>}"
REGION="us-east-1"
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
REPO_NAME="trainee-30259-flynest-ecr-${SERVICE}"
IMAGE="${ACCOUNT}.dkr.ecr.${REGION}.amazonaws.com/${REPO_NAME}"
COMMIT="$(git rev-parse --short HEAD)"
CREATED="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Tags in ECR cannot be overwritten. If this commit is already there, there is nothing to do.
if aws ecr describe-images --region "$REGION" --repository-name "$REPO_NAME" \
     --image-ids imageTag="$COMMIT" >/dev/null 2>&1; then
  echo "=== ${SERVICE}:${COMMIT} is already in ECR, skipped"
  exit 0
fi

echo "=== Building ${SERVICE} at commit ${COMMIT}"
# --no-cache: the base images are pinned, so only a fresh build picks up new security fixes.
# --provenance=false: push one image, not an image index with extra attestation objects
# (they would fill the "keep the last 10" ECR rule three times faster).
docker build --no-cache --provenance=false \
  --build-arg APP_VERSION="$COMMIT" \
  --build-arg GIT_COMMIT="$COMMIT" \
  --build-arg BUILD_TIME="$CREATED" \
  -t "${IMAGE}:${COMMIT}" "apps/${SERVICE}"

echo "=== Scanning ${SERVICE}: the build stops on any Critical vulnerability"
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache \
  aquasec/trivy:0.77.0 image --quiet --scanners vuln --severity CRITICAL --exit-code 1 \
  "${IMAGE}:${COMMIT}"

echo "=== Pushing ${SERVICE}"
docker push "${IMAGE}:${COMMIT}"
echo "=== Digest: $(docker inspect --format '{{index .RepoDigests 0}}' "${IMAGE}:${COMMIT}")"
