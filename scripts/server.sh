#!/usr/bin/env bash
# Start, stop or check the PROD server. The instance ID is read from Terraform.
# Usage, from the repository root:  ./scripts/server.sh start|stop|status
set -euo pipefail

ACTION="${1:?usage: server.sh start|stop|status}"
id=$(terraform -chdir=infra/terraform/prod output -raw instance_id)

aws_cli() { aws --profile flynest --region us-east-1 "$@"; }

case "$ACTION" in
  start)  aws_cli ec2 start-instances --instance-ids "$id" --query "StartingInstances[0].CurrentState.Name" --output text ;;
  stop)   aws_cli ec2 stop-instances  --instance-ids "$id" --query "StoppingInstances[0].CurrentState.Name" --output text ;;
  status) aws_cli ec2 describe-instances --instance-ids "$id" \
            --query "Reservations[0].Instances[0].[State.Name,PublicIpAddress]" --output text ;;
  *) echo "usage: server.sh start|stop|status" >&2; exit 1 ;;
esac
