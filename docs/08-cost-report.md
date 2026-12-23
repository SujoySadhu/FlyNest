# FlyNest: Cost Report

> Version 1.0, 23 Dec 2026, Sujoy (trainee 30259). Ticket [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065).
> Source: AWS Cost Explorer, filtered by our tag `Owner = trainee-30259`. All amounts are in US dollars.

**In short.** The whole platform cost **USD 5.16 from 1 to 23 December**. A normal month costs about **USD 12**, below the
client's limit of USD 15 ([BRD](01-brd.md)). Without the daily stop it would cost about USD 35.

| | Target | Result |
| --- | --- | --- |
| Monthly cost | USD 15 or less | **about USD 12** |
| Whole project, until everything is destroyed on 29 Dec | USD 9, at most 12 ([Project Plan](03-project-plan.md)) | **USD 5.16 so far, about USD 8 expected** |

## 1. Actual cost, 1 to 23 December

| What | Used | USD |
| --- | --- | --- |
| Server, `t3a.medium` | 100.6 hours | 3.78 |
| Disk, 30 GB | 13.8 GB-months | 1.10 |
| Extra CPU power, since 17 Dec | 5.2 vCPU-hours | 0.26 |
| Container images (ECR) | 0.19 GB-months | 0.02 |
| File storage (S3), CloudWatch, data transfer | | less than 0.01 |
| Alerts (SNS), heartbeat (Lambda) | 44 emails, 818 calls | 0.00 (free tier) |
| **Total** | | **5.16** |

AWS marks the figures of the current month as estimates, and the last hours of today can still be missing.

**The public address is not in this list.** AWS charges USD 0.005 for each hour that the server runs, but this cost does not
appear under our Owner tag. For 100.6 hours it is about USD 0.50. The forecasts below include it.

**Databricks, Jenkins, Grafana and DEV cost nothing:** Databricks is the Free Edition, and the others run on the laptop.

## 2. Expected cost of a normal month

22 working days, 9 hours a day (08:00 to 17:00):

| What | Calculation | USD per month |
| --- | --- | --- |
| Server | 198 hours × 0.0376 | 7.44 |
| Disk | 30 GB × 0.08 | 2.40 |
| Extra CPU power | as on the last five working days | 1.14 |
| Public address | 198 hours × 0.005 | 0.99 |
| Images, files, logs, alerts | | about 0.05 |
| **Total** | | **about 12** |

| If the server | USD per month |
| --- | --- |
| Runs on working days only, as today | **about 12** |
| Runs all day, every day | about 35 |
| Is stopped all month (only disk and storage) | about 2.50 |

**The daily stop saves about USD 23 a month, or 65%.** There are no disk snapshots to pay for, because trainees may not create
them.

## 3. Forecast until the end of the project

| | USD |
| --- | --- |
| Cost until 23 Dec, with the public address | 5.67 |
| Server, address and extra CPU: tonight, and 24, 28 and 29 Dec (at most 43 hours) | about 2.05 |
| Disk until 29 Dec | about 0.50 |
| **Expected total** | **about 8** |

On 29 December everything is destroyed. After that, nothing costs money.

## 4. What we did to keep it low

| Decision | Effect |
| --- | --- |
| The server stops by itself at 17:00, with safety stops at 20:00, 22:00 and 00:00. It stays off at weekends and on holidays | Saves about USD 23 a month |
| One small server with k3s instead of Amazon EKS ([ADR-0002](adr/0002-k3s.md)) | EKS alone would cost USD 73 a month |
| No NAT gateway and no load balancer ([ADR-0004](adr/0004-network-without-nat.md)) | About USD 33 and USD 16 a month, before traffic |
| Jenkins, Grafana and DEV on the laptop ([ADR-0019](adr/0019-jenkins-ops-vm.md)) | No second server |
| Secrets in Parameter Store ([ADR-0008](adr/0008-secrets-and-teardown.md)) | Free |
| Old data goes away: backups and logs after 7 days, the newest 10 images per service | Storage stays at a few cents |
| Free connection from the server to S3 | Backups and images cost no data transfer |

**One decision made it a little more expensive, on purpose.** Since 17 December the server may buy extra CPU power. Before
that, it became very slow when its CPU reserve was used up, and health checks failed. This costs about 5 cents on a working
day, and an alarm warns when the reserve runs low.

## 5. How we watch the cost

We ask Cost Explorer with the command in the [cost record](cost-record.md) and write the result there. The plan was twice a
week. Two checks were missed (8 and 15 December); every later figure stayed inside the plan.

What a setup without a single point of failure would cost: [Production Hardening Roadmap](reports/production-hardening-roadmap.md).
