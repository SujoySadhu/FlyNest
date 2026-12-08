#!/usr/bin/env bash
# Build every FlyNest cloud resource from code with one command.
# Run from the repository root in WSL:  ./scripts/setup-all.sh
set -euo pipefail

PROFILE="flynest"
REGION="us-east-1"
TOKEN_PARAM="/trainee-30259/flynest/databricks-token"

# Terraform stacks, oldest first: bootstrap creates the state bucket the others use.
STACKS=(
  infra/terraform/bootstrap
  infra/terraform/data-raw
  infra/terraform/prod
)

aws_cli() { aws --profile "$PROFILE" --region "$REGION" "$@"; }

# 1. Show where we are, so we never build in the wrong account.
account=$(aws_cli sts get-caller-identity --query Account --output text)
echo "Account: $account   Region: $REGION   Profile: $PROFILE"

# 2. Ask once, then build every stack in order.
read -rp "Type 'build' to create everything: " answer
[ "$answer" = "build" ] || { echo "Cancelled. Nothing was created."; exit 1; }

for stack in "${STACKS[@]}"; do
  echo "=== Building: $stack"
  terraform -chdir="$stack" init -input=false
  terraform -chdir="$stack" apply -auto-approve -input=false
done

# 3. Remind about the one value that is set by hand (never stored in code).
token=$(aws_cli ssm get-parameter --name "$TOKEN_PARAM" --with-decryption \
          --query Parameter.Value --output text 2>/dev/null || true)
if [ "$token" = "placeholder-set-by-cli" ]; then
  echo "NEXT: set the Databricks token by hand (it is never stored in code):"
  echo "  aws --profile $PROFILE ssm put-parameter --name $TOKEN_PARAM --type SecureString --overwrite --value '<token>'"
fi
echo "Done. Every stack is built."
