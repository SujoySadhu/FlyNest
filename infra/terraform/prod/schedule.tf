# Daily stop and start of the PROD server (AWS Guideline, section 5:
# "Stop your server at the end of every working day and start it again the next working day. Automate it").

# A role that EventBridge Scheduler uses. It can only stop and start this one server.
resource "aws_iam_role" "scheduler" {
  name                 = "${local.prefix}-role-scheduler"
  permissions_boundary = local.boundary_arn
  tags                 = { Name = "${local.prefix}-role-scheduler" }

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = local.account_id } }
    }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "${local.prefix}-policy-scheduler"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ec2:StopInstances", "ec2:StartInstances"]
      Resource = aws_instance.app.arn
    }]
  })
}

# Evening stop: every day at 17:00 Dhaka time, the end of the office day (T4.2.1, brought
# forward on 15 Dec to cut running time). Work after 17:00 means starting the server by hand.
# Stopping a stopped server is harmless.
resource "aws_scheduler_schedule" "stop_evening" {
  name                         = "${local.prefix}-sched-stop-evening"
  schedule_expression          = "cron(0 17 * * ? *)"
  schedule_expression_timezone = "Asia/Dhaka"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ InstanceIds = [aws_instance.app.id] })
  }
}

# Safety nets: stop again at 20:00, 22:00 and 00:00 Dhaka time, for the evenings the server
# was started by hand after 17:00 and not stopped. Runs every day, weekends included.
# The hours field "0,20,22" is a list: one schedule fires at each of those hours.
resource "aws_scheduler_schedule" "stop" {
  name                         = "${local.prefix}-sched-stop"
  schedule_expression          = "cron(0 0,20,22 * * ? *)"
  schedule_expression_timezone = "Asia/Dhaka"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ InstanceIds = [aws_instance.app.id] })
  }
}

# Start at 08:00 Dhaka time sharp on the project's working days only (changed from 07:45 on
# 15 Dec to cut running time): no weekends, and not on 16 Dec (Victory Day) or 25 Dec (Christmas).
resource "aws_scheduler_schedule" "start" {
  name                         = "${local.prefix}-sched-start"
  schedule_expression          = "cron(0 8 7-11,14,15,17,18,21-24,28,29 12 ? 2026)"
  schedule_expression_timezone = "Asia/Dhaka"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:startInstances"
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ InstanceIds = [aws_instance.app.id] })
  }
}
