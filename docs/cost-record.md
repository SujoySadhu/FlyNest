# FlyNest Cost Record

> Last updated: 23 December 2026.

The cost of the resources with the tag `Owner = trainee-30259` is read from Cost Explorer and recorded in this document twice a week
(Tuesday and Friday), and before every weekend and holiday. Trainees cannot use the tag filter of the console (`ce:GetTags`). Therefore,
the command line is used (USD 0.01 per call):

```bash
aws ce get-cost-and-usage --time-period Start=2026-12-01,End=<tomorrow> --granularity MONTHLY --metrics UnblendedCost --filter '{"Tags":{"Key":"Owner","Values":["trainee-30259"]}}' --group-by Type=DIMENSION,Key=SERVICE --profile flynest --region us-east-1
```

This record is the source of the [Cost Report](08-cost-report.md).

| Date | Cost so far in December (USD) | Server at end of day | Notes |
| --- | --- | --- | --- |
| Wed 9 Dec 2026 | 0.05 (estimated) | stopped | First record (the Tuesday check was missed). Daily start and stop automated (T2.1.4). |
| Fri 11 Dec 2026 (checked Sun 13 Dec) | 1.57 (AWS estimate for 1–13 Dec): EC2 compute 1.25, EC2 other (disk, public IP) 0.32, ECR 0.002, S3 0.002 | stopped | Weekend shutdown: off Sat 12 and Sun 13 Dec, starts by itself Mon 14 Dec 07:45. Full destroy and rebuild today (#662147): the server and ECR images were recreated. |
| Fri 18 Dec 2026 | 3.54 (AWS estimate for 1–18 Dec): EC2 compute 2.77, EC2 other (disk, public IP) 0.76, ECR 0.01, S3 0.002; Lambda, SNS and CloudWatch about 0 (free tier) | stopped (17:00 schedule; started by hand after 17:00 for the Checkpoint 3 presentation, safety-net stop at 20:00) | The Tuesday 15 Dec check was missed. Since 17 Dec PROD uses unlimited CPU credits (Terraform, after the credits ran out and probes timed out): CPU above the 20% baseline costs USD 0.05 per vCPU-hour, worst case about USD 0.72 a day (both vCPUs at 100% for the 9-hour day). The CPU credit alarm (T3.2.3) warns before that happens. |
| Wed 23 Dec 2026 | 5.16 (AWS estimate for 1–23 Dec): EC2 compute 3.78, EC2 other 1.36 (disk 1.10, extra CPU 0.26), ECR 0.02, S3 0.003 | stopped (17:00 schedule) | Details and forecast: [Cost Report](08-cost-report.md). |

**Correction (23 Dec 2026):** the rows above say that "EC2 other" contains the public address. The detailed figures show that
it does not: it is the disk and the extra CPU power. The address costs USD 0.005 per running hour, and is not visible under
the tag `Owner`.

**Note (13 Dec 2026):** the 9 Dec figure was an estimate made before Cost Explorer could be read; the 13 Dec check is
AWS's own figure. Cost Explorer marks the current month as an estimate until the bill is final.
