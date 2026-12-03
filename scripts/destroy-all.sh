#!/usr/bin/env bash
# Destroy every FlyNest cloud resource with one command, then prove nothing is left.
# Run from the repository root in WSL:  ./scripts/destroy-all.sh
set -euo pipefail

PROFILE="flynest"
REGION="us-east-1"
OWNER="trainee-30259"
PROJECT="flynest"
SECRET_PATH="/trainee-30259/flynest"
TOKEN_PARAM="$SECRET_PATH/databricks-token"
DATABRICKS_HOST="https://dbc-5778f818-1694.cloud.databricks.com/?email=sujoysadhu333%40gmail.com&intent=SIGN_UP&dbx_source=www&autoLogin=true&account_id=3c1a2464-6433-476c-a2e8-753d1e0fc16a&o=7474657068063611"   # set once, e.g. https://xxxx.cloud.databricks.com (not a secret)

# Terraform stacks, newest first: later stacks depend on earlier ones.
STACKS=(
  infra/terraform/data-raw
)

aws_cli() { aws --profile "$PROFILE" --region "$REGION" "$@"; }

# Revoke the project's Databricks tokens (comment starts with "flynest").
# Runs before Terraform destroy, because it reads the token from Parameter Store.
revoke_databricks_tokens() {
  if [ -z "$DATABRICKS_HOST" ]; then
    echo "WARNING: DATABRICKS_HOST is empty. Revoke the Databricks token by hand."
    return
  fi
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
echo "Account: $account   Region: $REGION   Profile: $PROFILE"

# 2. Preview what will be deleted.
for stack in "${STACKS[@]}"; do
  echo "=== Preview: $stack"
  terraform -chdir="$stack" plan -destroy -no-color | grep -E "will be destroyed|^Plan:" || true
done

# 3. Ask for explicit confirmation.
read -rp "Type 'destroy' to delete everything listed above: " answer
[ "$answer" = "destroy" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }

# 4. Revoke external credentials, then destroy every stack.
revoke_databricks_tokens
for stack in "${STACKS[@]}"; do
  echo "=== Destroying: $stack"
  terraform -chdir="$stack" destroy -auto-approve
done

# 5. Prove nothing is left: anything still tagged as ours, or under our secret path, is an orphan.
leftovers=$(aws_cli resourcegroupstaggingapi get-resources \
  --tag-filters "Key=Owner,Values=$OWNER" "Key=Project,Values=$PROJECT" \
  --query "ResourceTagMappingList[].ResourceARN" --output text)
secrets=$(aws_cli ssm get-parameters-by-path --path "$SECRET_PATH" --recursive \
  --query "Parameters[].Name" --output text)

if [ -n "$leftovers" ] || [ -n "$secrets" ]; then
  echo "FAILED: these resources still exist:"
  echo "$leftovers $secrets" | tr '\t ' '\n' | sed '/^$/d'
  echo "(A resource deleted seconds ago can still appear briefly. Wait a minute and run the check again.)"
  exit 1
fi
echo "Done. No FlyNest resources remain in $REGION."
