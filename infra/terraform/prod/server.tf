# The PROD server (ADR-0007): one t3a.medium, reached only through Session Manager.

# Latest official Ubuntu 24.04 image from Canonical.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_instance" "app" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3a.medium"
  subnet_id              = aws_subnet.public_a.id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name
  # No key_name: there is no SSH key; access is only through Session Manager.

  # First boot runs scripts/bootstrap.sh (k3s and Argo CD Core), so a new server sets itself up.
  # Later edits to the script are applied by running "sudo flynest-bootstrap prod"
  # in a session (Runbook), never by rebuilding the server, which would wipe its data.
  # The server reads its secrets on first boot, so it is created only after they exist.
  depends_on = [aws_ssm_parameter.app]

  user_data = templatefile("${path.module}/cloud-init.sh.tftpl", {
    bootstrap = file("${path.module}/../../../scripts/bootstrap.sh")
  })

  # Unlimited CPU credits (changed from standard on 17 Dec 2026). In standard mode the server had
  # no CPU credits left (balance zero all day on 17 Dec), so AWS held it at 20% of each CPU and
  # health checks timed out across the cluster. Unlimited mode lets it use the CPU it needs,
  # and AWS charges $0.05 per vCPU-hour above the baseline (at most about $0.72 per 9-hour day).
  # CloudWatch tracks the extra use (CPUSurplusCreditBalance).
  credit_specification {
    cpu_credits = "unlimited"
  }

  # IMDSv2 only: protects the server's role credentials from a common attack.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # containers on the server can still reach it
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30
    encrypted             = true
    delete_on_termination = true
    # Provider default tags do not reach this volume, so all five are written here.
    tags = {
      Name        = "${local.prefix}-ebs-root-01"
      Owner       = "trainee-30259"
      Project     = "flynest"
      Environment = "prod"
      CostCenter  = "bjit-academy-ysd6-devops-cloud-final-project"
    }
  }

  tags = { Name = "${local.prefix}-ec2-app-01" }

  # A newer Ubuntu image or an edited bootstrap script must not restart or replace
  # the running server; changes are applied on purpose (Runbook).
  lifecycle {
    ignore_changes = [ami, user_data]
  }
}
