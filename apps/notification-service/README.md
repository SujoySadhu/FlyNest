# Notification worker

Configure PostgreSQL, RabbitMQ, SMTP, the support URL, sender, prefetch and retry count using `.env.example`. Apply the notifications migration. Install with `pip install -r requirements.txt -r requirements-dev.txt`. Run `python -m worker.main`, `ruff check .`, `ruff format --check .` and `pytest -q`. Operations endpoints listen on 8005.

During a broker outage `/healthz` stays at 200 and `/readyz` returns 503. The worker retries transient connection failures every two seconds. After reconnecting it restores queue bindings and prefetch and resumes delivery. Verify that the booking publisher and this worker both report RabbitMQ ready before creating the post-recovery test booking. Follow the [live recovery check](../../tests/smoke/README.md).
