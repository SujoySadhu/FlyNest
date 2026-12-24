# FlyNest — Work Breakdown Structure

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |
| 1.1 | 7 Dec 2026 | Sujoy (trainee 30259) | Rebuilt to match the Redmine Epics, Stories and Tasks; re-planned to the 24 Dec freeze |
| 1.2 | 24 Dec 2026 | Sujoy (trainee 30259) | Added the tasks T2.3.5 and T4.2.3, created during the project; estimates as in Redmine; number of slides as in the demo plan |

## 1. Introduction

### 1.1 Purpose
This document breaks the FlyNest project into deliverables and tasks, so that all work is defined, estimated and scheduled.

### 1.2 Structure
- **Same structure as Redmine:** one Epic per week (W1–W5), each split into Stories (deliverables) and Tasks. The IDs, names, estimates and dates here are the ones in Redmine.
- **Tasks of a day or less:** no task is longer than 6 hours; a task over two days is one piece of work split by time, not by content.
- **At most 8 hours a day:** the plan fills 8 hours per working day (8.5 hours on 7 Dec). No work on 16 and 25 December.
- **100% rule:** the Tasks together contain all the work of the project; anything outside them is out of scope.
- **Done when:** each Task's acceptance criteria and evidence are written in its Redmine ticket.

## 2. Hierarchy

```
FlyNest platform (148.5 h)
├── W1 Plan the engagement and run FlyNest locally .............. 28 h
├── W2 Put FlyNest live in DEV and PROD from code ............... 43.5 h
├── W3 Release safely and see the health of every service ....... 30 h
├── W4 Protect the data, secure the platform and document it .... 38 h
└── W5 Hand over and clean up ................................... 9 h
```

## 3. Work packages and tasks

### W1 · Plan the engagement and run FlyNest locally (28 h)

**Milestone:** Checkpoint 1 · Plan approved — Fri 4 Dec

#### S1.1 Project is set up and traceable (8 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T1.1.1 | Read the project guidelines, set up the repository, invite the collaborator and set up the Redmine project | #659202 | 8 h | 1 Dec |

#### S1.2 FlyNest runs on my machine (9 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T1.2.1 | Add the FlyNest application to the repository in one clean first commit | #659548 | 3 h | 1–2 Dec |
| T1.2.2 | Run FlyNest locally with Docker Compose and verify it | #659549 | 4 h | 2 Dec |
| T1.2.3 | Redesign the web UI to be simple and elegant | #659635 | 2 h | 3 Dec |

#### S1.3 Data path is proven early (3 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T1.3.1 | Prove the data path to Databricks | #659684 | 3 h | 3 Dec |

#### S1.4 Plan is approved by the client (8 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T1.4.1 | Write the planning documents and architecture diagram v1 | #659686 | 6 h | 3–4 Dec |
| T1.4.2 | Publish the Checkpoint 1 evidence page and present | #660079 | 2 h | 4 Dec |

### W2 · Put FlyNest live in DEV and PROD from code (43.5 h)

**Milestone:** Checkpoint 2 · Platform live — Fri 11 Dec

#### S2.1 AWS foundation is built from code (12.5 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T2.1.1 | Create the Terraform backend, network and tagging rules | #660025 | 5.5 h | 7–8 Dec |
| T2.1.2 | Create the ECR repositories and S3 buckets | #660026 | 2 h | 8 Dec |
| T2.1.3 | Create the PROD server with its role and Session Manager | #660027 | 3 h | 8 Dec |
| T2.1.4 | Automate the daily stop, start and morning self-check | #660028 | 2 h | 9 Dec |

#### S2.2 DEV and PROD run the same cluster (6 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T2.2.1 | Write the bootstrap script for k3s and Argo CD | #660030 | 3 h | 9 Dec |
| T2.2.2 | Build the dev and ops VMs from one Vagrantfile | #660031 | 3 h | 9 Dec |

#### S2.3 FlyNest runs in DEV and PROD (16 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T2.3.1 | Harden the container images | #660033 | 3 h | 10 Dec |
| T2.3.2 | Set up Jenkins and the build-and-push pipeline | #660034 | 3 h | 10 Dec |
| T2.3.3 | Deploy FlyNest to DEV and PROD with Argo CD | #660035 | 3.5 h | 11 Dec |
| T2.3.4 | Rebuild PROD and DEV from zero and present Checkpoint 2 | #660036 | 1.5 h | 11 Dec |
| T2.3.5 | Rebuild everything with one command | #662147 | 5 h | 11 Dec |

#### S2.4 Second-priority features are added (3 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T2.4.1 | Add admin pages, round trip and departure reminders | #660038 | 3 h | 10–11 Dec |

#### S2.5 Checkpoint 1 feedback is answered (6 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T2.5.1 | Align documents to the Documentation Guideline and re-plan to the 24 Dec freeze | #661139 | 6 h | 7 Dec |

### W3 · Release safely and see the health of every service (30 h)

**Milestone:** Checkpoint 3 · Safe changes, visible health — Fri 18 Dec

#### S3.1 Changes reach PROD safely (15 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T3.1.1 | Add test and security gates to the pipeline | #660040 | 5 h | 14 Dec |
| T3.1.2 | Deploy to DEV automatically with smoke tests | #660041 | 3 h | 14 Dec |
| T3.1.3 | Add the PROD approval and promotion step | #660042 | 2 h | 15 Dec |
| T3.1.4 | Release PROD with an Argo Rollouts canary | #660043 | 3 h | 15 Dec |
| T3.1.5 | Rehearse a bad release rolling back by itself | #660044 | 2 h | 18 Dec |

#### S3.2 Every service's health is visible (12 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T3.2.1 | Run the monitoring stack in DEV and PROD with email alerts | #660046 | 3 h | 15 Dec |
| T3.2.2 | Show DEV and PROD in Grafana on the ops VM | #660047 | 4 h | 17 Dec |
| T3.2.3 | Add the CloudWatch alarms and heartbeat | #660048 | 1 h | 17 Dec |
| T3.2.4 | Define the SLOs and build the dashboards | #660049 | 3 h | 17 Dec |
| T3.2.5 | Publish the Checkpoint 3 evidence page and present | #660050 | 1 h | 18 Dec |

#### S3.3 Business data flows every day (3 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T3.3.1 | Schedule the daily export to S3 and Databricks | #660052 | 3 h | 18 Dec |

### W4 · Protect the data, secure the platform and document it (38 h)

**Milestone:** Checkpoint 4 and final freeze — Thu 24 Dec, 17:00 (v1.0.0 tag, release declaration and slides submitted; servers stopped)

#### S4.1 Data is protected and failures are rehearsed (8 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T4.1.1 | Back up the databases and disk automatically | #660054 | 3 h | 21 Dec |
| T4.1.2 | Prove a timed restore | #660055 | 2 h | 21 Dec |
| T4.1.3 | Run the five failure tests | #660056 | 3 h | 21 Dec |

#### S4.2 Platform is secured and scales (8 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T4.2.1 | Lock down networking, pod security and access | #660058 | 3 h | 22 Dec |
| T4.2.2 | Autoscale under a load test | #660059 | 2 h | 22 Dec |
| T4.2.3 | Make PROD follow a release branch that only the promotion job moves | #664309 | 3 h | 22 Dec |

#### S4.3 Daily business report works (6.5 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T4.3.1 | Build the bronze and silver tables with data checks | #660061 | 3 h | 22 Dec |
| T4.3.2 | Build the gold tables and dashboard as code | #660062 | 2.5 h | 22–23 Dec |
| T4.3.3 | Prove failure alerts, re-runs, backfill and rebuild | #660063 | 1 h | 23 Dec |

#### S4.4 Handover documents are ready (15.5 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T4.4.1 | Write the Recovery Plan, Test Report, Cost Report and Production Hardening Roadmap | #660065 | 3 h | 23 Dec |
| T4.4.2 | Write the Operations Runbook and have someone else test it | #660066 | 3 h | 18–24 Dec |
| T4.4.3 | Finish the Technical Specification, decision records and architecture diagram v2 | #660067 | 2 h | 24 Dec |
| T4.4.4 | Present Checkpoint 4 and stop servers for the holiday | #660068 | 2 h | 24 Dec |
| T4.4.5 | Final check and fixes before the freeze | #660070 | 1.5 h | 24 Dec |
| T4.4.6 | Make the presentation slides (12, as in the demo plan) | #660071 | 2.5 h | 23 Dec |
| T4.4.7 | Tag v1.0.0 and submit the release declaration and slides on Redmine | #660072 | 1.5 h | 24 Dec |

### W5 · Hand over and clean up (9 h)

**Milestone:** Final presentation — Mon 28 or Tue 29 Dec (live demo, live destroy, clean-up proof and reflection the same day)

#### S5.1 Platform is ready for handover (5 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T5.1.4 | Rehearse the demo, incident drills, practical tasks and the destroy | #660073 | 5 h | 28 Dec |

#### S5.2 Handover is complete (4 h)

| ID | Task | Redmine | Estimate | Day |
| --- | --- | --- | --- | --- |
| T5.2.1 | Present the platform to the client | #660075 | 1 h | 29 Dec |
| T5.2.2 | Destroy everything on AWS and post the proof | #660076 | 1 h | 29 Dec |
| T5.2.3 | Write the reflection and close the project | #660077 | 2 h | 29 Dec |

## 4. Coverage of the client's must-haves

| # | Must-have (BRD section 5) | Stories |
| --- | --- | --- |
| 1 | A live system and a test copy | S2.2, S2.3 |
| 2 | Nothing built by hand | S2.1, S2.2, S2.3 |
| 3 | Containers on Kubernetes | S2.2, S2.3 |
| 4 | Safe, automatic releases | S3.1 |
| 5 | Problems found before customers notice | S3.2 |
| 6 | Data is safe | S4.1 |
| 7 | Security | S2.1, S3.1, S4.2 |
| 8 | Business data works for the business | S1.3, S3.3, S4.3 |
| 9 | Controlled cost | S2.1, S4.4 |
| 10 | The system can be run by others | S4.4, S5.1 |

## 5. Tracking

Every Task is tracked in Redmine with its estimate, dates and evidence. Time is logged against Tasks every day, and every commit references its Task. When the plan changes, Redmine and this document are updated together.
