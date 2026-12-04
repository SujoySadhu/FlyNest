# FlyNest — Software Requirements Specification

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |

## 1. Introduction

### 1.1 Purpose
This document specifies the requirements for the FlyNest application and the platform that runs it. It is the reference for design, testing and acceptance.

### 1.2 Scope
FlyNest lets customers search domestic flights, hold seats, pay, receive an e-ticket by email and manage their bookings. The platform runs FlyNest in a test environment (DEV) and a live environment (PROD), releases changes safely, monitors health, protects data, controls cost and produces a daily business report.

### 1.3 Definitions

| Term | Meaning |
| --- | --- |
| DEV | Test environment on a virtual machine on the engineer's laptop |
| PROD | Live environment on one AWS server |
| PNR | Public booking reference, for example `FN7K2Q` |
| Hold | Seats reserved for 15 minutes while the customer pays |
| SLO | Service level objective: a measured reliability target |
| RTO / RPO | Recovery time objective / recovery point objective (possible data loss) |
| Canary release | A new version receives a small share of traffic first and is rolled back automatically if it misbehaves |
| Bronze, silver, gold | Raw, cleaned and reporting data layers |

### 1.4 Requirement conventions
- **Priority:** Must (required for acceptance) or Should (second priority).
- **Verification:** T = test, D = live demonstration, I = inspection.
- Requirement IDs: FR (functional), PR (platform), DQ (data), NFR (non-functional), IF (interfaces).

## 2. Overall description

### 2.1 Product perspective
FlyNest consists of a web front end and five services (auth, flight, booking, payment, notification), with PostgreSQL, Redis and RabbitMQ. The platform around it covers infrastructure, deployment, monitoring, security, backups and a data flow to Databricks.

### 2.2 User classes

| User | Needs |
| --- | --- |
| Customer | Search, book, pay, cancel and view trips |
| Administrator | Manage flights and view all bookings |
| Client (engineering lead) | Review the platform at each checkpoint |
| Operator | Run, fix and rebuild the platform from documentation |
| Business manager | Read the daily business report |

### 2.3 Operating environment

| Environment | Description |
| --- | --- |
| PROD | AWS us-east-1; one t3a.medium (2 vCPU, 4 GiB), 30 GB disk; single-node k3s |
| DEV | Laptop virtual machine (2 vCPU, 4 GB); single-node k3s, same setup as PROD |
| Tools | Laptop virtual machine (4 GB) running Jenkins and Grafana |
| Data | Databricks Free Edition |

### 2.4 Constraints
- One AWS region, one t3a.medium server, gp3 disk up to 30 GB; no NAT gateway, Elastic IP or load balancer.
- Only the AWS services allowed by the client; every resource named and tagged by the client's rules; IAM roles with the required permissions boundary.
- Everything created from code; administrative access through Session Manager only.
- Server stopped every evening and started every working morning; logs kept seven days.
- No paid third-party services, domains or certificates.

### 2.5 Assumptions and dependencies
- The client provides AWS access, the region and the network range.
- Databricks Free Edition remains available within its daily limits.
- Self-signed certificates and a business-hours service level are acceptable to the client.

## 3. Functional requirements

### 3.1 Accounts and access

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-01 | A visitor shall register with email, password (8–72 characters, a letter and a digit) and full name; emails are unique regardless of case; new accounts are customers | Must | T |
| FR-02 | A user shall log in and receive a signed token valid for 60 minutes; wrong email and wrong password give the same error | Must | T |
| FR-03 | Every service shall validate tokens; customers act only on their own bookings; admin functions require the admin role | Must | T |
| FR-04 | After 5 failed logins within 60 seconds per IP or email, further attempts shall be refused for a period; login still works if the cache is down | Must | T |

### 3.2 Flights and search

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-05 | Anyone shall be able to list the six airports | Must | T |
| FR-06 | Anyone shall search by origin, destination, date and passengers, filter by class and time of day, sort by departure or price, with paging; only bookable flights with enough seats are shown | Must | T, D |
| FR-07 | Anyone shall view one flight with its fares and seats left | Must | T |
| FR-08 | Search results shall be cached for 30 seconds; if the cache fails, search still succeeds | Must | T, D |

### 3.3 Booking, payment and cancellation

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-09 | A logged-in user shall hold seats for 1–9 passengers in one fare class for 15 minutes; repeating the request with the same idempotency key returns the same booking | Must | T, D |
| FR-10 | Seats shall never be oversold, including under concurrent requests | Must | T |
| FR-11 | The owner shall pay a held booking with a test card; approval confirms it; a decline keeps it held; retries never charge twice | Must | T, D |
| FR-12 | A payment approved after the hold has expired shall be refunded automatically and the booking not confirmed | Must | T |
| FR-13 | The owner or an administrator shall cancel a confirmed booking before departure; more than 24 hours before departure the refund is the total minus ৳500, otherwise none; seats return to stock; a repeated cancel never refunds twice | Must | T, D |
| FR-14 | Unpaid holds shall expire automatically and their seats return to stock | Must | T, D |
| FR-15 | A user shall view one booking by PNR and a paged list of their own bookings | Must | T |

### 3.4 Notifications and web

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-16 | Confirmed, cancelled and expired bookings shall each produce exactly one email; duplicates are ignored; failing messages are set aside after 3 attempts | Must | T, D |
| FR-17 | The web application shall provide search, results, flight, passengers, payment with a countdown, booking, my trips, login and register pages; it works on phone widths and shows clear errors | Must | D |

### 3.5 Operational features

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-18 | Every service shall expose health, readiness, version and metrics endpoints | Must | T |
| FR-19 | Every service shall write structured logs with a request ID carried across services, without personal or card data | Must | T, I |
| FR-20 | A fault switch, set only through deployment configuration, shall make a share of requests fail on purpose for release testing | Must | T, D |
| FR-21 | Every service shall shut down gracefully without failing requests in progress | Must | T |
| FR-22 | A data generator shall produce realistic searches, bookings, declines, abandoned holds and cancellations | Must | D |

### 3.6 Second-priority features

| ID | Requirement | Priority | Verify |
| --- | --- | --- | --- |
| FR-23 | An administrator shall list, create and update flights | Should | T |
| FR-24 | An administrator shall search all bookings by PNR, status, flight and date | Should | T |
| FR-25 | A customer shall search and book a return trip | Should | D |
| FR-26 | Passengers flying the next day shall receive a reminder email | Should | D |

## 4. Platform requirements

All platform requirements are **Must**.

| ID | Requirement | Verify |
| --- | --- | --- |
| **PR-01** | **Live system and test copy** | |
| PR-01.1 | PROD shall run on AWS in the assigned account and region | D |
| PR-01.2 | DEV shall run on a laptop virtual machine with the same cluster setup; changes reach DEV before PROD | D |
| **PR-02** | **Nothing built by hand** | |
| PR-02.1 | All AWS resources shall be created by Terraform with remote state and locking | I |
| PR-02.2 | The virtual machines, clusters and everything deployed on them shall be created from code | D |
| PR-02.3 | PROD shall be destroyable and rebuildable by someone else from the instructions | D |
| PR-02.4 | Every resource shall carry the required tags and name prefix, checked automatically | I |
| **PR-03** | **Containers on Kubernetes** | |
| PR-03.1 | Every service, database and tool shall run in containers on Kubernetes in DEV and PROD | D |
| PR-03.2 | Images shall be small, non-root, free of secrets and stored in ECR | I |
| **PR-04** | **Safe, automatic releases** | |
| PR-04.1 | A change to one service shall build only that service, run its tests and security scans, and produce a software bill of materials and a signature | D |
| PR-04.2 | The tested image shall reach DEV automatically, followed by a smoke test | D |
| PR-04.3 | PROD shall receive the same image that passed DEV; the only manual step is approval | D |
| PR-04.4 | PROD releases shall be canary releases; a bad release rolls back without downtime | D |
| **PR-05** | **Problems found before customers notice** | |
| PR-05.1 | Request rate, errors and latency of every service, and CPU, memory, disk and network of nodes and pods, shall be visible for DEV and PROD | D |
| PR-05.2 | Alerts shall be emailed when a service fails, the service level is at risk, resources run low, a pod crashes or a data job fails | D |
| PR-05.3 | A watcher outside the cluster shall alert when the server itself fails | D |
| PR-05.4 | An agreed service level shall be measured with an error budget | D |
| **PR-06** | **Data is safe** | |
| PR-06.1 | Databases shall be backed up to S3 every 4 hours during working hours and before the evening stop; the disk is snapshotted nightly | I |
| PR-06.2 | A restore shall be proven and timed; recovery time and possible data loss are stated | D |
| PR-06.3 | At least five failures shall be rehearsed and the system shall recover | D |
| **PR-07** | **Security** | |
| PR-07.1 | No secrets shall exist in code, images or Git history; secrets come from Parameter Store | I |
| PR-07.2 | Every role and service shall have only the access it needs | I |
| PR-07.3 | Only ports 80 (redirect) and 443 shall be public; no SSH; internal services unreachable from outside | T |
| PR-07.4 | Images shall be scanned and signed; pods run as non-root | I |
| **PR-08** | **Daily business report** (section 5) | |
| **PR-09** | **Controlled cost** | |
| PR-09.1 | Current cost and monthly forecast shall be known and checked twice a week | I |
| PR-09.2 | The server shall stop every evening and start every working morning automatically, returning healthy | D |
| PR-09.3 | Old images, backups and logs shall expire automatically; no idle resources | I |
| **PR-10** | **Run by others** | |
| PR-10.1 | Operations Runbook, Recovery Plan and Test Report, Cost Report, final Technical Specification and decision records shall exist and be current | I |
| PR-10.2 | Another engineer shall be able to operate, fix and rebuild the platform from them | D |

## 5. Data requirements

| ID | Requirement | Verify |
| --- | --- | --- |
| DQ-01 | Once a day, before the evening stop, a scheduled job shall export the bookings, passengers and payments changed that day | I |
| DQ-02 | The export shall be stored unchanged in S3, one folder per day; raw files are never edited or deleted | I |
| DQ-03 | The same files shall be uploaded to Databricks, which then runs the daily job for that date | D |
| DQ-04 | Bronze and silver tables shall fix types, remove duplicates by business key and handle missing values | I |
| DQ-05 | Names, emails, phone numbers and dates of birth shall be removed or hashed before the silver layer | I |
| DQ-06 | Every load shall pass five checks: not empty, no duplicate IDs, required fields present, sensible values, totals matching the export | D |
| DQ-07 | A failed check shall fail the job and leave the report unchanged | D |
| DQ-08 | Gold tables and a dashboard shall show revenue by route and class, load factor, cancellations, refunds, expired holds and declined payments | D |
| DQ-09 | A failed run shall email the client with the day, the step and the reason | D |
| DQ-10 | Running the same day twice shall give the same numbers; any past day can be backfilled | D |
| DQ-11 | Silver and gold shall be rebuildable from raw with the report unchanged | D |
| DQ-12 | Jobs, tables and dashboard shall be defined as code; the export job has only the access it needs | I |
| DQ-13 | Processing shall stay within the Databricks Free Edition limits | I |

## 6. Non-functional requirements

| ID | Area | Requirement | Verify |
| --- | --- | --- | --- |
| NFR-01 | Availability | 99.5% of booking requests succeed during business hours (09:00–19:00 Dhaka, working days) | D |
| NFR-02 | Latency | 95% of searches within 300 ms; 95% of booking creations within 1 second | D |
| NFR-03 | Recovery time | A failed pod recovers within 2 minutes; full PROD rebuild and restore within 30 minutes | D |
| NFR-04 | Data loss | At most 4 hours of data lost in the worst case | D |
| NFR-05 | Releases | No failed customer requests caused by a release or rollback | D |
| NFR-06 | Capacity | The whole PROD platform fits in 4 GiB, with memory limits on every pod | D |
| NFR-07 | Resilience | Cache loss slows search but never breaks it; message-broker loss never fails a booking; every outgoing call has a timeout and limited retries | T |
| NFR-08 | Security | Signed tokens; hashed passwords; login rate limit; security headers; TLS on public traffic | I |
| NFR-09 | Privacy | Test cards only; only the last 4 card digits stored; no personal data in logs or reports | I |
| NFR-10 | Correctness | Conditional updates for every state change; idempotency for bookings, payments and refunds; money never in floating point; timestamps in UTC | T |
| NFR-11 | Cost | About US$12–15 per month with the daily stop; everything destroyed at handover | I |
| NFR-12 | Observability | Logs kept seven days; metrics for every service; alerts linked to runbook steps | I |
| NFR-13 | Maintainability | Version-controlled migrations; tests and linters in the pipeline; decision records for major choices | I |
| NFR-14 | Portability | DEV and PROD built the same way; the same image runs in both; configuration through environment variables | I |
| NFR-15 | Usability | Pages work from 360 px width; times in Dhaka time; prices in taka | D |

## 7. External interfaces

| ID | Interface | Between | Description |
| --- | --- | --- | --- |
| IF-01 | Public API | Web → services | JSON over HTTPS, versioned paths, standard error format, token authentication |
| IF-02 | Internal API | Service → service | Internal endpoints, never exposed outside the cluster |
| IF-03 | Events | Booking → notification | Persistent messages through RabbitMQ with a dead-letter queue |
| IF-04 | Email | Notification → test inbox | SMTP inside the cluster |
| IF-05 | Alerts | Alertmanager and CloudWatch → SNS → email | AWS SNS |
| IF-06 | Logs | Cluster → CloudWatch Logs | Seven-day retention |
| IF-07 | Secrets | External Secrets → Parameter Store | Read with the server role |
| IF-08 | Images | Jenkins → ECR → clusters | Pulled by digest |
| IF-09 | Source | GitHub → Jenkins and Argo CD | HTTPS; Jenkins polls every two minutes |
| IF-10 | Data | Export job → Databricks | Files API and Jobs API |

## 8. Out of scope

Real payment gateways, real airline data, seat maps, loyalty points, multi-city trips, mobile apps and emails to real addresses.

## 9. Traceability

| Business objective | Requirements |
| --- | --- |
| 1 Live system and test copy | PR-01 |
| 2 Nothing built by hand | PR-02 |
| 3 Containers on Kubernetes | PR-03, NFR-14 |
| 4 Safe, automatic releases | PR-04, FR-20, NFR-05 |
| 5 Problems found before customers notice | PR-05, FR-18, FR-19, NFR-01, NFR-02, NFR-12 |
| 6 Data is safe | PR-06, NFR-03, NFR-04 |
| 7 Security | PR-07, FR-03, FR-04, NFR-08, NFR-09 |
| 8 Daily business report | DQ-01 to DQ-13, FR-22 |
| 9 Controlled cost | PR-09, NFR-11 |
| 10 Run by others | PR-10, NFR-13 |
| Working product for customers | FR-01 to FR-17, FR-23 to FR-26, NFR-06, NFR-07, NFR-10, NFR-15 |
