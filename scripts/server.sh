#!/usr/bin/env bash
# Start, stop or check the PROD server, or open a tunnel to its Prometheus. The instance ID is read
# from Terraform.
# Usage, from the repository root:  ./scripts/server.sh start|stop|status|tunnel
set -euo pipefail

ACTION="${1:?usage: server.sh start|stop|status|tunnel}"
id=$(terraform -chdir=infra/terraform/prod output -raw instance_id)

aws_cli() { aws --profile flynest --region us-east-1 "$@"; }

case "$ACTION" in
  start)  aws_cli ec2 start-instances --instance-ids "$id" --query "StartingInstances[0].CurrentState.Name" --output text ;;
  stop)   aws_cli ec2 stop-instances  --instance-ids "$id" --query "StoppingInstances[0].CurrentState.Name" --output text ;;
  status) aws_cli ec2 describe-instances --instance-ids "$id" \
            --query "Reservations[0].Instances[0].[State.Name,PublicIpAddress]" --output text ;;
  # A Session Manager tunnel, as you, from this laptop's port 9091 to Prometheus on the server
  # (node port 30090), for Grafana on the ops VM (T3.2.2, Runbook 11.6). Our AWS users may use
  # only the plain port-forwarding type (to a port on the server itself), not "...ToRemoteHost".
  # AWS closes a session after 20 minutes without traffic, so the tunnel is opened again by
  # itself until you press Ctrl+C.
  tunnel)
    trap 'echo; echo "Tunnel stopped."; exit 0' INT
    while true; do
      echo "Running: aws ssm start-session --profile flynest --region us-east-1 --target $id \\"
      echo "  --document-name AWS-StartPortForwardingSession --parameters portNumber=30090,localPortNumber=9091"
      aws_cli ssm start-session --target "$id" \
        --document-name AWS-StartPortForwardingSession \
        --parameters "portNumber=30090,localPortNumber=9091" || true
      echo "The tunnel closed (AWS closes it after 20 minutes without use)."
      echo "Opening it again in 5 seconds; press Ctrl+C to stop."
      sleep 5
    done ;;
  *) echo "usage: server.sh start|stop|status|tunnel" >&2; exit 1 ;;
esac
