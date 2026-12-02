from prometheus_client import Counter, Histogram

emails = Counter("flynest_emails_total", "Email results", ["type", "result"])
duration = Histogram("flynest_email_send_duration_seconds", "SMTP send duration")
consumed = Counter("flynest_messages_consumed_total", "Consumed events", ["event_type"])
requests = Counter(
    "http_requests_total", "HTTP requests", ["service", "method", "route", "status"]
)
latency = Histogram(
    "http_request_duration_seconds",
    "HTTP duration",
    ["service", "method", "route"],
    buckets=(0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5),
)
