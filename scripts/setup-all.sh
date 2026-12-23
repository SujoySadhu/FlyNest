#!/usr/bin/env bash
# Build every FlyNest resource from code and bring the app back with one command, no manual steps.
# Run from the repository root in WSL:  ./scripts/setup-all.sh
# Needs, on the laptop and never in Git: the secrets/ folder, and ~/flynest-backup (the images
# and the data saved by destroy-all.sh). A new PROD server deploys the approved app by itself on first boot;
# later releases still need a person (ADR-0006).
# Steps: AWS (Terraform) -> images and data back into AWS -> new access keys -> dev and ops VMs
#        -> smoke test on PROD and DEV. The databases are restored after that, on the server: the
#        script prints the commands at the end.
# The very first build has no saved images yet:  ./scripts/setup-all.sh --first-build
# It builds AWS, the access keys and the ops VM, then stops. Jenkins builds the images next, and
# the dev VM and the PROD server follow when the images exist (Runbook section 2).
set -euo pipefail

case "${1:-}" in
  "")            FIRST_BUILD=false ;;
  --first-build) FIRST_BUILD=true ;;
  *)             echo "usage: setup-all.sh [--first-build]" >&2; exit 1 ;;
esac

PROFILE="flynest"
REGION="us-east-1"
BACKUP_DIR="$HOME/flynest-backup/images"
DATA_DIR="$HOME/flynest-backup"
BACKUP_BUCKET="trainee-30259-flynest-s3-backup"
RAW_BUCKET="trainee-30259-flynest-s3-data-raw"
SMOKE_VENV="$HOME/smoke-venv"
DEV_URL="http://192.168.56.10"

# Terraform stacks, oldest first: bootstrap creates the state bucket the others use.
STACKS=(
  infra/terraform/bootstrap
  infra/terraform/data-raw
  infra/terraform/prod
)

# Files that must exist before anything is built (all git-ignored, Runbook section 2.7).
REQUIRED_SECRETS=(
  secrets/prod/app.env
  secrets/prod/jwt-private.pem
  secrets/argocd/github-deploy-key
  secrets/dev/app.env
  secrets/jwt-private.pem
  secrets/jenkins/JENKINS_ADMIN_PASSWORD
  secrets/jenkins/github-deploy-key
  secrets/jenkins/cosign.key
  secrets/jenkins/COSIGN_PASSWORD
  secrets/jenkins/github-push-key
  secrets/grafana/admin-password
  secrets/databricks-token
)

aws_cli() { aws --profile "$PROFILE" --region "$REGION" "$@"; }
log() { echo "=== [$(date +%H:%M:%S)] $*"; }
started=$(date +%s)

# Try a command up to 5 times, 30 seconds apart (for example, a bucket name freed seconds ago).
retry() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if "$@"; then
      return 0
    fi
    echo "Attempt $attempt failed: $*" >&2
    sleep 30
  done
  return 1
}

# Push each saved image (DEV's and PROD's) back to ECR with its old tag.
# A saved image's digest is the sha256 checksum of its manifest.json. --preserve-digests makes
# skopeo stop rather than push anything under a different digest; then ECR is asked to confirm.
restore_images() {
  local auth registry dir repo digest tag url
  # skopeo keeps its login in this file; it must start as an empty JSON object, not an empty file.
  auth=$(mktemp)
  echo '{}' > "$auth"
  trap 'rm -f "$auth"' RETURN
  registry=$(terraform -chdir=infra/terraform/prod output -json ecr_repository_urls \
               | python3 -c 'import json, sys; print(next(iter(json.load(sys.stdin).values())).split("/")[0])')
  aws_cli ecr get-login-password | skopeo login --authfile "$auth" --username AWS --password-stdin "$registry"
  # One folder per saved image: $BACKUP_DIR/<repository>/<digest>/ (destroy-all.sh).
  for dir in "$BACKUP_DIR"/*/*/; do
    dir=${dir%/}
    repo=$(basename "$(dirname "$dir")")
    digest="sha256:$(sha256sum "$dir/manifest.json" | cut -d' ' -f1)"
    tag=$(cat "$dir.tag")
    url="$registry/$repo"
    if aws_cli ecr describe-images --repository-name "$repo" --image-ids "imageDigest=$digest" >/dev/null 2>&1; then
      echo "Already in ECR: $repo@$digest"
      continue
    fi
    skopeo copy --all --preserve-digests --authfile "$auth" "dir:$dir" "docker://$url:$tag"
    aws_cli ecr describe-images --repository-name "$repo" --image-ids "imageDigest=$digest" >/dev/null \
      || { echo "FAILED: $repo came back with a different digest" >&2; return 1; }
    echo "Restored: $repo:$tag ($digest)"
  done
}

# Copy the saved database backups and raw data back to S3, with the script that restores them.
upload_data() {
  if [ -d "$DATA_DIR/pg" ]; then
    aws_cli s3 sync "$DATA_DIR/pg/" "s3://$BACKUP_BUCKET/pg/" --only-show-errors
    echo "Database backups are back in S3"
  fi
  if [ -d "$DATA_DIR/raw" ]; then
    aws_cli s3 sync "$DATA_DIR/raw/" "s3://$RAW_BUCKET/" --only-show-errors
    echo "Raw data is back in S3: $(find "$DATA_DIR/raw" -type f | wc -l) files"
  fi
  aws_cli s3 cp scripts/restore-all.sh "s3://$BACKUP_BUCKET/tools/restore-all.sh" --only-show-errors
}

# New access key for a user that has none: the CI user (Jenkins) and the DEV pull user.
# The key goes straight from AWS into the git-ignored secrets/ folder and is never printed.
create_key_if_missing() {
  local user=$1 json_file=$2 count
  count=$(aws_cli iam list-access-keys --user-name "$user" --query 'length(AccessKeyMetadata)')
  if [ "$count" -gt 0 ]; then
    echo "$user already has an access key. Keeping it."
    return
  fi
  install -m 0600 /dev/null "$json_file"
  aws_cli iam create-access-key --user-name "$user" --output json > "$json_file"
  echo "New access key for $user saved under secrets/"
}

write_key_files() {
  python3 - <<'PY'
import json, os
def key(path):
    return json.load(open(path))["AccessKey"]
def write(path, text):
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write(text)
ci = key("secrets/jenkins/aws-ci-key.json")
write("secrets/jenkins/AWS_CI_ACCESS_KEY_ID", ci["AccessKeyId"])
write("secrets/jenkins/AWS_CI_SECRET_ACCESS_KEY", ci["SecretAccessKey"])
dev = key("secrets/dev/aws-ecr-pull.json")
write("secrets/dev/aws-ecr-pull",
      f"[default]\naws_access_key_id = {dev['AccessKeyId']}\naws_secret_access_key = {dev['SecretAccessKey']}\n")
PY
}

# Run the booking smoke test until it passes (up to 40 tries, 60 seconds apart):
# a new PROD server needs about 4 minutes to set itself up and about 15 to deploy the app.
smoke() {
  local name=$1 url=$2 verify=$3 attempt
  for attempt in $(seq 40); do
    if SMOKE_BASE_URL="$url" SMOKE_MAILPIT_URL='' SMOKE_VERIFY_TLS="$verify" \
         "$SMOKE_VENV/bin/python" tests/smoke/smoke_test.py; then
      log "$name smoke test passed"
      return 0
    fi
    echo "$name is not ready yet (try $attempt of 40). Waiting 60 seconds."
    sleep 60
  done
  echo "FAILED: the $name smoke test never passed" >&2
  return 1
}

# 1. Check the tools, the secrets and the saved images before changing anything.
for tool in aws terraform python3 skopeo vagrant.exe; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool (Runbook section 2.4)" >&2; exit 1; }
done
for file in "${REQUIRED_SECRETS[@]}"; do
  [ -s "$file" ] || { echo "Missing secret file: $file (Runbook section 2.7)" >&2; exit 1; }
done
if [ "$FIRST_BUILD" = false ]; then
  ls "$BACKUP_DIR"/*/*/manifest.json >/dev/null 2>&1 \
    || { echo "No saved images in $BACKUP_DIR. Use --first-build if none exist yet (Runbook section 2)." >&2; exit 1; }
fi
if [ ! -x "$SMOKE_VENV/bin/python" ]; then
  python3 -m venv "$SMOKE_VENV"
  "$SMOKE_VENV/bin/pip" install -q -r tests/smoke/requirements.txt
fi

# 2. Show where we are, then ask once.
account=$(aws_cli sts get-caller-identity --query Account --output text)
echo "Account: $account   Region: $REGION   Profile: $PROFILE"
read -rp "Type 'build' to create everything: " answer
[ "$answer" = "build" ] || { echo "Cancelled. Nothing was created."; exit 1; }

# 3. AWS: every stack in order. The PROD server is created after its secrets exist.
for stack in "${STACKS[@]}"; do
  log "Building: $stack"
  terraform -chdir="$stack" init -input=false
  retry terraform -chdir="$stack" apply -auto-approve -input=false
done
instance=$(terraform -chdir=infra/terraform/prod output -raw instance_id)
public_ip=$(terraform -chdir=infra/terraform/prod output -raw public_ip)

# 4. The images PROD and DEV run, back into ECR with the same digests.
if [ "$FIRST_BUILD" = false ]; then
  log "Copying the saved data back to S3"
  upload_data
  log "Restoring the saved images to ECR"
  restore_images
fi

# 5. New access keys for Jenkins and the DEV cluster (their old keys died with the users).
log "Creating access keys"
create_key_if_missing trainee-30259-flynest-ci secrets/jenkins/aws-ci-key.json
create_key_if_missing trainee-30259-flynest-dev-pull secrets/dev/aws-ecr-pull.json
write_key_files
sleep 15   # a new key takes a few seconds to work everywhere in AWS

# The first build stops here: without images, the dev cluster and PROD cannot start the app.
if [ "$FIRST_BUILD" = true ]; then
  log "Building the ops VM"
  (cd infra/vagrant && vagrant.exe up --provision ops)
  log "First part done. Next: build the images in Jenkins (Runbook section 2.9)"
  exit 0
fi

# 6. The laptop VMs. --provision re-runs their setup, so a running VM picks up the new keys.
#    dev comes first: Jenkins on ops starts building at once, and then needs a working DEV.
log "Building the dev and ops VMs"
(cd infra/vagrant && vagrant.exe up --provision dev ops)

# 7. The new PROD server deploys the app by itself on first boot (Argo CD syncs PROD by itself).
#    Wait for it with the smoke test, then check DEV the same way.
log "Waiting for PROD ($instance) to set itself up and deploy the app"
smoke PROD "https://$public_ip" false
smoke DEV "$DEV_URL" true

minutes=$(( ($(date +%s) - started) / 60 ))
log "Done in $minutes minutes. PROD: https://$public_ip   DEV: $DEV_URL"

# 8. The databases are new and empty. Restoring them is a step on the server itself (Runbook 13.3).
if run=$(python3 scripts/newest-backup.py "$DATA_DIR/pg" 2>/dev/null); then
  cat <<TEXT

Next: restore the databases from the saved run $run (Runbook 13.3).
Open a shell on the server:
  aws ssm start-session --profile $PROFILE --region $REGION --target $instance
On the server, when every application is Synced and Healthy:
  sudo kubectl -n argocd get applications
  sudo /snap/bin/aws s3 cp s3://$BACKUP_BUCKET/tools/restore-all.sh /tmp/restore-all.sh
  sudo bash /tmp/restore-all.sh $run
TEXT
fi
