# FlyNest Recovery Plan and Test Report

| Field | Value |
| --- | --- |
| Version | 1.2 |
| Date | 24 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Applies to | FlyNest PROD |
| Ticket | [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065) |

This document defines how FlyNest PROD is recovered after a failure, and reports the results of the recovery tests. All times are Dhaka
time.

**Summary**

| Objective | Target | Measured |
| --- | --- | --- |
| Recovery time (RTO), whole server lost | Under 30 minutes | **26 min 27 s** ([recovery drill, 23 Dec](reports/recovery-drill.md)) |
| Recovery time (RTO), one database lost | Under 30 minutes | **9 min 17 s** ([restore test, 21 Dec](reports/restore-test.md)) |
| Data loss (RPO) | 4 hours or less | **About 10 and 13 minutes** in the two tests. The design limit is about 4 hours |

No booking was lost in either test.

# Part 1: Recovery plan

## 1. Protected data

| Item | Location of the copy | Frequency | Retention |
| --- | --- | --- | --- |
| Five databases: auth, flights, bookings, payments, notifications | S3 bucket `trainee-30259-flynest-s3-backup`, folder `pg/` | 08:40, 12:40 and 16:40, while PROD runs | 7 days |
| Server, network, roles, schedules | Terraform code in Git | Every merge | Permanent |
| Applications and settings | Git, branch `release/prod`, deployed by Argo CD | Every approved release | Permanent |
| Container images | ECR, signed and identified by digest | Every build | The newest 10 per service |
| Secrets | AWS Parameter Store, and the folder `secrets/` on the workstation (not in Git) | At every change | Until deletion |
| Business data | Raw files in S3. Databricks can rebuild all tables from its copy | Daily at 16:30 | Until the end of the project |
| Service logs | CloudWatch | Continuous | 7 days |

**Excluded data:** the search cache in Redis, the Prometheus history, test emails in Mailpit, and messages that wait in RabbitMQ when the
disk is lost. FlyNest operates without this data.

**Disk snapshots are not used,** because the academy's permissions do not allow trainees to create them. Infrastructure code and database
copies replace them ([ADR-0017](adr/0017-backup-strategy.md)).

## 2. Responsibilities

| Role | Assigned to | Task |
| --- | --- | --- |
| Detection | Alert emails or customer reports | Response to each alert: [Runbook 7](06-runbook.md#7-alert-response) |
| Decision and recovery | Sujoy | Execution of this plan and [Runbook 10](06-runbook.md#10-backup-and-restore) |
| Information | Engineering lead | Informed when customers are affected for more than a few minutes, and after the recovery |

**Required access:** the AWS profile `flynest`, the repository, Terraform and the folder `secrets/`.

## 3. Response to each failure

| Failure | Detection | Response | Expected recovery |
| --- | --- | --- | --- |
| A pod stops | Kubernetes | None. Kubernetes starts a new pod | Seconds |
| Redis stops | Email `RedisDown` | Login and search continue. If Redis does not return, its pod is deleted (Runbook 7.9) | Minutes |
| RabbitMQ restarts | Email `HighErrorRate` | None. The services reconnect. Booking is unavailable meanwhile | About 30 seconds |
| A faulty release | Canary check, or `HighErrorRate` | The canary check stops the release. Otherwise: Jenkins, `ACTION` = `rollback` (Runbook 4.4) | 1 to 5 minutes |
| A manual change in the cluster | Argo CD | None. Argo CD restores the state from Git | Seconds |
| The server restarts | CloudWatch alarm, if the restart takes long | None. All services start automatically | About 2.5 minutes |
| **A database is damaged or deleted** | Email `HighErrorRate` | Restore from the newest copy (Runbook 10.4) | About 10 minutes |
| **The server or its disk is lost** | Email of the CloudWatch heartbeat alarm | New server and restore of all databases (section 4) | Under 30 minutes |
| A backup fails | Email `DbBackupFailed` | Check of the log and a manual backup (Runbook 10.6) | Minutes |
| A secret is exposed | Gitleaks or a person | Immediate replacement (Runbook 5.4 to 5.6). The engineering lead is informed | Within one hour |
| The AWS region fails | AWS status page | None. There is no second region ([roadmap](reports/production-hardening-roadmap.md)) | Unknown |

## 4. Recovery after the loss of the server

The commands and their expected output are in [Runbook 10.5](06-runbook.md#105-restore-the-whole-server).

1. If the old server still responds, create a final backup. No data is lost in this case.
2. Select the newest complete backup run. It contains five files, one for each database.
3. Build a new server with one Terraform command. Kubernetes and Argo CD are installed automatically.
4. Wait until all Argo CD applications are healthy. The databases are still empty.
5. Restore all five databases with `restore-all.sh`. They come from the same run, so that bookings, payments and seats are consistent.
6. Run the smoke test. The recovery is complete when it reports `Booking journey passed`.

**Loss of the complete AWS environment,** including the images and the backups in S3: `setup-all.sh` rebuilds all resources from the copies that
`destroy-all.sh` saved on the workstation ([Runbook 13.3](06-runbook.md#133-destroy-and-rebuild-all-environments)). After an unplanned loss, only the
copies of the last planned destruction exist on the workstation. Later changes are lost.

# Part 2: Test report

## 5. Rehearsed failures

| Date | Failure | Recovery time | Effect on customers | Data lost |
| --- | --- | --- | --- | --- |
| 11 Dec | PROD server deleted and rebuilt (before database backups existed) | About 15 min | None. PROD was not in use | Test data |
| 18 Dec | Release in which 30% of the requests fail | 60 s, automatic | About 15% of the booking requests failed for one minute | None |
| 21 Dec | Database `bookings` deleted | **9 min 17 s** | Booking pages unavailable | None |
| 21 Dec | Pod of `booking-service` deleted | 12 s, automatic | None | None |
| 21 Dec | Redis paused for 2 minutes | Immediate, when Redis responded again | Slightly slower login | None |
| 21 Dec | RabbitMQ pod deleted | About 30 s, automatic | Booking unavailable for about 30 s | No waiting message. An event sent during the interruption can be lost (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)) |
| 21 Dec | Wrong image set manually | About 1 s, automatic | None | None |
| 21 Dec | Server restarted, twice | About 2.5 min, automatic | Website unavailable for about 2 min | None |
| 23 Dec | **PROD server and its disk deleted** | **26 min 27 s** | Website unavailable | **None** |
| 24 Dec | Everything destroyed as planned: AWS, DEV and ops VMs (second run) | 2 h 20 min, including a network interruption | Website unavailable at night | None. The backup was created shortly before |

**Detailed reports:** [rebuild log](reports/rebuild-log.md), [rollback rehearsal](reports/rollback-rehearsal.md),
[restore test](reports/restore-test.md), [failure tests](reports/failure-tests.md), [recovery drill](reports/recovery-drill.md).

## 6. Verification of the data

On 23 December, the bookings were counted before and after the recovery. Both results were equal: 13 cancelled (136,240.00 BDT) and
2 confirmed (16,640.00 BDT). The smoke test then created, paid and cancelled a new booking on the new server.

## 7. Improvements from the tests

| Finding | Improvement |
| --- | --- |
| No alert reported the failure of Redis, while the login rate limit was inactive | New alert `RedisDown`, verified on 22 Dec |
| A manual restore required many commands | `restore-all.sh` restores all five databases in 48 seconds |
| The database users of other services could connect to a restored database | The restore procedure removes this right |
| Most of the time was lost between the steps | The Runbook states what is checked every minute |

## 8. Known limitations

| Limitation | Reason |
| --- | --- |
| Up to about 4 hours of changes can be lost | Backups are created every 4 hours |
| The website is unavailable while the server is rebuilt | PROD runs on one server |
| A failure of the region affects all copies | All copies are in one AWS region and one account |
| The recovery does not start automatically | It is started by a person. PROD is stopped and not monitored outside 08:00 to 17:00 |
| Booking depends on RabbitMQ | Bug [#664033](https://redmine.bjitgroup.com/issues/664033) |

The [Production Hardening Roadmap](reports/production-hardening-roadmap.md) describes how these limitations can be removed, and the cost.

## Revision history

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 23 Dec 2026 | Sujoy (trainee 30259) | First version |
| 1.1 | 23 Dec 2026 | Sujoy (trainee 30259) | Formal language and uniform structure. The results are unchanged |
| 1.2 | 24 Dec 2026 | Sujoy (trainee 30259) | Complete rebuild of 24 December, and its limit after an unplanned loss |
