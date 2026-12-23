#!/usr/bin/env bash
# Destroy every FlyNest resource with one command, then prove nothing is left.
# Run from the repository root in WSL:
#   ./scripts/destroy-all.sh           before a rebuild: first saves what setup-all.sh needs
#   ./scripts/destroy-all.sh --final   at handover: also revokes the Databricks token
# Destroys: the three Terraform stacks (everything in AWS) and the dev and ops VMs.
# Keeps on the laptop, never in Git: the secrets/ folder and ~/flynest-backup (the saved images
# of both overlays, DEV and PROD; the database backups; the raw data of the daily export).
set -euo pipefail

PROFILE="flynest"
REGION="us-east-1"
OWNER="trainee-30259"
PROJECT="flynest"
SECRET_PATH="/trainee-30259/flynest"
TOKEN_PARAM="$SECRET_PATH/prod/databricks-token"   # the token PROD uses; the entry without "prod" can be older
TOKEN_FILE="secrets/databricks-token"
DATABRICKS_HOST="https://dbc-5778f818-1694.cloud.databricks.com"   # workspace address (not a secret)
BACKUP_DIR="$HOME/flynest-backup/images"
DATA_DIR="$HOME/flynest-backup"
BACKUP_BUCKET="trainee-30259-flynest-s3-backup"
RAW_BUCKET="trainee-30259-flynest-s3-data-raw"

# Terraform stacks, newest first: later stacks depend on earlier ones.
# bootstrap holds the state bucket, so it is always destroyed last.
STACKS=(
  infra/terraform/prod
  infra/terraform/data-raw
  infra/terraform/bootstrap
)

FINAL=false
if [ "${1:-}" = "--final" ]; then
  FINAL=true
fi

aws_cli() { aws --profile "$PROFILE" --region "$REGION" "$@"; }
log() { echo "=== [$(date +%H:%M:%S)] $*"; }

# The images DEV and PROD run: one "repository-url digest" line each, read from both overlays.
# DEV can run a newer image than PROD (a release not promoted yet), so both are saved.
# Each overlay lists its images as "name", "newName" and "digest" lines, in any order.
deployed_images() {
  python3 - deploy/overlays/dev/kustomization.yaml deploy/overlays/prod/kustomization.yaml <<'PY'
import re, sys
found = set()
for path in sys.argv[1:]:
    images = open(path).read().split("images:", 1)[1]
    for item in re.split(r"\n\s*- ", images):
        url = re.search(r"newName: (\S+)", item)
        digest = re.search(r"digest: (sha256:[0-9a-f]+)", item)
        if url and digest:
            found.add((url.group(1), digest.group(1)))
for url, digest in sorted(found):
    print(url, digest)
PY
}

# Save each deployed image to the laptop with skopeo, byte for byte, so setup-all.sh can push
# back exactly the same digests. The ECR login lives in a temporary file, deleted at the end.
# One folder per image: $BACKUP_DIR/<repository>/<digest>/, and its tag in <digest>.tag next to it.
#   --all               keep the whole image, including an "image index" (the small wrapper file
#                       docker buildx adds). Without it only the image inside is saved, and its
#                       digest is different from the one in the overlay (the 11 Dec lesson).
#   --preserve-digests  stop with an error instead of saving anything that would change the digest.
# A saved image's digest is the sha256 checksum of its manifest.json, so we check it right away.
backup_images() {
  local first registry auth url digest repo dir tag saved entry wanted
  read -r first _ < <(deployed_images)
  registry=${first%%/*}
  # skopeo keeps its login in this file; it must start as an empty JSON object, not an empty file.
  auth=$(mktemp)
  echo '{}' > "$auth"
  trap 'rm -f "$auth"' RETURN
  aws_cli ecr get-login-password | skopeo login --authfile "$auth" --username AWS --password-stdin "$registry"
  mkdir -p "$BACKUP_DIR"
  wanted=""
  while read -r url digest; do
    repo=${url#*/}
    dir="$BACKUP_DIR/$repo/${digest#sha256:}"
    wanted="$wanted $dir $dir.tag"
    if [ -f "$dir/manifest.json" ]; then
      saved="sha256:$(sha256sum "$dir/manifest.json" | cut -d' ' -f1)"
      if [ "$saved" = "$digest" ]; then
        echo "Already saved: $repo@$digest"
        continue
      fi
    fi
    tag=$(aws_cli ecr describe-images --repository-name "$repo" --image-ids "imageDigest=$digest" \
            --query 'imageDetails[0].imageTags[0]' --output text)
    rm -rf "${dir:?}"
    mkdir -p "$BACKUP_DIR/$repo"
    skopeo copy --all --preserve-digests --authfile "$auth" "docker://$url@$digest" "dir:$dir"
    saved="sha256:$(sha256sum "$dir/manifest.json" | cut -d' ' -f1)"
    if [ "$saved" != "$digest" ]; then
      echo "FAILED: the saved copy of $repo has digest $saved, not $digest" >&2
      return 1
    fi
    echo "$tag" > "$dir.tag"
    echo "Saved: $repo:$tag ($digest)"
  done < <(deployed_images)

  # Remove what neither overlay runs any more: older images, and the files of the
  # one-image-per-repository layout used before 15 Dec. setup-all.sh restores everything left here.
  rm -f "${BACKUP_DIR:?}"/*.tag
  for entry in "$BACKUP_DIR"/*/*; do
    case " $wanted " in
      *" $entry "*) ;;
      *) rm -rf "${entry:?}" ;;
    esac
  done
}

# Copy the database backups and the raw data to the laptop, because their buckets are deleted.
# Stops the script, before anything is deleted, if no run has all five databases.
# A bucket that is already gone (the script runs a second time) is skipped: its copy exists.
save_data() {
  local run
  if aws_cli s3api head-bucket --bucket "$BACKUP_BUCKET" >/dev/null 2>&1; then
    aws_cli s3 sync "s3://$BACKUP_BUCKET/pg/" "$DATA_DIR/pg/" --only-show-errors
  fi
  if aws_cli s3api head-bucket --bucket "$RAW_BUCKET" >/dev/null 2>&1; then
    aws_cli s3 sync "s3://$RAW_BUCKET/" "$DATA_DIR/raw/" --only-show-errors
  fi
  run=$(python3 scripts/newest-backup.py "$DATA_DIR/pg") || {
    echo "FAILED: no complete database backup. Create one first (Runbook 10.2). Nothing was deleted." >&2
    return 1
  }
  echo "Database backups saved. Newest complete run: $run (UTC). Later changes in PROD are lost."
  echo "Raw data saved: $(find "$DATA_DIR/raw" -type f 2>/dev/null | wc -l) files"
}

# Delete a user's access keys, so Terraform can delete the user (the key is not in Terraform).
delete_access_keys() {
  local user=$1 key
  for key in $(aws_cli iam list-access-keys --user-name "$user" \
                 --query 'AccessKeyMetadata[].AccessKeyId' --output text 2>/dev/null); do
    aws_cli iam delete-access-key --user-name "$user" --access-key-id "$key"
    echo "Deleted access key $key of $user"
  done
}

# Keep the Databricks token in the git-ignored secrets/ folder, so setup-all.sh can store it again.
save_databricks_token() {
  local token
  token=$(aws_cli ssm get-parameter --name "$TOKEN_PARAM" --with-decryption \
            --query Parameter.Value --output text 2>/dev/null || true)
  if [ -n "$token" ] && [ "$token" != "placeholder-set-by-cli" ]; then
    install -m 0600 /dev/null "$TOKEN_FILE"
    printf '%s\n' "$token" > "$TOKEN_FILE"
    echo "Databricks token saved to $TOKEN_FILE"
  fi
}

# Revoke the project's Databricks tokens (comment starts with "flynest"). Handover only.
revoke_databricks_tokens() {
  local token ids
  token=$(aws_cli ssm get-parameter --name "$TOKEN_PARAM" --with-decryption \
            --query Parameter.Value --output text 2>/dev/null || true)
  if [ -z "$token" ] || [ "$token" = "placeholder-set-by-cli" ]; then
    echo "No Databricks token stored. Nothing to revoke."
    return
  fi
  ids=$(curl -sS -H "Authorization: Bearer $token" "$DATABRICKS_HOST/api/2.0/token/list" \
    | python3 -c 'import json, sys
tokens = json.load(sys.stdin).get("token_infos", [])
print(" ".join(t["token_id"] for t in tokens if t.get("comment", "").startswith("flynest")))')
  for id in $ids; do
    curl -sS -X POST -H "Authorization: Bearer $token" \
      -d "{\"token_id\": \"$id\"}" "$DATABRICKS_HOST/api/2.0/token/delete" > /dev/null
    echo "Revoked Databricks token $id"
  done
}

# 1. Show where we are, so we never destroy the wrong account.
account=$(aws_cli sts get-caller-identity --query Account --output text)
echo "Account: $account   Region: $REGION   Profile: $PROFILE   Final: $FINAL"

# 2. Preview what will be deleted.
for stack in "${STACKS[@]}"; do
  log "Preview: $stack"
  terraform -chdir="$stack" plan -destroy -no-color | grep -E "will be destroyed|^Plan:" || true
done
log "Preview: laptop VMs dev and ops will be destroyed"

# 3. Ask for explicit confirmation.
read -rp "Type 'destroy' to delete everything listed above: " answer
[ "$answer" = "destroy" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }

# 4. Save what a rebuild needs, or revoke external credentials at handover.
if [ "$FINAL" = true ]; then
  revoke_databricks_tokens
else
  log "Saving the database backups and the raw data to $DATA_DIR"
  save_data
  log "Saving the deployed images to $BACKUP_DIR"
  backup_images
  save_databricks_token
fi

# 5. Delete the access keys made outside Terraform, then destroy every stack, then the VMs.
delete_access_keys trainee-30259-flynest-ci
delete_access_keys trainee-30259-flynest-dev-pull
for stack in "${STACKS[@]}"; do
  log "Destroying: $stack"
  terraform -chdir="$stack" destroy -auto-approve
done
# Only now: Terraform reads this file while it destroys the prod stack (app-secrets.tf). Deleting it
# earlier stops the destroy with "no file exists". The token in it was revoked in step 4.
if [ "$FINAL" = true ]; then
  rm -f "$TOKEN_FILE"
fi
log "Destroying the dev and ops VMs"
(cd infra/vagrant && vagrant.exe destroy -f dev ops)

# 6. Prove nothing is left: anything still tagged as ours, or under our secret path, is an orphan.
#    The tag search lags behind: terminated servers and just-deleted disks or security groups can
#    still be listed for up to an hour. So each EC2 item is asked about directly before it counts.
really_exists() {
  local arn=$1 id=${1##*/} state
  case "$arn" in
    *:instance/*)
      state=$(aws_cli ec2 describe-instances --instance-ids "$id" \
                --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null || true)
      [ -n "$state" ] && [ "$state" != "None" ] && [ "$state" != "terminated" ] ;;
    *:volume/*)
      aws_cli ec2 describe-volumes --volume-ids "$id" >/dev/null 2>&1 ;;
    *:security-group/*)
      aws_cli ec2 describe-security-groups --group-ids "$id" >/dev/null 2>&1 ;;
    *:vpc-endpoint/*)
      state=$(aws_cli ec2 describe-vpc-endpoints --vpc-endpoint-ids "$id" \
                --query 'VpcEndpoints[0].State' --output text 2>/dev/null || true)
      [ -n "$state" ] && [ "$state" != "None" ] && [ "${state,,}" != "deleted" ] ;;
    *)
      true ;;
  esac
}
leftovers=""
for arn in $(aws_cli resourcegroupstaggingapi get-resources \
               --tag-filters "Key=Owner,Values=$OWNER" "Key=Project,Values=$PROJECT" \
               --query "ResourceTagMappingList[].ResourceARN" --output text); do
  if really_exists "$arn"; then
    leftovers="$leftovers $arn"
  else
    echo "Already gone (the tag search is behind): $arn"
  fi
done
secrets=$(aws_cli ssm get-parameters-by-path --path "$SECRET_PATH" --recursive \
  --query "Parameters[].Name" --output text)

if [ -n "$leftovers" ] || [ -n "$secrets" ]; then
  echo "FAILED: these resources still exist:"
  echo "$leftovers $secrets" | tr '\t ' '\n' | sed '/^$/d'
  echo "(A resource deleted seconds ago can still appear briefly. Wait a minute and run the check again.)"
  exit 1
fi
log "Done. No FlyNest resources remain in $REGION, and the VMs are gone."
