# Alerts by email (T3.2.1, ADR-0015): Alertmanager in PROD publishes every alert to this SNS topic,
# and SNS emails it to the address below. The name is the one planned in the AWS limits (T3.2.1).

resource "aws_sns_topic" "alerts" {
  name = "${local.prefix}-sns-alerts"
  tags = { Name = "${local.prefix}-sns-alerts" }
}

# After "terraform apply", AWS sends a confirmation email to this address. No alert arrives until
# the link in that email is clicked. A new topic (after destroy-all.sh) needs a new confirmation.
resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = "sujoysadhu.cse@gmail.com"
}
