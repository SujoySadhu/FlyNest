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
        Sid    = "WriteBackupsAndRawData"
        Effect = "Allow"
        Action = ["s3:PutObject", "s3:GetObject", "s3:ListBucket"]
        Resource = [
          aws_s3_bucket.backup.arn,
          "${aws_s3_bucket.backup.arn}/*",
          "arn:aws:s3:::${local.prefix}-s3-data-raw",
          "arn:aws:s3:::${local.prefix}-s3-data-raw/*",
        ]
      },
      {
        Sid      = "ReadFlyNestParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = "arn:aws:ssm:us-east-1:${local.account_id}:parameter/trainee-30259/flynest/*"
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
