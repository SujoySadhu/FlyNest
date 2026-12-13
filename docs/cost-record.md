# Cost Record

Twice a week (Tuesday and Friday), and before every weekend and holiday:
check Cost Explorer filtered by Owner = trainee-30259, and record it here.
The console's Tag filter is not allowed for trainees (`ce:GetTags`), so use the command line (USD 0.01 per call):

```bash
aws ce get-cost-and-usage --time-period Start=2026-12-01,End=<tomorrow> --granularity MONTHLY --metrics UnblendedCost --filter '{"Tags":{"Key":"Owner","Values":["trainee-30259"]}}' --group-by Type=DIMENSION,Key=SERVICE --profile flynest --region us-east-1
```
This record feeds the Cost Report (docs/08-cost-report.md) at Checkpoint 4.

| Date | Cost so far in December (USD) | Server at end of day | Notes |
| --- | --- | --- | --- |
| Wed 9 Dec 2026 | 0.05 (estimated) | stopped | First record (the Tuesday check was missed). Daily start and stop automated (T2.1.4). |
| Fri 11 Dec 2026 (checked Sun 13 Dec) | 1.57 (AWS estimate for 1–13 Dec): EC2 compute 1.25, EC2 other (disk, public IP) 0.32, ECR 0.002, S3 0.002 | stopped | Weekend shutdown: off Sat 12 and Sun 13 Dec, starts by itself Mon 14 Dec 07:45. Full destroy and rebuild today (#662147): the server and ECR images were recreated. |

**Note (13 Dec 2026):** the 9 Dec figure was a guess made before Cost Explorer could be read; the 13 Dec check is
AWS's own figure. Cost Explorer marks the current month as an estimate until the bill is final.
