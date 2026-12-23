# Recovery drill: PROD server lost, rebuilt and restored

> Version 1.0, 23 Dec 2026. Runs the plan for the worst case in [ADR-0017](../adr/0017-backup-strategy.md): the server and its
> disk are gone. Steps: [Runbook 13](../06-runbook.md), "Bring back the whole server". Times are Dhaka time.

**Result in short.** We deleted the PROD server with its disk, built a new one from code and restored all five databases
from S3. **The new server started at 09:51, and the full booking journey passed on it at 10:17: 26 minutes.** About 17 of
those minutes were spent between the deployed app and the start of the restore, while a person checked and typed. The
machines needed about 7 minutes. No booking was lost.

| Check | Target | Result |
| --- | --- | --- |
| Time until customers can book again (RTO) | Under 30 minutes | **26 min 27 s**, from the start of the new server to the passed smoke test. Deleting the old server came about a minute earlier (53 s in the [11 Dec rebuild](rebuild-log.md)) |
| Data that could be lost (RPO) | 4 hours or less | **About 10 minutes** (backup 09:40:47, loss about 09:50). Nothing was lost, because nobody booked in between |
| Bookings before and after | The same | 13 cancelled (136,240.00 BDT) and 2 confirmed (16,640.00 BDT), before and after |
| The new server follows approved code only | `release/prod` | `release/prod` |
| By hand | Only the restore | One Terraform command, one restore command, and the checks |

## What happened

| Time | Step | How measured |
| --- | --- | --- |
| 09:40:47 | Last backup, `backup-manual-25`: five dumps in S3 | job log |
| about 09:50 | `terraform apply -replace=aws_instance.app`: 1 added, 10 changed, 1 destroyed. The ten are the alarms, schedules and the role that name the server | Terraform output |
| 09:51:07 | New server `i-08b80ebaa74accc53` starts | AWS launch time |
| 09:53:13 | `Cluster ready (prod)`: k3s, Argo CD, secrets and the CloudWatch agent, without a person | bootstrap log |
| 09:53:22 to 09:57:08 | Argo CD deploys FlyNest from `release/prod`, with empty databases | Argo CD |
| 10:14:26 | All six Argo CD apps seen Synced and Healthy | `date` |
| 10:15:09 to 10:15:57 | `restore-all.sh`: five databases back, services restarted | script output |
| 10:17:34 | `Booking journey passed` on the new address | `date` after the smoke test |

Restored rows: 17 users, 2,310 flights, 15 bookings, 27 payments.

## What we learned

1. **The machine part is fast; the waiting is the slow part.** The app was deployed at 09:57, but we looked again at
   10:14. Someone who checks every minute can finish in about 10 minutes.
2. **One script instead of more than 30 commands.** On 21 Dec one database took 9 minutes by hand. All five now take 48
   seconds, all from the same backup run, and each database is restored completely or not at all.
3. **The new server gets a new ID and a new address.** Alarms and schedules follow by themselves through Terraform. The
   person must use the new ID for Session Manager (`terraform output`).
4. **What does not come back:** Prometheus history, Mailpit's test emails, and messages that waited in RabbitMQ. The
   service logs stay in CloudWatch.
