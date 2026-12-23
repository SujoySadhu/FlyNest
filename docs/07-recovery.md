# FlyNest: Recovery Plan and Test Report

> Version 1.0, 23 Dec 2026, Sujoy (trainee 30259). Ticket [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065).
> Times are Dhaka time.

**In short.** If the whole PROD server is lost, FlyNest is back with its bookings in under 30 minutes. We proved it on
23 Dec: **26 minutes 27 seconds, and no booking lost.** At most about 4 hours of changes can be lost.

| | Target | Measured |
| --- | --- | --- |
| **Recovery time (RTO)**, whole server lost | Under 30 minutes | **26 min 27 s** ([drill, 23 Dec](reports/recovery-drill.md)) |
| **Recovery time (RTO)**, one database lost | Under 30 minutes | **9 min 17 s** ([restore test, 21 Dec](reports/restore-test.md)) |
| **Possible data loss (RPO)** | 4 hours or less | **About 10 and 13 minutes** in the two tests. The design limit is about 4 hours |

# Part 1: the plan

## 1. What we protect, and where the copy is

| What | Where the copy is | How often | Kept |
| --- | --- | --- | --- |
| The five databases: auth, flights, bookings, payments, notifications | S3 bucket `trainee-30259-flynest-s3-backup`, folder `pg/` | 08:40, 12:40 and 16:40, while PROD runs | 7 days |
| Server, network, roles, schedules | Terraform code in Git | Every merge | Always |
| Applications and settings | Git, branch `release/prod`; Argo CD deploys it | Every approved release | Always |
| Container images | ECR, signed, found by their digest | Every build | The newest 10 per service |
| Secrets | AWS Parameter Store, and the `secrets/` folder on the laptop (not in Git) | When changed | Until deleted |
| Business data | S3 raw files; Databricks can build all tables again from its copy | Daily at 16:30 | Until the project ends |
| Service logs | CloudWatch | All the time | 7 days |

**Not protected, on purpose:** the search cache in Redis, Prometheus history, test emails in Mailpit, and messages that
wait in RabbitMQ when the disk is lost. FlyNest works without them.

**Why no disk snapshots:** the academy does not allow trainees to create them. The code and the database copies replace
them ([ADR-0017](adr/0017-backup-strategy.md)).

## 2. Who does what

| Role | Person | Task |
| --- | --- | --- |
| Finds the problem | Alert emails, or a customer | See Runbook 11 for each alert |
| Decides and restores | The platform engineer on duty (today: Sujoy) | Follows this plan and Runbook 13 |
| Is informed | The engineering lead | When customers are affected for more than a few minutes, and when it is over |

The person needs the AWS profile `flynest`, the repository, Terraform, and the `secrets/` folder.

## 3. What to do for each failure

| Failure | How we notice | What to do | Expect |
| --- | --- | --- | --- |
| One pod dies | Usually nobody does | Nothing: Kubernetes starts a new one | Seconds |
| Redis stops | Email `RedisDown` | Login and search keep working. If Redis does not return, delete its pod (Runbook 11.5) | Minutes |
| RabbitMQ restarts | Email `HighErrorRate` | Nothing: the services connect again. Booking pauses meanwhile | About 30 seconds |
| A bad release | The canary check, or `HighErrorRate` | The canary stops it by itself. If not: Jenkins, `ACTION` = `rollback` (Runbook 9.7) | 1 to 5 minutes |
| Somebody changes the cluster by hand | Argo CD | Nothing: Argo CD puts back what Git says | Seconds |
| The server restarts | Outside alarm, if it takes long | Nothing: everything starts by itself | About 2.5 minutes |
| **One database is damaged or deleted** | Email `HighErrorRate` | Restore it from the newest copy: Runbook 13, "Restore one database" | About 10 minutes |
| **The server or its disk is lost** | Email from the CloudWatch heartbeat | Build a new server and restore all databases (section 4) | Under 30 minutes |
| A backup fails | Email `DbBackupFailed` | Read its log, run it again by hand (Runbook 13) | Minutes |
| A secret leaks | Gitleaks, or a person | Make a new secret at once (Runbook 9.4 for the Jenkins key, 12 for the Databricks token), then inform the lead | Same hour |
| The AWS region fails | AWS status page | Wait. We have no second region ([roadmap](reports/production-hardening-roadmap.md)) | Unknown |

## 4. The worst case, step by step

The exact commands with their expected output are in [Runbook 13](06-runbook.md), "Bring back the whole server".

1. **If the old server still answers, make a last backup.** Then nothing is lost.
2. **Choose the newest complete backup run.** It has five files, one per database.
3. **Build a new server** with one Terraform command. It installs Kubernetes and Argo CD by itself.
4. **Wait until all Argo CD apps are healthy.** The databases are still empty.
5. **Restore all five databases** with `restore-all.sh`. All five come from the same run, so bookings, payments and seats
   fit together.
6. **Run the smoke test.** Recovery is finished when it says `Booking journey passed`.

If the whole AWS setup is lost, including the images: `setup-all.sh` builds everything ([rebuild log](reports/rebuild-log.md)).

# Part 2: the test report

## 5. What we broke, and what happened

| Date | We broke | Back after | Customers saw | Data lost |
| --- | --- | --- | --- | --- |
| 11 Dec | PROD server deleted and rebuilt (no database copies yet) | about 15 min | Not in use yet | Test data |
| 18 Dec | A release that fails 30% of its requests | 60 s, by itself | About 15% of booking requests failed for one minute | None |
| 21 Dec | The `bookings` database deleted | **9 min 17 s** | No booking pages meanwhile | None |
| 21 Dec | booking-service pod deleted | 12 s, by itself | Nothing | None |
| 21 Dec | Redis frozen for 2 minutes | At once when it answered again | Login slightly slower | None |
| 21 Dec | RabbitMQ pod deleted | about 30 s, by itself | Booking not possible for about 30 s | No waiting message; an event sent in that moment can be lost (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)) |
| 21 Dec | A wrong image set by hand | about 1 s, by itself | Nothing | None |
| 21 Dec | Server restarted, twice | about 2.5 min, by itself | No website for about 2 min | None |
| 23 Dec | **PROD server and its disk deleted** | **26 min 27 s** | No website meanwhile | **None** |

Details: [rebuild log](reports/rebuild-log.md), [rollback rehearsal](reports/rollback-rehearsal.md),
[restore test](reports/restore-test.md), [failure tests](reports/failure-tests.md), [recovery drill](reports/recovery-drill.md).

## 6. How we know that the data was complete

On 23 Dec we counted the bookings before and after. Both times: 13 cancelled (136,240.00 BDT) and 2 confirmed
(16,640.00 BDT). The smoke test then made a new booking, paid for it and cancelled it on the new server.

## 7. What we changed because of the tests

| Found | Changed |
| --- | --- |
| Nobody was told that Redis was down, and the login limit was off | New alert `RedisDown`, tested again on 22 Dec |
| Restoring by hand took many commands | `restore-all.sh`: all five databases in 48 seconds |
| A restored database could be opened by the other services' users | The restore steps take that right away again |
| Most time was lost between the steps, not in them | The Runbook says what to check every minute |

## 8. Limits we know

- **Up to about 4 hours of changes can be lost**, because copies are made every 4 hours.
- **One server.** While it is being rebuilt, there is no website.
- **All copies are in one AWS region**, in one account.
- **A person must start the recovery.** Outside 08:00 to 17:00 nobody watches, and PROD is stopped.
- **Booking depends on RabbitMQ** (Bug #664033).

The [Production Hardening Roadmap](reports/production-hardening-roadmap.md) shows how to remove these limits, and what it costs.
