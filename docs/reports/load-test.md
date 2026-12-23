# Load test: do the services grow and shrink by themselves? (T4.2.2)

> Version 1.1, 23 Dec 2026 (1.0: the tests in DEV; 1.1: the release to PROD). Ticket [T4.2.2 #660059](https://redmine.bjitgroup.com/issues/660059). Why we scale this way:
> [ADR-0022](../adr/0022-autoscaling.md). How to repeat it: [Runbook 12.9](../06-runbook.md).

**Result in short.** With 50 customers at the same time, flight-service grew from 1 to 3 pods and booking-service from 1
to 2, and both were back at 1 about 3 and a half minutes after the last customer left. No request failed, and both service
levels were held. With 8,000 waiting emails, notification-service grew from 1 to 3 pods and emptied the queue in about 75
seconds.

| Check | Target | Result |
| --- | --- | --- |
| Pods increase under load | More than 1 | flight-service 3, booking-service 2, notification-service 3 |
| Back to 1 pod | Within 10 minutes | 3 min 25 s (CPU), 2 min 45 s (queue) |
| Searches ([SLO 2](../slo.md)) | 95% under 250 ms | 95% under **89 ms** |
| Failed booking requests ([SLO 1](../slo.md)) | Under 0.5% | **0** of 3,736 |
| Node memory | Under 90% | Highest **83%** |

## Test 1: customers search and book

[search-and-book.js](../../tests/load/search-and-book.js) with k6 1.8.3 on the ops VM: 50 customers for 5 minutes. Everyone
searches and opens a seat map; one in three also books a seat and pays. In total 14,814 requests (49 per second) and
1,868 paid bookings.

| Time | flight-service | booking-service | Memory |
| --- | --- | --- | --- |
| 12:06:47, before | 6%, 1 pod | 18%, 1 pod | 75% |
| 12:07:34 | 204%, 1 pod | 64%, 1 pod | 80% |
| 12:07:49 | 396%, **3 pods** | 78%, 1 pod | 83% |
| 12:08:05 | 346%, 3 pods | 110%, **2 pods** | 77% |
| 12:09 to 12:11 | about 170%, 3 pods | about 60%, 2 pods | 78 to 81% |
| 12:11:52 | last customer leaves | | |
| 12:15:01 | 3 pods | **1 pod** | 78% |
| 12:15:17 | **1 pod** | 1 pod | 78% |

The percentage is CPU used, compared with the CPU a pod reserves (0.05 of a core); above 70% Kubernetes adds pods.
notification-service stayed at 1, because it sent the emails faster than they arrived.

## Test 2: many emails wait

[fill-email-queue.py](../../tests/load/fill-email-queue.py) puts 8,000 emails into RabbitMQ at once.

| Time | Waiting emails | notification-service |
| --- | --- | --- |
| 12:34:20 | 7,063 | 1 pod |
| 12:34:41 | 1,913 per pod | **3 pods** |
| 12:35:34 | 0 | 3 pods |
| 12:38:19 | 0 | **1 pod** |

## In PROD: the release filled the memory

The same settings reached PROD on 23 Dec at about 13:00. Scaling worked, but the server's memory did not stay where we expected.

| Time | What happened |
| --- | --- |
| 13:02 to 13:04 | The busy server answered health checks too late. Kubernetes restarted web three times, and booking, flight, payment and redis once each, although they were healthy (exit code 0) |
| 13:08 and 13:15 | Emails `PodCrashLooping` and `NodeMemoryHigh`. Grafana showed up to **93%** memory |
| about 13:45 | Cause found: `k3s-server` alone held 1,506 MB. After a restart it needed 980 MB, and available memory rose from 369 to 769 MB |
| about 15:45 | The fix was released: k3s has a soft memory limit of 1,000 MB, and health checks may take 5 seconds instead of 1 |
| 16:15 | **757 MB available (about 80% used), and no new restart** |

## What we learned

1. **The CPU limit is low on purpose, and reacts fast.** A pod reserves only 0.05 of a core, so a small rush is enough to
   add pods. That fits a small server: pods start before customers notice.
2. **flight-service would have liked more than 3 pods** (170% at 3 pods). Searches were still almost three times faster than
   the target, so 3 is enough for 50 customers.
3. **Growing takes 15 to 45 seconds.** One pod had to carry the very first rush. The slowest search took 1.6 seconds.
4. **The test ran in DEV,** on a laptop VM with 2 cores and 4 GB, the same size as PROD. PROD has the same settings, but was
   not loaded, because the test bookings would spoil the business report.
5. **`kubectl top` shows less than the truth.** It said 81% while Grafana said 88%. Plan memory with Grafana.
