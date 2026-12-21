# Restore test: the bookings database from S3 (T4.1.2)

> Version 1.0, 21 Dec 2026. Ticket [T4.1.2 #660055](https://redmine.bjitgroup.com/issues/660055). Backup design:
> [ADR-0017](../adr/0017-backup-strategy.md). Steps: [Runbook 13](../06-runbook.md).

**Result in short.** We deleted the `bookings` database in PROD and brought it back from the 12:40 scheduled dump in
**9 minutes 17 seconds** (target: under 30 minutes). No data was lost: every booking came back, including the test
booking FNHHKD made before the backup. The `HighErrorRate` alert emailed after 7 minutes. A disk snapshot could not
be tested, because trainees are not allowed to create snapshots.

## Acceptance

| Check | Target | Result |
| --- | --- | --- |
| Time from loss to data back (RTO) | Under 30 minutes | **9 min 17 s** (12:52:58 to 13:02:15); the restore steps alone took about 3 minutes |
| Data that could be lost (RPO) | 4 hours or less | **13 minutes** in this test (newest dump 12:40:01, loss 12:52:58); design limit about 4 hours; nothing was actually lost |
| Rows before and after | The same | bookings 6 → 6, passengers 9 → 9 |
| The known booking | Back and correct | FNHHKD, CONFIRMED, 11,440.00 BDT, seat 3C, payment PAY-9E9MR22J66, shown by the website at 13:03 |
| The app works | Booking pages answer | booking-service and hold-expiry `1/1 Running` after the restart; the booking page loaded at 13:03 |
| Alert | The loss is noticed | `HighErrorRate` (critical) for booking-service by email at 13:00 |
| Disk snapshot restore | A snapshot restored to a new volume | **Not possible**: `ec2:CreateSnapshot` refused with an explicit deny in the academy's isolation policy |

## What we did (Dhaka time)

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

## What we learned

1. **The restore itself is fast; the person is the slow part.** About 5 of the 9 minutes were lost to running
   commands in the laptop terminal instead of the server's. Runbook 13 now says which prompt is which, and that the
   server session closes after 20 minutes without typing.
2. **The server's read-only access is enough to restore.** Downloading the dump on the server needed no new
   permission and no credentials on the laptop; only the backup job can write dumps.
3. **The alert depends on traffic.** `HighErrorRate` fired because requests failed. A database lost at night,
   with no users, would be noticed only when traffic comes back. A database-level alert (a FlyNest database is
   missing) would close that gap; it is considered in the monitoring work of T4.2.1.
4. **No snapshots for trainees.** A lost disk is covered by rebuilding the server from code and restoring the dumps
   (ADR-0017). The full rebuild is proved later in Week 4.
