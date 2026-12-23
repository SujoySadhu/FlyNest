# CloudWatch alarms that watch PROD from outside the server (T3.2.3, ADR-0015). They still work
# when the cluster or its own monitoring is down. Each one emails through the alerts topic
# (alerts.tf), once when it starts (ALARM) and once when it is over (OK).
# Every alarm exists only while the server runs: a stopped server sends no numbers, and
# "notBreaching" means that no numbers is not a problem, so the nightly stop sends no email.

locals {
  alarm_topics = [aws_sns_topic.alerts.arn]
}

# AWS's own health check of the server and its hardware failed twice in a row.
resource "aws_cloudwatch_metric_alarm" "status_check" {
  alarm_name          = "${local.prefix}-alarm-status-check"
  alarm_description   = "PROD server: AWS health check failed (Runbook 7.13)"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  dimensions          = { InstanceId = aws_instance.app.id }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-status-check" }
}

# CPU above 80% for 10 minutes (two 5-minute periods).
resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${local.prefix}-alarm-cpu-high"
  alarm_description   = "PROD server: CPU above 80% for 10 minutes (Runbook 7.13)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = aws_instance.app.id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-cpu-high" }
}

# The extra CPU cost of unlimited mode (server.tf). One surplus credit is one CPU-minute above the
# baseline, charged at $0.05 per CPU-hour, so 600 credits are US$0.50. This replaces the planned
# "credit balance under 50" alarm, which means nothing in unlimited mode.
resource "aws_cloudwatch_metric_alarm" "cpu_extra_cost" {
  alarm_name          = "${local.prefix}-alarm-cpu-extra-cost"
  alarm_description   = "PROD server: extra CPU credits worth more than US$0.50 (Runbook 7.13)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUSurplusCreditBalance"
  dimensions          = { InstanceId = aws_instance.app.id }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 600
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-cpu-extra-cost" }
}

# The heartbeat (heartbeat.tf): the server runs, but no heartbeat came for 15 minutes.
# "cpu" exists only while the server runs, so at night the result is 0 and nothing is sent.
# 15 minutes (three 5-minute periods), not 10: after the 08:00 start the cluster needs several
# minutes before Alertmanager sends its first heartbeat.
resource "aws_cloudwatch_metric_alarm" "heartbeat" {
  alarm_name          = "${local.prefix}-alarm-heartbeat"
  alarm_description   = "PROD server runs, but its monitoring sent no heartbeat for 15 minutes (Runbook 7.13)"
  evaluation_periods  = 3
  datapoints_to_alarm = 3
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-heartbeat" }

  metric_query {
    id = "cpu"
    metric {
      namespace   = "AWS/EC2"
      metric_name = "CPUUtilization"
      dimensions  = { InstanceId = aws_instance.app.id }
      stat        = "Average"
      period      = 300
    }
  }

  metric_query {
    id = "hb"
    metric {
      namespace   = "FlyNest"
      metric_name = "Heartbeat"
      dimensions  = { Environment = "prod" }
      stat        = "Sum"
      period      = 300
    }
  }

  # 1 = running without a heartbeat. FILL(x, 0) uses 0 where there is no number.
  metric_query {
    id          = "missing"
    expression  = "IF(FILL(cpu, 0) > 0 AND FILL(hb, 0) == 0, 1, 0)"
    label       = "Running without a heartbeat"
    return_data = true
  }
}

# Memory and disk, from the CloudWatch agent on the server (scripts/bootstrap.sh, step 11).
resource "aws_cloudwatch_metric_alarm" "memory_high" {
  alarm_name          = "${local.prefix}-alarm-memory-high"
  alarm_description   = "PROD server: memory above 90% for 10 minutes (Runbook 7.13)"
  namespace           = "FlyNest"
  metric_name         = "mem_used_percent"
  dimensions          = { InstanceId = aws_instance.app.id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 90
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-memory-high" }
}

resource "aws_cloudwatch_metric_alarm" "disk_high" {
  alarm_name          = "${local.prefix}-alarm-disk-high"
  alarm_description   = "PROD server: root disk more than 85% full (Runbook 7.13)"
  namespace           = "FlyNest"
  metric_name         = "disk_used_percent"
  dimensions          = { InstanceId = aws_instance.app.id, path = "/", fstype = "ext4" }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 85
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_topics
  ok_actions          = local.alarm_topics
  tags                = { Name = "${local.prefix}-alarm-disk-high" }
}
