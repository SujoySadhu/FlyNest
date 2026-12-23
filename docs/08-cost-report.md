# FlyNest Cost Report

| Field | Value |
| --- | --- |
| Version | 1.1 |
| Date | 23 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Source | AWS Cost Explorer, tag `Owner = trainee-30259` |
| Currency | US dollars |
| Ticket | [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065) |

This document reports the actual cost of the platform, the expected cost of a normal month and the measures that reduce it.

**Summary**

| Cost | Target | Result |
| --- | --- | --- |
| Normal month | 15 or less ([BRD](01-brd.md)) | **About 12** |
| Whole project, until the removal on 29 Dec | 9, at most 12 ([Project Plan](03-project-plan.md)) | **5.16 so far, about 8 expected** |

Without the daily stop of the server, a month would cost about USD 35.

## 1. Actual cost, 1 to 23 December

| Item | Usage | USD |
| --- | --- | --- |
| Server, `t3a.medium` | 100.6 hours | 3.78 |
| Disk, 30 GB | 13.8 GB-months | 1.10 |
| Additional CPU capacity, since 17 Dec | 5.2 vCPU-hours | 0.26 |
| Container images (ECR) | 0.19 GB-months | 0.02 |
| File storage (S3), CloudWatch, data transfer | | Less than 0.01 |
| Alerts (SNS), heartbeat (Lambda) | 44 emails, 818 calls | 0.00 (free tier) |
| **Total** | | **5.16** |

**Accuracy:** AWS marks the figures of the current month as estimates. The last hours of 23 December can be missing.

**Public address:** this cost is not included in the table, because it does not appear under the tag `Owner`. AWS charges USD 0.005 for
each hour in which the server runs, about USD 0.50 for 100.6 hours. The forecasts below include it.

**Components without cost:** Databricks (Free Edition), and Jenkins, Grafana and DEV, which run on the laptop.

## 2. Expected cost of a normal month

**Basis:** 22 working days with 9 hours each (08:00 to 17:00).

| Item | Calculation | USD per month |
| --- | --- | --- |
| Server | 198 hours × 0.0376 | 7.44 |
| Disk | 30 GB × 0.08 | 2.40 |
| Additional CPU capacity | As on the last five working days | 1.14 |
| Public address | 198 hours × 0.005 | 0.99 |
| Images, files, logs, alerts | | About 0.05 |
| **Total** | | **About 12** |

**Comparison of operating hours**

| Operation of the server | USD per month |
| --- | --- |
| Working days, 08:00 to 17:00 (current setting) | **About 12** |
| Continuous | About 35 |
| Stopped for the whole month (disk and storage only) | About 2.50 |

The daily stop saves about USD 23 a month, or 65%. There is no cost for disk snapshots, because trainees cannot create them.

## 3. Forecast until the end of the project

| Item | USD |
| --- | --- |
| Cost until 23 Dec, including the public address | 5.67 |
| Server, address and additional CPU capacity on 23 Dec (evening), 24, 28 and 29 Dec, at most 43 hours | About 2.05 |
| Disk until 29 Dec | About 0.50 |
| **Expected total** | **About 8** |

All resources are removed on 29 December. No cost arises after the removal.

## 4. Cost reduction measures

| Measure | Effect |
| --- | --- |
| The server stops automatically at 17:00, with safety stops at 20:00, 22:00 and 00:00. It remains stopped at weekends and on holidays | Saves about USD 23 a month |
| One small server with k3s instead of Amazon EKS ([ADR-0002](adr/0002-k3s.md)) | Avoids USD 73 a month for EKS alone |
| No NAT gateway and no load balancer ([ADR-0004](adr/0004-network-without-nat.md)) | Avoids about USD 33 and USD 16 a month, before traffic |
| Jenkins, Grafana and DEV on the laptop ([ADR-0019](adr/0019-jenkins-ops-vm.md)) | Avoids a second server |
| Secrets in Parameter Store ([ADR-0008](adr/0008-secrets-and-teardown.md)) | No cost |
| Automatic deletion: backups and logs after 7 days, all but the newest 10 images of each service | Limits storage to a few cents |
| Gateway endpoint between the server and S3 | No data transfer cost for backups and images |

**Accepted additional cost:** since 17 December, the server can use additional CPU capacity. Previously, health checks failed when the CPU
credits were used up. The additional cost is about 5 cents on a working day. An alarm reports a high consumption.

## 5. Cost monitoring

The cost is read from Cost Explorer and entered in the [cost record](cost-record.md), which also contains the command. The planned
frequency is twice a week. Two checks were missed (8 and 15 December). All later figures were within the plan.

**Related document:** the [Production Hardening Roadmap](reports/production-hardening-roadmap.md) contains the cost of a platform without
single points of failure.

## Revision history

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 23 Dec 2026 | Sujoy (trainee 30259) | First version |
| 1.1 | 23 Dec 2026 | Sujoy (trainee 30259) | Formal language and uniform structure. The figures are unchanged |
