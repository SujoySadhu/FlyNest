# FlyNest Release Declaration v1.0.0

| Field | Value |
| --- | --- |
| Version | 1.0 |
| Date | 24 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Release | `v1.0.0`, final freeze |
| Ticket | [T4.4.7 #660072](https://redmine.bjitgroup.com/issues/660072) |

This document declares what runs in PROD at the final freeze, with its measured results, cost and known issues.

**Summary**

| Subject | Target | Result |
| --- | --- | --- |
| Booking requests without a server error (SLO 1) | 99.5% | **100%** in PROD, 24 hours until 18 December, 11:23 |
| Flight searches within 0.25 seconds (SLO 2) | 95% | **100%** in the same period |
| Recovery time (RTO), lost server with its data | Under 30 minutes | **26 min 27 s** |
| Possible data loss (RPO) | 4 hours or less | Up to about 4 hours. No booking was lost in the tests |
| Cost of a normal month | USD 15 or less | **About USD 12** |
| Acceptance criteria of the BRD | 10 | 8 met, 2 partly met (section 5) |

## 1. Contents of PROD

| Item | Value |
| --- | --- |
| Git tag | [`v1.0.0`](https://github.com/SujoySadhu/FlyNest/releases/tag/v1.0.0), on the newest commit of the branch `release/prod` |
| Server | `i-075355afef5bbe600`, `t3a.medium`, region `us-east-1`, built on 24 December |
| Address | `https://<address>`. It changes at every start; `./scripts/server.sh status` displays it. Access from the office network only |
| Operating hours | 08:00 to 17:00 on working days |
| Build of `booking-service` | Commit [`cc9f549`](https://github.com/SujoySadhu/FlyNest/commit/cc9f549), promoted to PROD on 24 December at 09:55 with [`0ad2e46`](https://github.com/SujoySadhu/FlyNest/commit/0ad2e46), and again with the final release after a rollback test |
| Build of the other services | Commit [`b0fdb26`](https://github.com/SujoySadhu/FlyNest/commit/b0fdb26), promoted to PROD on 24 December at 07:30 with [`7a1126b`](https://github.com/SujoySadhu/FlyNest/commit/7a1126b) |

**Images.** DEV and PROD run the same images. They are signed and identified by digest. The repository names begin with
`trainee-30259-flynest-ecr-`.

| Service | Digest |
| --- | --- |
| `auth-service` | `sha256:73202beefcf9f9859ba68d67d0cd891659d4e9b1edf396653c26d1595ccc71ad` |
| `booking-service` | `sha256:4349b8112b9def4b04d5877880eae60fb663bb4c331217430666b994846e5cc1` |
| `flight-service` | `sha256:5dc81b5bb9d0f2a721c14a360b8d511a2db6e8df9518998bfba66bba29de3df4` |
| `notification-service` | `sha256:9d74a0113a8ca540d1c7fe689fa940ce2d8f1827396bf5795e990b0cfd012697` |
| `payment-service` | `sha256:653f6d24df9d0ef0c1b6279fcf7fcdc4ce4fbf6423e9dbb500aa73fe05a9e081` |
| `web` | `sha256:b1a7f3c67ecf1568de7c27c2d92561ead21f9b535dcf67347d3ec3038a3747e3` |

`hold-expiry` uses the image of `booking-service`.

**Platform versions:** k3s v1.34.13+k3s1, Argo CD v3.4.16, PostgreSQL 16, Redis 7, RabbitMQ 3.13. The complete list is in the
[Technical Specification](04-technical-specification.md#2-environments).

**Verification** (PROD server). The output shows the digests of the table:

```bash
sudo kubectl -n flynest get pods -o custom-columns=POD:.metadata.name,IMAGE:.status.containerStatuses[0].imageID
```

## 2. Measured results

| Measurement | Result | Source |
| --- | --- | --- |
| Service levels in PROD, 24 hours until 18 December, 11:23 | 100% and 100% | [Redmine #660049](https://redmine.bjitgroup.com/issues/660049) |
| Lowest availability during the test of a faulty release, 18 December | About 91% in one 5-minute window | [Rollback rehearsal](reports/rollback-rehearsal.md) |
| Release of one service to PROD, from the approval to the completed canary, 24 December | About 5 min 30 s | [`0ad2e46`](https://github.com/SujoySadhu/FlyNest/commit/0ad2e46), canary check |
| Rollback of one service with the Jenkins job, 24 December | 4 min 55 s | [Rollback rehearsal](reports/rollback-rehearsal.md#rollback-with-the-jenkins-job-24-dec-2026) |
| Automatic removal of a faulty release | 60 seconds. About 15% of the requests failed in this time | [Rollback rehearsal](reports/rollback-rehearsal.md) |
| 50 simultaneous customers in DEV | No failed booking request. 95% of the searches within 89 ms | [Load test](reports/load-test.md) |
| Recovery of a lost pod | 12 seconds, no failed request | [Failure tests](reports/failure-tests.md) |
| Recovery after a server restart | About 2.5 minutes | [Failure tests](reports/failure-tests.md) |
| Recovery time (RTO), one deleted database | 9 min 17 s | [Restore test](reports/restore-test.md) |
| Recovery time (RTO), lost server with its data | 26 min 27 s | [Recovery drill](reports/recovery-drill.md) |
| Complete destruction and rebuild of AWS, DEV and ops, with all data | 2 h 20 min, including a network interruption | [Rebuild log](reports/rebuild-log.md) |

**Limitation of the service-level result:** PROD has little traffic, mostly from tests. The metrics history was deleted with the
servers on 23 and 24 December, so no value for the whole project period exists.

## 3. Cost

| Item | USD |
| --- | --- |
| Actual cost, 1 to 23 December | 5.16 |
| Expected total until the removal on 29 December | About 8 |
| Normal month | About 12 |

Details: [Cost Report](08-cost-report.md).

## 4. Known issues

| # | Issue | Effect | Plan |
| --- | --- | --- | --- |
| 1 | `booking-service` depends on RabbitMQ (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)) | Booking is unavailable for about 30 seconds when RabbitMQ restarts. An event sent in this time can be lost, and with it the e-ticket email | First step of the [roadmap](reports/production-hardening-roadmap.md) |
| 2 | PROD runs on one server | A failure interrupts the service until the recovery | [Roadmap](reports/production-hardening-roadmap.md) |
| 3 | A canary limits a faulty release, but does not prevent errors | Some requests fail until the automatic removal | Smaller first step of the canary |
| 4 | Self-signed certificate, and a new address at every start | Browsers display a warning | Domain name and load balancer before real customers |
| 5 | High vulnerabilities without a completed update: `react-router`, `starlette`, Debian packages of the Python images | Assessed in the [triage](reports/trivy-triage.md) and the [security review](reports/security-review.md). No critical vulnerability exists | Update after the freeze |
| 6 | Emails of PROD contain links to `http://localhost:8080` | The links do not open the PROD website | Set `SUPPORT_URL` to a fixed address when a domain name exists |
| 7 | The Runbook was not tested by another person | Unclear steps can remain | Test by a second engineer |
| 8 | The automatic restart of the Grafana download during a rebuild was tested only with a simulation | A dead connection could still require a manual restart of the script | Confirm in a real rebuild |

## 5. Acceptance criteria

The criteria are defined in the [BRD, section 5](01-brd.md#5-acceptance-criteria).

| # | Need | Result | Evidence |
| --- | --- | --- | --- |
| 1 | A live system and a test copy | Met | Same digests in DEV and PROD (section 1) |
| 2 | Nothing built by hand | Met | PROD server rebuilt with its data in 26 min 27 s; everything rebuilt from code on 24 December |
| 3 | Containers on Kubernetes | Met | All applications healthy in both clusters on 24 December |
| 4 | Safe, automatic releases | **Partly met** | One approval, tests, scan and signature are in place, and a faulty release was removed automatically. However, some requests failed (known issue 3) |
| 5 | Problems found before customers notice | Met | An email alert about 4 minutes after a deliberate failure; dashboards; service levels measured |
| 6 | Data is safe | Met | Backups every 4 hours while PROD runs; restore and five failure tests passed |
| 7 | Security | Met | [Security review](reports/security-review.md), with seven accepted risks |
| 8 | Business data works for the business | Met | Daily run at 16:30; failure alert, repeated run and backfill tested ([Redmine #660063](https://redmine.bjitgroup.com/issues/660063)) |
| 9 | Controlled cost | Met | [Cost Report](08-cost-report.md) |
| 10 | The system can be run by others | **Partly met** | Every alert has a Runbook step. The rebuild was performed with the Runbook, but not by another engineer (known issue 7) |

## 6. Documents

| Document | Location |
| --- | --- |
| Business Requirements, Work Breakdown Structure, Project Plan | [01-brd.md](01-brd.md), [02-wbs.md](02-wbs.md), [03-project-plan.md](03-project-plan.md) |
| Technical Specification, decision records | [04-technical-specification.md](04-technical-specification.md), [adr/](adr/README.md) |
| Operations Runbook | [06-runbook.md](06-runbook.md) |
| Recovery Plan and Test Report | [07-recovery.md](07-recovery.md) |
| Cost Report | [08-cost-report.md](08-cost-report.md) |
| Sources and third-party components | [sources.md](sources.md) |
| Releases | [Redmine wiki](https://redmine.bjitgroup.com/projects/1853/wiki/Releases) |
