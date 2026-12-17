#!/usr/bin/env bash
# The Session Manager tunnel from the ops VM to Prometheus on the PROD server (T3.2.2, ADR-0015).
# Run by the systemd service flynest-prod-tunnel (installed by infra/vagrant/ops-setup.sh).
# Grafana reads PROD's Prometheus at 127.0.0.1:9091 on the ops VM; this tunnel carries that port
# through AWS to port 30090 on the PROD server. No port is open on the server itself.
# When the server is stopped (nights and weekends), this script stops with an error, and systemd
# starts it again 30 seconds later, so the tunnel comes back by itself when the server starts.
set -euo pipefail

KEY_FILE="/etc/flynest/grafana-tunnel-key.json"
SERVER_NAME="trainee-30259-flynest-ec2-app-01"
export AWS_DEFAULT_REGION="us-east-1"

# The access key of the trainee-30259-flynest-grafana-tunnel user, from the file setup-all.sh made.
AWS_ACCESS_KEY_ID="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["AccessKey"]["AccessKeyId"])' "$KEY_FILE")"
AWS_SECRET_ACCESS_KEY="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["AccessKey"]["SecretAccessKey"])' "$KEY_FILE")"
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY

# Find the running PROD server by its name: its ID and private address change when it is rebuilt.
read -r instance_id private_ip < <(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=$SERVER_NAME" "Name=instance-state-name,Values=running" \
  --query "Reservations[0].Instances[0].[InstanceId,PrivateIpAddress]" --output text)
if [ -z "$instance_id" ] || [ "$instance_id" = "None" ]; then
  echo "The PROD server is not running. Trying again in 30 seconds."
  exit 1
fi

echo "Opening the tunnel: 127.0.0.1:9091 on this VM -> ${private_ip}:30090 on ${instance_id}"
exec aws ssm start-session --target "$instance_id" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "host=${private_ip},portNumber=30090,localPortNumber=9091"
