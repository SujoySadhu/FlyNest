# FlyNest: Open Questions for the Engineering Lead

> This list contains the questions that affect the project. An answer is transferred to the
> [assumptions log](assumptions-log.md) or a decision record, and the question is marked **Answered**.

| # | Asked on | Question | Blocks | Status / answer |
|---|---|---|---|---|
| Q-01 | — | Is the AWS trainee ID **30259** (same as in Redmine)? Which AWS region and VPC address range are used? | T2.1.1 (Mon 7 Dec) | **Partly answered 2026-12-02:** trainee ID **30259**, region **us-east-1** (N. Virginia). **Answered 2026-12-08:** no range is assigned; the network design is a project decision. VPC `10.20.0.0/16`, public subnet `10.20.1.0/24` (ADR-0004). |
| Q-02 | — | Is an IAM OIDC provider or role permitted for the export job in the cluster, or only the role of the EC2 instance? | T3.3.1 | Open |
| Q-03 | — | May Jenkins on the laptop VM use the trainee's personal AWS access key (stored only in the Jenkins credential store) to push to ECR? | T2.3.2 | Open |
| Q-04 | — | May port 9443 of the PROD security group be opened for one address with mutual TLS, so that the ops VM can read the Prometheus metrics? | T3.2.2 | **Not needed (2026-12-04):** monitoring no longer opens a port; PROD is reached through Session Manager (ADR-0015). |
| Q-05 | — | How should the Databricks AI/BI dashboard be shared with the panel (Free Edition limits)? | T4.3.2 | Open |
| Q-06 | — | Is a self-signed TLS certificate acceptable for PROD on port 443? | T2.3.3 | Open |
| Q-07 | — | Is measuring SLOs only during business hours acceptable, since PROD is stopped at night? | T3.2.4 | Open |
| Q-08 | — | Do the RabbitMQ worker and the hold-expiry CronJob satisfy the "background job" expectation? | T1.2.6 | Open |
| Q-09 | — | What is the **daily cut-off time** for pushing code and logging time (Handbook §2.1: "later work counts for the next day")? | Every day | Open |
| Q-10 | — | What **AWS budget** is assigned to the trainee (Handbook §1.3)? | Cost Report T4.4.1 | Open |
