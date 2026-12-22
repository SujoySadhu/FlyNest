# IAM role for the PROD server: only the access it needs (Handbook, need 7).
# Every role must carry the trainee permissions boundary (AWS Guideline, section 4).

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  boundary_arn = "arn:aws:iam::${local.account_id}:policy/BJIT-ACADEMY-YSD6-DEVOPS-CLOUD-TRAINEES-BOUNDARY"
}

resource "aws_iam_role" "ec2" {
  name                 = "${local.prefix}-role-ec2"
  permissions_boundary = local.boundary_arn
  tags                 = { Name = "${local.prefix}-role-ec2" }

  # Only EC2 instances may use this role.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Session Manager: lets us open a shell on the server without SSH.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Everything else, limited to FlyNest resources only.
resource "aws_iam_role_policy" "ec2_access" {
  name = "${local.prefix}-policy-ec2"
  role = aws_iam_role.ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*" # this action does not support a narrower resource
      },
      {
        Sid    = "EcrPullFlyNestImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchCheckLayerAvailability",
        ]
        Resource = [for repo in aws_ecr_repository.app : repo.arn]
      },
      {
        # Dumps are written only by the backup job, with its own role (below). The server may
        # read them, so a person can restore from the PROD shell (Runbook 13). The raw-data
        # bucket is written only by the daily export, with its own role (below).
        Sid      = "ListBackups"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.backup.arn
      },
      {
        Sid      = "ReadBackups"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.backup.arn}/pg/*"
      },
      {
        # A newer bootstrap.sh for the running server is copied through tools/ (Runbook 10.3).
        Sid      = "ReadTools"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.backup.arn}/tools/*"
      },
      {
        Sid      = "ReadFlyNestParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = "arn:aws:ssm:us-east-1:${local.account_id}:parameter/trainee-30259/flynest/*"
      },
      {
        # The Databricks token is for the daily export's role only, not for the server itself.
        # It is stored twice: for the export (app-secrets.tf) and by the data-raw stack (T1.3.1).
        Sid    = "NotTheDatabricksToken"
        Effect = "Deny"
        Action = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = [
          aws_ssm_parameter.app["databricks-token"].arn,
          "arn:aws:ssm:us-east-1:${local.account_id}:parameter/trainee-30259/flynest/databricks-token",
        ]
      },
      {
        # The daily export and the backup switch from the server's role into their own roles (below).
        Sid      = "UseTheJobRoles"
        Effect   = "Allow"
        Action   = ["sts:AssumeRole"]
        Resource = [aws_iam_role.export.arn, aws_iam_role.backup.arn]
      },
      {
        Sid      = "WriteFlyNestLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = [for group in aws_cloudwatch_log_group.service : "${group.arn}:*"]
      },
      {
        Sid    = "PublishAlerts"
        Effect = "Allow"
        Action = ["sns:Publish"]
        Resource = [
          aws_sns_topic.alerts.arn,    # Alertmanager's emails (alerts.tf)
          aws_sns_topic.heartbeat.arn, # the Watchdog heartbeat (heartbeat.tf, T3.2.3)
        ]
      },
      {
        # The CloudWatch agent (bootstrap.sh, step 11) reads the server's own details.
        Sid      = "CloudWatchAgentReads"
        Effect   = "Allow"
        Action   = ["ec2:DescribeTags", "ec2:DescribeInstances", "ec2:DescribeVolumes"]
        Resource = "*" # these actions do not support a narrower resource
      },
      {
        Sid      = "PublishMetrics"
        Effect   = "Allow"
        Action   = ["cloudwatch:PutMetricData"]
        Resource = "*" # metrics have no resource ARN; the namespace is limited below
        Condition = {
          StringEquals = { "cloudwatch:namespace" = "FlyNest" }
        }
      },
    ]
  })
}

# The instance profile is how EC2 hands the role to the server.
resource "aws_iam_instance_profile" "ec2" {
  name = "${local.prefix}-profile-ec2"
  role = aws_iam_role.ec2.name
  tags = { Name = "${local.prefix}-profile-ec2" }
}

# The daily export's own role (T3.3.1, ADR-0016): write raw files and read the Databricks token,
# nothing else (Data Engineering Guideline, section 5). k3s has no per-pod AWS identity, so the
# export Job starts with the server's role and switches into this one (its AWS CLI config,
# deploy/overlays/prod/daily-export/aws-config). The trainee boundary allows switching only into
# our own roles (trainee-30259-*).
resource "aws_iam_role" "export" {
  name                 = "${local.prefix}-role-export"
  permissions_boundary = local.boundary_arn
  tags                 = { Name = "${local.prefix}-role-export" }

  # Only the PROD server's role may switch into it.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = aws_iam_role.ec2.arn }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "export" {
  name = "${local.prefix}-policy-export"
  role = aws_iam_role.export.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Add new raw files only: no reading, listing or deleting.
        Sid      = "WriteRawFiles"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "arn:aws:s3:::${local.prefix}-s3-data-raw/*"
      },
      {
        Sid      = "ReadDatabricksToken"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = aws_ssm_parameter.app["databricks-token"].arn
      },
    ]
  })
}

# The database backup's own role (T4.1.1, ADR-0017): add dumps under pg/ in the backup bucket,
# nothing else. It cannot read, list or delete dumps. The backup Job starts with the server's role
# and switches into this one (deploy/overlays/prod/db-backup/aws-config), like the daily export.
resource "aws_iam_role" "backup" {
  name                 = "${local.prefix}-role-backup"
  permissions_boundary = local.boundary_arn
  tags                 = { Name = "${local.prefix}-role-backup" }

  # Only the PROD server's role may switch into it.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = aws_iam_role.ec2.arn }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "backup" {
  name = "${local.prefix}-policy-backup"
  role = aws_iam_role.backup.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "AddDumps"
      Effect   = "Allow"
      Action   = ["s3:PutObject"]
      Resource = "${aws_s3_bucket.backup.arn}/pg/*"
    }]
  })
}
