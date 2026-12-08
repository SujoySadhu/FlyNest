# One CloudWatch log group per service; logs are kept 7 days (AWS Guideline, section 5).

locals {
  log_services = [
    "auth-service",
    "flight-service",
    "booking-service",
    "payment-service",
    "notification-service",
    "web",
  ]
}

resource "aws_cloudwatch_log_group" "service" {
  for_each = toset(local.log_services)

  name              = "/trainee-30259/flynest/${each.key}"
  retention_in_days = 7
  tags              = { Name = "${local.prefix}-logs-${each.key}" }
}
