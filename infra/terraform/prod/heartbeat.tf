# The PROD heartbeat (T3.2.3, ADR-0015): proof from outside the server that the monitoring inside
# it works. Alertmanager sends the always-firing "Watchdog" alert to this SNS topic every minute
# (deploy/argocd/prod/monitoring.yaml); SNS calls a small Lambda; the Lambda writes the number
# FlyNest/Heartbeat to CloudWatch. The alarm "heartbeat" (cloudwatch-alarms.tf) watches that number.

resource "aws_sns_topic" "heartbeat" {
  name = "${local.prefix}-sns-heartbeat"
  tags = { Name = "${local.prefix}-sns-heartbeat" }
}

# The function's code (infra/heartbeat/lambda_function.py), zipped by Terraform. The zip is a
# build file in .build/ (git-ignored), made again whenever the code changes.
data "archive_file" "heartbeat" {
  type        = "zip"
  source_file = "${path.module}/../../heartbeat/lambda_function.py"
  output_path = "${path.module}/.build/heartbeat.zip"
}

# The function's own role, with the required permissions boundary. It may only write the
# heartbeat number and its own log.
resource "aws_iam_role" "heartbeat" {
  name                 = "${local.prefix}-role-heartbeat"
  permissions_boundary = local.boundary_arn
  tags                 = { Name = "${local.prefix}-role-heartbeat" }

  # Only the Lambda service may use this role.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "heartbeat" {
  name = "${local.prefix}-policy-heartbeat"
  role = aws_iam_role.heartbeat.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "WriteHeartbeat"
        Effect    = "Allow"
        Action    = "cloudwatch:PutMetricData"
        Resource  = "*" # metrics have no resource ARN; the namespace is limited below
        Condition = { StringEquals = { "cloudwatch:namespace" = "FlyNest" } }
      },
      {
        Sid      = "WriteOwnLog"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.heartbeat.arn}:*"
      },
    ]
  })
}

# Made here, not by Lambda, so it is kept 7 days and deleted with everything else.
resource "aws_cloudwatch_log_group" "heartbeat" {
  name              = "/aws/lambda/${local.prefix}-lambda-heartbeat"
  retention_in_days = 7
  tags              = { Name = "${local.prefix}-lambda-heartbeat" }
}

resource "aws_lambda_function" "heartbeat" {
  function_name    = "${local.prefix}-lambda-heartbeat"
  role             = aws_iam_role.heartbeat.arn
  runtime          = "python3.13"
  handler          = "lambda_function.handler"
  filename         = data.archive_file.heartbeat.output_path
  source_code_hash = data.archive_file.heartbeat.output_base64sha256
  timeout          = 10
  memory_size      = 128
  tags             = { Name = "${local.prefix}-lambda-heartbeat" }

  depends_on = [aws_cloudwatch_log_group.heartbeat, aws_iam_role_policy.heartbeat]
}

# SNS may call the function, but only from the heartbeat topic.
resource "aws_lambda_permission" "heartbeat_sns" {
  statement_id  = "AllowHeartbeatTopic"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.heartbeat.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.heartbeat.arn
}

resource "aws_sns_topic_subscription" "heartbeat_lambda" {
  topic_arn = aws_sns_topic.heartbeat.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.heartbeat.arn
}
