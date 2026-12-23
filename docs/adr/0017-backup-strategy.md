# ADR-0017: Database backups with pg_dump to S3; no disk snapshots

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-21 | [T4.1.1 #660054](https://redmine.bjitgroup.com/issues/660054) |

## Context
- The client needs the data to survive a failure, and the system to be rebuilt from scratch (*Project Handbook, §4 "Client Must-haves"*); Week 4 asks for backups and a timed restore before any full rebuild.
- All five databases (`auth`, `flights`, `bookings`, `payments`, `notifications`) run in one PostgreSQL 16 pod on the PROD server ([ADR-0010](0010-one-postgresql.md)). Its disk is the server's EBS volume.
- PROD runs only from 08:00 to 17:00 on working days ([ADR-0008](0008-secrets-and-teardown.md), `schedule.tf`), so data changes only in those hours.
- The backup bucket `trainee-30259-flynest-s3-backup` already exists: versioned, encrypted, private, and dumps expire after 7 days (`storage.tf`).
- **Trainees cannot create disk snapshots.** Data Lifecycle Manager (`dlm:*`) is not allowed, the trainee permissions boundary gives no role `ec2:CreateSnapshot`, and a snapshot by hand is refused too: on 21 Dec, `aws ec2 create-snapshot` of the project's volume with the correct Owner tag failed with an explicit deny in the academy's group policy `BJIT-ACADEMY-YSD6-DEVOPS-CLOUD-TRAINEES-ISOLATION`.
- The server itself is rebuilt from code: Terraform and `scripts/bootstrap.sh` create it, and Argo CD deploys the application ([ADR-0006](0006-gitops-argocd.md)).
- k3s has no per-pod AWS identity; the project's roles may switch only into roles of the same trainee (`trainee-30259-*`), as for the daily export ([ADR-0016](0016-daily-export.md)).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** A CronJob in PROD: `pg_dump` of each database to S3, three times a day, with its own role that may only add dumps; a lost disk is covered by rebuilding the server from code and restoring the dumps | Restores one database or one table; small files; same pattern as the daily export; RPO about 4 h within working hours | Needs PROD to be running; a dump is a copy at one moment, not continuous |
| **B.** EBS snapshots, automatic (Data Lifecycle Manager) or by hand | Whole disk, no database work | Not allowed for trainees: no `dlm:*`, no `ec2:CreateSnapshot` for roles, and an explicit deny for the trainee's user (tested 21 Dec); restores the whole disk only |
| **C.** Continuous archiving (WAL shipping, point-in-time recovery) | Almost no data lost | Much more to run and explain; more memory on a server at about 75% |
| **D.** The same CronJob with the server's own role | Simplest | The server role could then overwrite or read every dump; against least privilege (need 7) |

## Decision
**Option A is selected: a CronJob `db-backup` at 08:40, 12:40 and 16:40 Dhaka time, with its own role `trainee-30259-flynest-role-backup`. If the disk is lost, the server is rebuilt from code and the databases are restored from the newest dumps.**

How it works ([deploy/overlays/prod/db-backup.yaml](../../deploy/overlays/prod/db-backup.yaml)):
- **Step 1, dump** (`postgres:16-alpine`): `pg_dump --format=custom` of each database by its own database user, which owns it, so no admin password is used ([db-backup/backup-db.sh](../../deploy/overlays/prod/db-backup/backup-db.sh)). Any failure stops the run.
- **Step 2, upload** (`amazon/aws-cli`): switches into the backup role and copies the dumps to `s3://trainee-30259-flynest-s3-backup/pg/<database>/<UTC time>.dump` ([db-backup/upload.sh](../../deploy/overlays/prod/db-backup/upload.sh)).
- **The backup role may only add dumps** under `pg/` (`s3:PutObject`). The server's role loses its write access to the bucket and keeps only read access to `pg/`, so a person can restore from the PROD shell (Runbook 10).
- **RPO about 4 hours:** no data changes between the 16:40 and the next 08:40 run (PROD is stopped), and the runs are 4 hours apart during the day.
- **Retention 7 days** (bucket lifecycle); versioning keeps a replaced file for one more day.
- **No disk snapshots** (not allowed, see Context). A lost disk means: rebuild the server with Terraform and `bootstrap.sh`, let Argo CD deploy the application, then restore each database from its newest dump (Runbook 10). T4.1.2 timed the restore of one database: 9 minutes 17 seconds.
- An alert `DbBackupFailed` sends an email when a run fails.

## Consequences
**Benefits**
- One database, or one table, can be restored with `pg_restore`, without touching the others.
- Nothing in the backup path can read or delete earlier dumps.
- It runs in Git and through Argo CD like everything else, and its failures reach email.

**Accepted risks**
- Up to about 4 hours of changes can be lost.
- k3s has no per-pod identity. Since 22 Dec network policies let only the backup and the export reach the metadata address that the switch needs (T4.2.1); pods outside the `flynest` namespace are not covered. The role can only add files.
- There is no copy of the whole disk; anything on it that is not in Git or in a dump (for example the server's own logs) is lost with it. CloudWatch keeps the service logs for 7 days.

**Revisit if**
- Losing 4 hours of data becomes unacceptable (then option C).
- Trainees are allowed snapshots (then add option B before rebuilds and risky tests).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Local test on PostgreSQL 16, 20 Dec: five dumps made; `bookings` dropped and restored with the same rows; a wrong password stops the run | The scripts dump and restore correctly and fail loudly | Done |
| `kustomize build` of the PROD overlay: only the CronJob and its ConfigMap added | The change touches nothing else in PROD | Done |
| `backup-manual-1` in PROD, 21 Dec 11:05: five dumps in S3; the upload log shows `assumed-role/trainee-30259-flynest-role-backup` | The backup works end to end with its own role | Done ([T4.1.1 #660054](https://redmine.bjitgroup.com/issues/660054)) |
| Scheduled run `db-backup-29963920`, 21 Dec 12:40, finished in 18 s | The schedule runs by itself | Done |
| Timed restore of `bookings` from the 12:40 dump after dropping the database, 21 Dec: RTO 9 min 17 s, RPO 13 min (design limit about 4 h); booking FNHHKD back; `HighErrorRate` alert fired after 7 min | RTO under 30 minutes, RPO 4 hours or less ([report](../reports/restore-test.md)) | Done ([T4.1.2 #660055](https://redmine.bjitgroup.com/issues/660055)) |
| The whole PROD server replaced on 23 Dec and all five databases restored: 26 minutes to a passed smoke test, every booking back ([report](../reports/recovery-drill.md)) | A lost disk can be recovered in under 30 minutes | Done |
| `aws ec2 create-snapshot` of the project's volume refused with an explicit deny | Disk snapshots are not possible for trainees | Done (21 Dec) |
