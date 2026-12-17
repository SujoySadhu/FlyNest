# The user the ops VM uses to reach PROD's Prometheus through a Session Manager tunnel
# (T3.2.2, ADR-0015). No port is opened on the server: the tunnel goes through AWS.
# It has the required permissions boundary and may only:
#   - find the PROD server (its ID and private address change when the server is rebuilt);
#   - open a port-forwarding session to that one server, with no shell;
#   - end or resume its own sessions.
# Its access key is made by scripts/setup-all.sh, never by Terraform, so it never enters the state.
resource "aws_iam_user" "grafana_tunnel" {
  name                 = "${local.prefix}-grafana-tunnel"
  permissions_boundary = local.boundary_arn
  # scripts/destroy-all.sh deletes the key before Terraform destroys the user (as for the CI user).
  tags = { Name = "${local.prefix}-grafana-tunnel" }
}

resource "aws_iam_user_policy" "grafana_tunnel" {
  name = "${local.prefix}-policy-grafana-tunnel"
  user = aws_iam_user.grafana_tunnel.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Listing servers cannot be limited to one server.
        Sid      = "FindTheServer"
        Effect   = "Allow"
        Action   = "ec2:DescribeInstances"
        Resource = "*"
      },
      {
        # Only port forwarding, only to the PROD server. The access check makes AWS refuse any
        # other session type, such as a shell.
        Sid    = "PortForwardToProd"
        Effect = "Allow"
        Action = "ssm:StartSession"
        Resource = [
          aws_instance.app.arn,
          "arn:aws:ssm:us-east-1::document/AWS-StartPortForwardingSessionToRemoteHost",
        ]
        Condition = { BoolIfExists = { "ssm:SessionDocumentAccessCheck" = "true" } }
      },
      {
        # Only its own sessions: AWS names each session after the user who started it.
        Sid      = "OwnSessionsOnly"
        Effect   = "Allow"
        Action   = ["ssm:TerminateSession", "ssm:ResumeSession"]
        Resource = "arn:aws:ssm:us-east-1:${local.account_id}:session/$${aws:username}-*"
      },
    ]
  })
}

output "grafana_tunnel_user_name" {
  value = aws_iam_user.grafana_tunnel.name
}
