# FlyNest: Open Questions for the Lead

> Ask early: a blocker reported late is a lost day. When answered, move the answer into
> `assumptions-log.md` (or a decision record) and mark the question **Answered**.

| # | Asked on | Question | Blocks | Status / answer |
|---|---|---|---|---|
| Q-01 | — | Is my AWS trainee ID **30259** (same as Redmine)? Which AWS region and which VPC CIDR should I use? | T2.1.1 (Mon 7 Dec) | **Partly answered 2026-12-02:** trainee ID **30259**, region **us-east-1** (N. Virginia). **Answered 2026-12-08:** no range is assigned; the network design is ours. VPC `10.20.0.0/16`, public subnet `10.20.1.0/24` (ADR-0004). |
| Q-02 | — | May I add an IAM OIDC provider / role for the in-cluster export job, or should it use the EC2 instance role only? | T3.3.1 | Open |
| Q-03 | — | May Jenkins on my laptop VM use my personal AWS access key (stored only in the Jenkins credential store) to push to ECR? | T2.3.2 | Open |
| Q-04 | — | May I open port 9443 on the PROD security group, from my IP only with mutual TLS, so my ops VM can federate Prometheus metrics? | T3.2.2 | **Not needed (2026-12-04):** monitoring no longer opens a port; PROD is reached through Session Manager (ADR-0015). |
| Q-05 | — | How should the Databricks AI/BI dashboard be shared with the panel (Free Edition limits)? | T4.3.2 | Open |
| Q-06 | — | Is a self-signed TLS certificate acceptable for PROD on port 443? | T2.3.3 | Open |
| Q-07 | — | Is measuring SLOs only during business hours acceptable, since PROD is stopped at night? | T3.2.4 | Open |
| Q-08 | — | Do the RabbitMQ worker and the hold-expiry CronJob satisfy the "background job" expectation? | T1.2.6 | Open |
| Q-09 | — | What is the **daily cut-off time** for pushing code and logging time (Handbook §2.1: "later work counts for the next day")? | Every day | Open |
| Q-10 | — | What **AWS budget** is assigned to me (Handbook §1.3)? | Cost Report T4.4.1 | Open |
