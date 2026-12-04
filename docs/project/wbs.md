# FlyNest — Work Breakdown Structure

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |

## 1. Introduction

### 1.1 Purpose
This document breaks the FlyNest project into deliverable-based work packages, so that all work is defined, estimated and assigned.

### 1.2 Principles
- **100% rule:** the work packages together contain all the work of the project; anything outside them is out of scope.
- **Deliverable-oriented:** each work package ends in something that can be checked: a file, a running system or a recorded result.
- **No overlap:** each piece of work belongs to exactly one work package.
- **Owner:** every work package is owned by the DevOps engineer.

## 2. WBS hierarchy

```
1 FlyNest platform (152 hours)
├── 1.1 Project management ............ 12 h
├── 1.2 Application .................... 20 h
├── 1.3 Infrastructure and environments 22 h
├── 1.4 Kubernetes and deployment ...... 19 h
├── 1.5 CI/CD with Jenkins ............. 15 h
├── 1.6 Observability and reliability .. 20 h
├── 1.7 Data flow ...................... 16 h
└── 1.8 Documentation and handover ..... 28 h
```

Effort is planned at 7–8 hours per working day over 20 working days (1–30 December 2026).

## 3. WBS dictionary

### 1.1 Project management (12 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.1.1 | Kickoff setup | Application selected; private repository with the lead as collaborator; Redmine project | Row accepted; first commit is application code only; lead can open the repository | W1 |
| 1.1.2 | Planning documents | BRD, SRS, WBS, Project Plan, Technical Specification v1 | All five on Redmine and approved at Checkpoint 1 | W1 |
| 1.1.3 | Redmine plan | One Epic per week (`W<n> · <goal>`), Stories under Epics, Tasks of 8 hours or less with dates and estimates | Every Task has a parent Story and Epic; nothing floats | W1 |
| 1.1.4 | Daily reporting | Start-of-day plan, notes, end-of-day time logs with activity and comment, evidence, AI Contributed Hours, `BLOCKED:` notes | Every working day logged the same day; commits carry `refs #<ticket>` | All |
| 1.1.5 | Checkpoint evidence and demos | Evidence page with links in Redmine before each checkpoint; 15-minute live demo | Checkpoint passed on the day | W1–W4 |
| 1.1.6 | Cost checks | Cost Explorer filtered by the Owner tag, recorded on the cost Task | Checked at least twice a week; scale-down before weekends and holidays recorded | All |
| 1.1.7 | Risks and issues | Risk register in the plan; Bugs and Incidents in Redmine | Each risk has an owner and mitigation; no hidden failures | All |

### 1.2 Application (20 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.2.1 | auth-service | Register, login, JWT (RS256), JWKS, rate limit, admin seed | Unit tests pass | W1 |
| 1.2.2 | flight-service and seed | Airports, search with cache fallback, holds, release, seed for 45 days | Search returns seeded flights | W1 |
| 1.2.3 | booking-service and hold-expiry | Booking state machine, pay, cancel with refund, events, expiry and reconciliation job | All state tests pass | W1 |
| 1.2.4 | payment-service | Simulated gateway with test cards, idempotency, refunds | Every test card behaves as specified | W1 |
| 1.2.5 | notification-service and Mailpit | Event consumer, templates, duplicate safety, dead-letter queue | Three email types arrive in Mailpit | W1 |
| 1.2.6 | web front end | React pages, API client, security headers | Full journey works in the browser | W1 |
| 1.2.7 | Data generator | Realistic searches, bookings, abandons, cancellations | Runs 30 minutes with no unexpected errors | W1 |
| 1.2.8 | Tests | Unit tests per service; end-to-end smoke test | All pass twice in a row | W1 |
| 1.2.9 | Local run | Database init script, migrations, Docker Compose | `docker compose up` starts everything healthy on a clean laptop | W1 |
| 1.2.10 | Container images | Multi-stage, non-root Dockerfiles with version build arguments | Images build; no secrets inside; Trivy runs | W2 |
| 1.2.11 | P2 features | Admin flights and bookings, round trip, departure reminder | Each feature tested | W2 |

### 1.3 Infrastructure and environments (22 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.3.1 | AWS access secured | MFA on, new access key, key only in a local credential store | Console shows MFA; no key in any file | W1 |
| 1.3.2 | Terraform state backend | State bucket, versioned, encrypted, with native locking | `terraform init` uses the remote state | W2 |
| 1.3.3 | Network | VPC in the assigned range, public subnet, internet gateway, routes, security group (80 redirect and 443 only; no SSH, no monitoring port) | Created only by `terraform apply`; no NAT, no Elastic IP, no load balancer | W2 |
| 1.3.4 | Storage and registry | S3 buckets (backup, data-raw), ECR repositories with lifecycle rules | All private, encrypted, tagged and named by the rules | W2 |
| 1.3.5 | Server | One t3a.medium, gp3 30 GB encrypted, IMDSv2, standard CPU credits, IAM role with the trainee boundary, Session Manager | Reachable only through Session Manager; five tags present | W2 |
| 1.3.6 | Daily stop and start | EventBridge Scheduler stop and start; morning self-check email through SNS | Server stops every evening and returns healthy by itself | W2 |
| 1.3.7 | Tag and name validation | A check that every resource has the required tags and name prefix | Check runs before every apply and in the pipeline | W2 |
| 1.3.8 | Laptop VMs | One Vagrantfile: `dev` (2 vCPU, 4 GB) and `ops` (4 GB + 2 GB swap) | `vagrant up` builds both from code | W2 |
| 1.3.9 | Rebuild from zero | Destroy and rebuild PROD from code, timed | Platform returns healthy with no manual step; time recorded | W2 |

### 1.4 Kubernetes and deployment (19 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.4.1 | Cluster bootstrap | One script installs k3s and Argo CD Core, used by cloud-init and Vagrant | Same cluster version and tools in DEV and PROD | W2 |
| 1.4.2 | Manifests and GitOps | Kustomize base with DEV and PROD overlays; Argo CD Core app-of-apps; third-party tools from official Helm charts | Every service runs in containers on Kubernetes in both environments | W2 |
| 1.4.3 | Secrets | Parameter Store SecureString + External Secrets Operator | No secret in Git, images or manifests | W2 |
| 1.4.4 | Canary releases | Argo Rollouts canary with automatic Prometheus analysis | A bad release rolls back by itself with no downtime | W3 |
| 1.4.5 | Autoscaling | HPA for flight and booking services; KEDA on the RabbitMQ queue; k6 load test | Pods scale out and back under load, within the memory budget | W4 |
| 1.4.6 | Network and pod security | Default-deny NetworkPolicies; restricted Pod Security; non-root, read-only file systems | Only allowed service-to-service paths work | W4 |

### 1.5 CI/CD with Jenkins (15 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.5.1 | Jenkins as code | Jenkins on the ops VM with configuration as code and a plugin list; `Jenkinsfile` in the repository | Jenkins rebuilds from code; credentials only in its store | W2 |
| 1.5.2 | Build and push | Pipeline builds only changed services, tags images with the commit, pushes to ECR, checks tags and names | Images in ECR by digest | W2 |
| 1.5.3 | Quality and security gates | Unit tests, Gitleaks, Trivy (code, images, configuration), SBOM, Cosign signing | A failing test or a fixable high or critical finding stops the pipeline | W3 |
| 1.5.4 | DEV deployment | Digest committed to the DEV overlay; Argo CD syncs; smoke test after sync | A change reaches DEV with no manual step | W3 |
| 1.5.5 | PROD promotion | Jenkins approval step; same digest promoted; signature verified | Only the approval is manual; PROD runs the build that passed DEV | W3 |

### 1.6 Observability and reliability (20 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.6.1 | Cluster monitoring | Trimmed kube-prometheus-stack in DEV and PROD (node, pod and service metrics); Alertmanager to SNS email | CPU, memory, disk and network visible for both environments; a killed service alerts | W3 |
| 1.6.2 | Dashboards | Grafana on the ops VM reading DEV directly and PROD through a Session Manager tunnel | One Grafana shows DEV and PROD with an environment selector | W3 |
| 1.6.3 | Outside watchers and logs | CloudWatch status alarm, heartbeat alarm, CPU credit alarm; Fluent Bit logs to CloudWatch, 7 days | A stopped server still raises an email | W3 |
| 1.6.4 | Service level and dashboards | SLOs (availability and search latency in business hours), error budget, infrastructure and service dashboards | Service level measured and shown | W3 |
| 1.6.5 | Backups | `pg_dump` to S3 every 4 hours and before the evening stop; disk snapshot nightly | Backups listed in S3 with lifecycle rules | W4 |
| 1.6.6 | Restore drill | Timed restore onto a fresh environment | Recovery time (RTO) and data loss window (RPO) measured and written down | W4 |
| 1.6.7 | Failure tests | Kill a service under load, kill RabbitMQ, kill PostgreSQL, reboot the server, terminate the server | Each test recorded with result and recovery time | W4 |

### 1.7 Data flow (16 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.7.1 | Databricks set-up and path test | Free Edition account (own email); data-raw bucket; volume; one test run | File in S3 and in the volume; small job ran | W1 |
| 1.7.2 | Daily export | Kubernetes CronJob with its own role: changed records by `updated_at` → S3 raw by date → Files API upload → job started with the date | Runs every working day before the evening stop | W3 |
| 1.7.3 | Bronze and silver | Delta tables; `MERGE` on business keys; personal data masked; five data checks | A failed check fails the job and blocks the report | W4 |
| 1.7.4 | Gold and dashboard | Gold tables (revenue by route and class, load factor, cancellations, expired holds, refunds); AI/BI dashboard; Asset Bundle deployed by Jenkins | Today's numbers on the dashboard | W4 |
| 1.7.5 | Alerts and safe re-runs | Failure emails; same day run twice; backfill; rebuild silver and gold from raw | All four proven with evidence; run history for several days | W4 |

### 1.8 Documentation and handover (28 hours)

| ID | Work package | Deliverable | Acceptance criteria | Week |
| --- | --- | --- | --- | --- |
| 1.8.1 | Decision records | About 20 records: problem, options, decision, why, consequences | Every significant decision recorded and reviewed | W1–W4 |
| 1.8.2 | Recovery Plan and Test Report | Backup, restore and failure-test procedures and results, RTO and RPO | Another engineer could follow it | W4 |
| 1.8.3 | Cost Report | Current and monthly cost, controls, Cost Explorer evidence, port scan evidence | Figures match Cost Explorer | W4 |
| 1.8.4 | Operations Runbook | Daily operation, deploy, rollback, one page per alert, rebuild, data re-run and backfill, secret rotation | A second person can run the platform from it | W4 |
| 1.8.5 | Final Technical Specification | Architecture as built, components, interfaces, configuration | Matches what runs in PROD | W4 |
| 1.8.6 | Checkpoint 4 fixes | Fixes, documents and clean-up only (feature freeze) | All Checkpoint 4 comments closed | W5 |
| 1.8.7 | Presentation slides | At most 8 slides: problem, what I built and why, results | Submitted on Redmine | W5 |
| 1.8.8 | Release declaration | v1.0.0 tag; versions in PROD, measured results, cost, known issues | Submitted on Redmine (final freeze) | W5 |
| 1.8.9 | Demo rehearsal | Full 20-minute run twice, including the live change, alert, recovery and destroy | Rehearsal completes within time | W5 |
| 1.8.10 | Final presentation | Live handover meeting and questions | Delivered with the platform already running | W5 |
| 1.8.11 | Clean-up and close | Everything destroyed, proof on Redmine, reflection, tickets closed, time logs complete | Nothing billable left on AWS | W5 |

## 4. Deliverables by milestone

| Milestone | Date | Work packages completed |
| --- | --- | --- |
| Kickoff | Tue 1 Dec | 1.1.1, 1.3.1 |
| Checkpoint 1 · Plan approved | Fri 4 Dec | 1.1.2, 1.1.3, 1.2.1–1.2.9, 1.7.1 |
| Checkpoint 2 · Platform live | Fri 11 Dec | 1.2.10, 1.2.11, 1.3.2–1.3.9, 1.4.1–1.4.3, 1.5.1, 1.5.2 |
| Checkpoint 3 · Safe changes, visible health | Fri 18 Dec | 1.4.4, 1.5.3–1.5.5, 1.6.1–1.6.4, 1.7.2 |
| Checkpoint 4 · Ready for handover | Thu 24 Dec | 1.4.5, 1.4.6, 1.6.5–1.6.7, 1.7.3–1.7.5, 1.8.1–1.8.5 |
| Feature freeze | Mon 28 Dec | 1.8.6, 1.8.7 |
| Final freeze | Tue 29 Dec | 1.8.7–1.8.9 |
| Final presentation | Wed 30 Dec | 1.8.10, 1.8.11 |

Ongoing work packages 1.1.4–1.1.7 (reporting, cost checks, risks) run every working day.

## 5. Coverage of business objectives

| Business objective | Work packages |
| --- | --- |
| 1 Live system and test copy | 1.3.5, 1.3.8, 1.4.2 |
| 2 Nothing built by hand | 1.3.2–1.3.9, 1.4.1, 1.5.1 |
| 3 Containers on Kubernetes | 1.2.10, 1.4.1, 1.4.2 |
| 4 Safe, automatic releases | 1.4.4, 1.5.2–1.5.5 |
| 5 Problems found before customers notice | 1.6.1–1.6.4 |
| 6 Data is safe | 1.6.5–1.6.7, 1.8.2 |
| 7 Security | 1.3.3, 1.3.5, 1.4.3, 1.4.6, 1.5.3 |
| 8 Daily business report | 1.7.1–1.7.5 |
| 9 Controlled cost | 1.1.6, 1.3.6, 1.8.3 |
| 10 Run by others | 1.8.1, 1.8.2, 1.8.4, 1.8.5 |

## 6. Tracking

Each work package is tracked in Redmine as one or more Tasks (8 hours or less) under a Story and a weekly Epic. Time is logged against Tasks; every commit references its Task.
