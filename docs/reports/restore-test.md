# Restore test: the bookings database from S3 (T4.1.2)

> Version 1.1, 22 Dec 2026 (1.0: 21 Dec; 1.1: a missing step found, and lesson 3 corrected). Ticket [T4.1.2 #660055](https://redmine.bjitgroup.com/issues/660055). Backup design:
> [ADR-0017](../adr/0017-backup-strategy.md). Steps: [Runbook 10.4](../06-runbook.md).

**Summary:** The `bookings` database in PROD was deleted and restored from the scheduled dump of 12:40 in
**9 minutes 17 seconds** (target: under 30 minutes). No data was lost: every booking was restored, including the test
booking FNHHKD made before the backup. The email of the alert `HighErrorRate` arrived after 7 minutes. A disk snapshot could not
be tested, because trainees are not allowed to create snapshots.

## Acceptance

| Check | Target | Result |
| --- | --- | --- |
| Time from the loss to the restored data (RTO) | Under 30 minutes | **9 min 17 s** (12:52:58 to 13:02:15); the restore steps alone took about 3 minutes |
| Possible data loss (RPO) | 4 hours or less | **13 minutes** in this test (newest dump 12:40:01, loss 12:52:58); design limit about 4 hours; nothing was actually lost |
| Rows before and after | The same | bookings 6 → 6, passengers 9 → 9 |
| The known booking | Back and correct | FNHHKD, CONFIRMED, 11,440.00 BDT, seat 3C, payment PAY-9E9MR22J66, shown by the website at 13:03 |
| The app works | Booking pages answer | booking-service and hold-expiry `1/1 Running` after the restart; the booking page loaded at 13:03 |
| Alert | The loss is noticed | `HighErrorRate` (critical) for booking-service by email at 13:00 |
| Disk snapshot restore | A snapshot restored to a new volume | **Not possible**: `ec2:CreateSnapshot` refused with an explicit deny in the academy's isolation policy |

## Timeline (Dhaka time)

| Time | Step | Evidence |
| --- | --- | --- |
| 11:05 | First backup `backup-manual-1`: five dumps in S3 with the backup role | job log, `aws s3 ls` |
| about 11:33 | `aws ec2 create-snapshot` of the server's volume: refused (`UnauthorizedOperation`, explicit deny) | command output |
| 11:56 | Test booking FNHHKD made on the website | screenshot |
| 12:00:44 | `backup-manual-2`: the bookings dump grows from 11,944 to 12,211 bytes (FNHHKD and its passenger) | `aws s3 ls` |
| 12:40:01 | Scheduled backup `db-backup-29963920`, 18 seconds | `kubectl get jobs` |
| about 12:50 | Before: 6 bookings, 9 passengers; FNHHKD CONFIRMED | `psql` |
| 12:52:58 | **Loss:** `DROP DATABASE bookings WITH (FORCE)` | `date`, `psql` |
| 13:00 | `HighErrorRate` email: booking-service fails more than 5% of requests | email |
| 12:59 to 13:02 | Restore: download the 12:40 dump on the server, copy it into `postgres-0`, `CREATE DATABASE bookings OWNER booking_user`, `pg_restore`, restart booking-service and hold-expiry | command output |
| 13:02:15 | **Back:** FNHHKD found, both pods running | `psql`, `kubectl get pods` |
| 13:03 | The website shows FNHHKD from the restored database | screenshot |

## Correction, 22 Dec: the restore left the new database open to other users

`db/init/01-create-databases.sh` removes the right to connect from all users (`REVOKE ALL ... FROM PUBLIC`) when it creates a
database. The restore steps used only `CREATE DATABASE`, so after the test the other services' database users could
**connect** to `bookings`. They could not read or change its tables. Found on 22 Dec while preparing the access review,
and closed the same morning with `REVOKE`; the check shows only `booking_user` can connect. Runbook 10.4 now has the step.

## Lessons learned

1. **The restore is fast; the manual work takes most of the time.** About 5 of the 9 minutes were lost, because
   commands were run in the laptop terminal instead of the server's. The Runbook now states where each command runs, and that
   the server session closes after 20 minutes without input.
2. **The server's read-only access is enough to restore.** Downloading the dump on the server needed no new
   permission and no credentials on the laptop; only the backup job can write dumps.
3. **The alert does not need customers** (corrected on 22 Dec; version 1.0 said it did). Kubernetes asks booking-service
   every 5 seconds if it is ready. Without its database the answer is an error (503), and `HighErrorRate` counts it. Therefore, a
   lost database is detected while PROD runs, even without visitors.
4. **Trainees cannot create snapshots.** The loss of a disk is covered by rebuilding the server from code and restoring the dumps
   (ADR-0017). Verified on 23 Dec: [recovery drill](recovery-drill.md).
