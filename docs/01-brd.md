# FlyNest — Business Requirements Document

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |
| 1.1 | 7 Dec 2026 | Sujoy (trainee 30259) | Measurable acceptance criteria; cost, region and time constraints; new schedule |

## 1. Purpose

This document describes what the client needs from the FlyNest engagement and why. It does not describe the technical solution.

## 2. Background

FlyNest is a domestic flight-booking start-up in Bangladesh. Customers search flights between six airports, book seats, pay, and receive an e-ticket by email.

The product is built as microservices and works, but only on a developer's laptop. There are no servers, releases are manual, nothing is monitored, there are no backups and nothing is documented.

The client wants the product made production-ready within four weeks.

## 3. Business problem

| Problem today | Business risk |
| --- | --- |
| The product runs only on one laptop | No customers can use it, so there is no revenue |
| Releases are done by hand | Mistakes reach customers; releases are slow and risky |
| Nobody is warned when something breaks | Customers find failures first and lose trust |
| No backups | A single failure could lose every booking |
| No reports from the data | Managers cannot see revenue, routes or cancellations |
| No documents | Only the original developer can run the system |

## 4. Business objectives

| # | The client needs | Business outcome |
| --- | --- | --- |
| 1 | A live system and a test copy | Customers use the live system; changes are tried on a test copy first |
| 2 | Nothing built by hand | Anyone can rebuild the whole system from code and instructions |
| 3 | Containers on Kubernetes | Every part runs the same way everywhere and recovers by itself |
| 4 | Safe, automatic releases | Changes reach customers tested and security-checked after one approval; a bad release is undone without downtime |
| 5 | Problems found before customers notice | Health is visible, failures raise alerts, and a service level is measured |
| 6 | Data is safe | Backups exist, a restore is proven, and recovery time and possible data loss are known |
| 7 | Security | No secrets in code, only the access each part needs, nothing public that does not need to be |
| 8 | Business data works for the business | A trusted daily business report is produced automatically |
| 9 | Controlled cost | Current and monthly cost are known and kept low |
| 10 | The system can be run by others | Another engineer can operate, fix and rebuild it from the documents |

## 5. Acceptance criteria

Each need from section 4 passes only when its criterion below is shown on the running system.

| # | Need | Passes when | Checked at |
| --- | --- | --- | --- |
| 1 | A live system and a test copy | DEV (laptop) and PROD (AWS) run the same image of every service; every change is deployed to DEV before PROD | Checkpoint 2 |
| 2 | Nothing built by hand | PROD is destroyed and rebuilt from Git with documented commands, without the AWS console, within 30 minutes; every AWS resource is created by Terraform and tagged | Checkpoint 2 |
| 3 | Containers on Kubernetes | All six services, PostgreSQL, Redis and RabbitMQ are running and ready in both clusters | Checkpoint 2 |
| 4 | Safe, automatic releases | A merged change reaches PROD with one manual approval only; its image passed the tests, has no critical vulnerabilities and is signed; a bad release rolls back automatically with no failed customer requests | Checkpoint 3 |
| 5 | Problems found before customers notice | A failure caused on purpose sends an email alert within 5 minutes; request rate, errors and latency are visible for every service; 99.5% of booking requests succeed in business hours, measured with an error budget | Checkpoint 3 |
| 6 | Data is safe | Backups run every 4 hours, so at most 4 hours of data can be lost; a timed restore is proven; a full rebuild and restore takes under 30 minutes; a failed service recovers within 2 minutes; five failure drills recover | Checkpoint 4 |
| 7 | Security | No secrets in code, images or Git history; only ports 80 (redirect) and 443 are public; no SSH; every part has only the access it needs; images are scanned, signed and run as non-root | Checkpoint 4 |
| 8 | Business data works for the business | The report is produced every day without a manual step; a failed run sends an alert; a re-run gives the same totals with no duplicates; raw data is never changed | Checkpoint 4 |
| 9 | Controlled cost | Current cost and the monthly forecast are reported; the monthly cost stays at or below US$15 with the daily stop | Checkpoint 4 |
| 10 | The system can be run by others | Every alert has a runbook step; another engineer rebuilds PROD and restores the data using only the Runbook and Recovery Plan | Checkpoint 4 |

## 6. Stakeholders

| Stakeholder | Role | Interest |
| --- | --- | --- |
| Client (engineering lead) | Approves the plan and each checkpoint | A reliable, affordable, well-documented platform |
| Customers | Book and manage flights | The site works and bookings are never lost |
| FlyNest managers | Read the daily report | Correct daily numbers on revenue, routes and cancellations |
| DevOps engineer | Plans, builds and hands over the platform | Clear requirements and timely approvals |

## 7. Scope

**In scope**
- Running the existing application in a test environment and a live environment, built only from code.
- Automatic, safe releases; monitoring and alerts; backups and a proven restore.
- Security, cost control and a daily business report.
- Documents for operation and handover.

**Out of scope**
- New application features.
- Real payments (a simulated payment gateway is used), real airline data and a mobile app.

## 8. Constraints

| Area | Constraint |
| --- | --- |
| Time | 1–24 December 2026, 19 working days (no work on 16 and 25 December). Checkpoints on Fri 4, 11 and 18 December; Checkpoint 4 and final freeze on Thu 24 December at 17:00; presentation on Mon 28 or Tue 29 December |
| Region | AWS us-east-1 only |
| Hosting | One t3a.medium server with a disk of at most 30 GB; no NAT gateway, Elastic IP or load balancer; only the services the client allows |
| Cost | About US$12–15 per month: the server is stopped every evening, stopped before 25 December, and everything is removed on the presentation day |
| Data platform | Databricks Free Edition, within its daily limits |

## 9. Assumptions

- The client provides AWS access and the network range.
- Application features are frozen after Week 1, so the effort goes into the platform.
- The client reviews each checkpoint on its scheduled day.

## 10. Success criteria

1. Each checkpoint is passed on its day.
2. All ten needs are demonstrated live at handover.
3. The monthly running cost is known and stays at or below US$15.
4. Another engineer can run the platform using the handover documents.

## 11. Approval

| Role | Name | Decision | Date |
| --- | --- | --- | --- |
| Client (engineering lead) | | Approved / Changes requested | |
