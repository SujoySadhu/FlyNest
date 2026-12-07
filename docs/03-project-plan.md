# FlyNest — Project Management Plan

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |
| 1.1 | 7 Dec 2026 | Sujoy (trainee 30259) | Re-planned to the final freeze on Thu 24 Dec; cost for the whole engagement; new schedule risk |

## 1. Introduction

### 1.1 Purpose
This plan defines how the FlyNest project will be delivered, monitored and controlled: scope, schedule, cost, quality, resources, communication, risk and change.

### 1.2 Project overview
FlyNest is a flight-booking product that currently runs only on a developer's laptop. The project makes it production-ready: a test environment and a live environment built from code, safe automatic releases, monitoring, backups, security, cost control and a daily business report.

### 1.3 Objectives

| ID | Objective | Measure of success |
| --- | --- | --- |
| O1 | Live system and a test copy | FlyNest running in DEV and PROD |
| O2 | Nothing built by hand | Full destroy and rebuild from code, timed |
| O3 | Containers on Kubernetes | Every part running as a pod in both environments |
| O4 | Safe, automatic releases | Approved change reaches PROD; a bad release rolls back without downtime |
| O5 | Problems found before customers notice | Alerts arrive by email; service level measured |
| O6 | Data is safe | Restore proven; recovery time and data loss measured |
| O7 | Security | No secrets in code; least access; only ports 80 and 443 open |
| O8 | Daily business report | Report produced automatically every working day |
| O9 | Controlled cost | Monthly cost known and kept low |
| O10 | Run by others | Platform rebuilt by another person from the runbook |

## 2. Scope management

### 2.1 Scope statement
Build and operate the platform for the existing FlyNest application, then hand it over with documentation.

### 2.2 Deliverables

| Deliverable | Due |
| --- | --- |
| Business Requirements, Work Breakdown Structure, Project Plan, Technical Specification v1 | Fri 4 Dec |
| DEV and PROD environments built from code | Fri 11 Dec |
| Release pipeline, monitoring and alerting | Fri 18 Dec |
| Backups and restore, failure tests, security hardening, daily business report | Thu 24 Dec |
| Operations Runbook, Recovery Plan and Test Report, Cost Report, final Technical Specification, decision records | Thu 24 Dec |
| Release v1.0.0, release declaration, presentation slides (final freeze) | Thu 24 Dec, 17:00 |
| Final presentation, live teardown, clean-up proof and reflection | Mon 28 or Tue 29 Dec |

### 2.3 Exclusions
New application features, real payments, real airline data, mobile apps and emails to real addresses.

### 2.4 Work breakdown
The work is broken down in the Work Breakdown Structure and tracked in Redmine with exactly the same structure: one Epic per week, with Stories and Tasks of a day or less.

### 2.5 Architecture and tool choices
The architecture, and every tool choice with the alternatives considered, are described in the Technical Specification and the architecture diagram; each significant choice also has a decision record.

## 3. Project organization

| Role | Person | Responsibilities |
| --- | --- | --- |
| Client and reviewer | Engineering lead (trainer) | Approves the plan and each checkpoint; answers open questions |
| DevOps engineer | Sujoy | Plans, builds, operates, documents and hands over the platform |

## 4. Schedule management

### 4.1 Milestones

| Milestone | Date | Exit criteria |
| --- | --- | --- |
| Kickoff | Tue 1 Dec | Repository with application code only; Redmine project set up |
| Checkpoint 1 · Plan approved | Fri 4 Dec | Application running locally; planning documents approved; data path tested once |
| Checkpoint 2 · Platform live | Fri 11 Dec | DEV and PROD built from code; all services on Kubernetes |
| Checkpoint 3 · Safe changes, visible health | Fri 18 Dec | Approved releases with automatic rollback; alerts and service level |
| Checkpoint 4 and final freeze | Thu 24 Dec, 17:00 | Restore proven; failure tests; security; daily report; handover documents; v1.0.0 tagged; release declaration and slides submitted; servers stopped |
| Final presentation | Mon 28 or Tue 29 Dec | Live demonstration; everything destroyed live; clean-up proof and reflection posted the same day |

### 4.2 Schedule

| Week | Dates | Goal | Main work |
| --- | --- | --- | --- |
| 1 | 1–4 Dec | Plan the engagement and run FlyNest locally | Repository and Redmine; application running locally; data path test; planning documents |
| 2 | 7–11 Dec | Put FlyNest live in DEV and PROD from code | Terraform for AWS; PROD server; daily stop and start; k3s and Argo CD; DEV and tools machines; container images; Jenkins pipeline; secrets |
| 3 | 14–18 Dec (no work 16 Dec) | Release safely and see the health of every service | Test and security gates; image signing; approval step; canary releases; monitoring, alerts, dashboards, service levels; daily export |
| 4 | 21–24 Dec | Protect the data, secure the platform and document it | Backups and restore drill; failure tests; network and pod security; autoscaling; report tables and dashboard; handover documents |
| 5 | 28–29 Dec | Hand over and clean up | Rehearsal; presentation; live teardown; clean-up proof; reflection |

Week 4 also holds the freeze work: final check, slides, the v1.0.0 tag and the release declaration. Each working day is planned at 8 hours at most (8.5 hours on 7 Dec). Detailed tasks, dates and estimates are kept in Redmine and the Work Breakdown Structure.

### 4.3 Schedule contingency
The handover documents are written while the work happens (the Runbook starts on 18 Dec), so the last week only finishes them. If a week slips, estimates and the order of tasks are reviewed first; nothing is removed from scope without the client's agreement, and the ten objectives are never cut.

## 5. Cost management

### 5.1 Estimate

| Item | Approximate monthly cost (US$) |
| --- | --- |
| Server (about 10 hours a day on working days) | 7–9 |
| 30 GB disk | 2.5–3 |
| Public IPv4 address (while running) | 1–1.5 |
| S3, ECR, snapshots | under 1 |
| CloudWatch and SNS | under 1 |
| **Total** | **about 12–15** |

Running all the time would cost about US$35–40 per month.

**Whole engagement (7–29 December).** The server runs about 10 hours on each of 15 working days and is stopped from the evening of 24 December to the morning of 28 December. Server about US$6, disk about US$2, public address under US$1, everything else about US$1: **about US$9 in total, at most US$12.** Everything is destroyed on the presentation day, so nothing is charged afterwards.

### 5.2 Controls
- Server stopped every evening, before weekends and holidays, and from 24 to 28 December.
- Old images and backups expire automatically.
- Cost checked in Cost Explorer twice a week.
- Everything destroyed live on the presentation day, with proof that nothing is left.

## 6. Quality management

### 6.1 Standards

| Area | Standard |
| --- | --- |
| Repository | One private GitHub repository (monorepo) for application, infrastructure, deployment and documents |
| Source control | `main` always deployable; one short branch per task; changes merged by pull request; no force-push |
| Traceability | Every commit references its Redmine ticket |
| Releases | Images tagged with the commit and deployed by digest; semantic versions |
| Infrastructure | Everything created from code; naming and tagging rules checked before every change |
| Security | Secret scan and vulnerability scan block the pipeline |
| Decisions | Every significant choice recorded as a decision record |

### 6.2 Definition of done
A task is done when its acceptance criteria are met, evidence (output, screenshot or link) is attached to the ticket, and the real hours are logged.

### 6.3 Reviews
Each checkpoint is a formal review by the client against the milestone exit criteria.

## 7. Resource management

| Resource | Allocation |
| --- | --- |
| PROD server | One t3a.medium (2 vCPU, 4 GiB); about 2.65 GB planned, 1.35 GB spare |
| Laptop (16 GB) | DEV machine 4 GB; tools machine 4 GB; about 4 GB for everyday use |
| Services and tools | AWS (allowed services only), GitHub, Redmine, Jenkins, Terraform, Vagrant, Databricks Free Edition |

## 8. Communication management

| Communication | Audience | Frequency | Channel |
| --- | --- | --- | --- |
| Daily plan and progress notes | Engineering lead | Every working day | Redmine |
| Time logs and evidence | Engineering lead | End of every working day | Redmine |
| Blockers | Engineering lead | Same day | Redmine note starting with `BLOCKED:` and a direct message |
| Checkpoint review | Engineering lead | Weekly | Live demonstration and evidence page |
| Incidents | Engineering lead | When they occur | Redmine Incident |

## 9. Risk management

Risks are reviewed daily and at every checkpoint.

| ID | Risk | Probability | Impact | Response |
| --- | --- | --- | --- | --- |
| R1 | Platform tools exceed the server's 4 GiB | Medium | High | Memory limits on every pod; measured in Week 2; optional extras dropped first |
| R2 | Running out of time | Medium | High | Application frozen; at most 8 planned hours a day; re-planning recorded in Redmine |
| R3 | AWS refuses a resource (tag, name, size, boundary) | High early on | Low | Tags and names defined once and checked before every change |
| R4 | Jenkins and DEV need AWS access from the laptop | Medium | Medium | Narrow, short-lived access, agreed with the client |
| R5 | A secret leaks | Low | High | Secret scan blocks commits; immediate rotation; Incident raised |
| R6 | Databricks daily quota exhausted | Medium | Medium | One run per day; raw data kept so any day can be re-run |
| R7 | Public address changes after each daily start | Certain | Low | Deployments pull from Git; morning email reports the address |
| R8 | Laptop or internet failure on a checkpoint day | Low | High | Everything in Git and AWS; rehearsal one day early |
| R9 | Short final week: the freeze moved to Thu 24 Dec | High | High | Freeze work planned inside Week 4; Runbook started on 18 Dec; final check on the morning of 24 Dec |

## 10. Change management

- Changes to scope, schedule or design are raised as a note on the affected Redmine ticket.
- Significant design changes are recorded as a new or updated decision record.
- Schedule changes move the ticket dates in Redmine with a note; nothing is deleted.
- The client approves changes that affect a checkpoint deliverable.

## 11. Assumptions, constraints and dependencies

**Assumptions**
- The client provides AWS access and the network range.
- The client reviews each checkpoint on its scheduled day.

**Constraints**
- One AWS region (us-east-1); one server; no NAT gateway, Elastic IP or load balancer; allowed services only.
- Everything created from code; administrative access only through Session Manager.
- Server stopped every evening; logs kept seven days.
- No work on 16 and 25 December.

**Dependencies**
- Databricks Free Edition availability.
- Client answers to open questions (network range, laptop access to AWS).

## 12. Approval

| Role | Name | Decision | Date |
| --- | --- | --- | --- |
| Client (engineering lead) | | Approved / Changes requested | |
