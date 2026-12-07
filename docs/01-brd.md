# FlyNest — Business Requirements Document

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |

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

## 5. Stakeholders

| Stakeholder | Role | Interest |
| --- | --- | --- |
| Client (engineering lead) | Approves the plan and each checkpoint | A reliable, affordable, well-documented platform |
| Customers | Book and manage flights | The site works and bookings are never lost |
| FlyNest managers | Read the daily report | Correct daily numbers on revenue, routes and cancellations |
| DevOps engineer | Plans, builds and hands over the platform | Clear requirements and timely approvals |

## 6. Scope

**In scope**
- Running the existing application in a test environment and a live environment, built only from code.
- Automatic, safe releases; monitoring and alerts; backups and a proven restore.
- Security, cost control and a daily business report.
- Documents for operation and handover.

**Out of scope**
- New application features.
- Real payments (a simulated payment gateway is used), real airline data and a mobile app.

## 7. Constraints

| Area | Constraint |
| --- | --- |
| Time | 1–30 December 2026, with weekly checkpoints and a final handover |
| Hosting | One small AWS server in one region, using only the services the client allows |
| Cost | Kept minimal: the server is stopped every night and everything is removed at handover |
| Data platform | Databricks Free Edition, within its daily limits |

## 8. Assumptions

- The client provides AWS access, the region and the network range.
- Application features are frozen after Week 1, so the effort goes into the platform.
- The client reviews each checkpoint on its scheduled day.

## 9. Success criteria

1. Each checkpoint is passed on its day.
2. All ten needs are demonstrated live at handover.
3. The monthly running cost is known and stays low.
4. Another engineer can run the platform using the handover documents.

## 10. Approval

| Role | Name | Decision | Date |
| --- | --- | --- | --- |
| Client (engineering lead) | | Approved / Changes requested | |
