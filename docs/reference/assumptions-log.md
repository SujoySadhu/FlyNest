# FlyNest: Assumptions Log

> This log records the interpretation that was used where a guideline is silent or unclear, with its date and reason.
> **Status:** Assumed (not confirmed), Confirmed, or Changed (after an answer of the engineering lead).

| # | Date | Topic | Assumption | Reason | Status / answer |
|---|---|---|---|---|---|
| A-01 | 2026-12-01 | Monitoring port | Port 9443 may be opened, **from one address only, with mutual TLS**, so the ops VM can federate PROD metrics | The guidelines do not forbid the opening of required ports; the access is narrow and encrypted | Assumed; asked in Q-04 |
| A-02 | 2026-12-01 | DEV location | DEV runs on the laptop (Vagrant `dev` VM); only PROD is on AWS | Handbook must-have 1: "a test copy (DEV) on your own machine" | Confirmed by the guideline text |
| A-03 | 2026-12-01 | Jenkins | Jenkins runs on the laptop `ops` VM and uses the trainee's AWS access key (from the Jenkins credential store) to push to ECR | Only one EC2 allowed; no CI service in the allowed AWS list | Assumed; asked in Q-03 |
| A-04 | 2026-12-01 | Background job | The RabbitMQ notification worker and the hold-expiry CronJob count as the application's background jobs | Handbook asks for asynchronous work | Assumed; asked in Q-08 |
| A-05 | 2026-12-01 | TLS | Self-signed TLS certificate on PROD port 443 (no paid domain or certificate allowed) | No paid third-party services | Assumed; asked in Q-06 |
| A-06 | 2026-12-01 | SLO window | SLOs are measured in business hours (09:00–18:00 Dhaka), because PROD is stopped at night | Daily stop is required by the AWS Guideline | Assumed; asked in Q-07 |
| A-07 | 2026-12-02 | Trainee ID and region | AWS names/tags use trainee ID **30259**; all AWS resources in **us-east-1** | Same person, same program | **Confirmed 2026-12-02** (trainee ID 30259, region us-east-1) |
| A-08 | 2026-12-02 | Working days | Server auto-start runs Mon–Fri, matching the Deliverables and Timeline calendar | Timeline lists Sat/Sun as weekend | Confirmed by the guideline text |
| A-09 | 2026-12-02 | Email in PROD | PROD sends email to an in-cluster Mailpit (simulated delivery), never to real inboxes | No paid third-party services; no real customers | Assumed |
| A-10 | 2026-12-02 | Raw data re-runs | A re-run writes a **new** raw file for the same date (`run=<timestamp>`) instead of replacing one; silver MERGE removes duplicates | Data Guideline: never edit or delete raw files, and re-runs must be safe | Assumed |
| A-11 | 2026-12-02 | Checkpoint length | Each weekly checkpoint demo is planned for about 15 minutes | Handbook §2 | Confirmed by the guideline text |
