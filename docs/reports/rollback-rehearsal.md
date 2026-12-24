# Rollback rehearsal: a bad release in PROD

> Version 1.2, 24 Dec 2026: rollback with the Jenkins job added. Version 1.1, 21 Dec 2026: the errors for users, the three timeouts
> and the probe's limit, after the Checkpoint 3 review.

> Ticket: [T3.1.5 #660044](https://redmine.bjitgroup.com/issues/660044). Pull requests: #57 (the bad release) and
> #58 (the manual rollback). Canary design: [ADR-0014](../adr/0014-canary-argo-rollouts.md) and
> [Runbook](../06-runbook.md) section 4.5.

## Summary

A deliberately broken booking-service release reached PROD on Fri 18 Dec 2026. The canary check found it and
**Argo Rollouts removed it automatically 60 seconds after it started**. The bad version never served more than about
half of the requests and never took over. The old version served without a break the whole time, but during those
60 seconds about 15% of the requests failed: a canary limits the damage of a bad release, it does not prevent it. Afterwards,
`git revert` of the release commit brought PROD back to the state in Git (the manual rollback).

| Acceptance (T3.1.5) | Result |
| --- | --- |
| The bad version never reaches 100% | Met: it stopped at the first step (about 50%) |
| Automatic rollback in under 5 minutes | Met: **60 seconds** from the new pod starting to its removal |
| No downtime: no failed connection, and the old pods served throughout | Met: no failed connection during either release; the old version always had 1 pod available |
| Errors for users (added after the review) | **5 of about 33 probe requests (about 15%) failed with 500** in the 60 seconds the bad pod served (11:49:14 to 11:50:10). Expected with a 50% canary: about half the requests reached the bad pod, and about 27% of those failed |

## What was released

booking-service has a fault switch, `FAULT_ERROR_RATE`. PR #57 set it to `0.3` in the PROD overlay only
(`deploy/overlays/prod/kustomization.yaml`). With it, about 30% of the service's `/api/...` answers fail with a
500 error, while its health pages stay fine. To Kubernetes, the broken version looks healthy; only its answers
show the problem. The canary check is designed for this type of faulty release.

The patch had a safety step: it stopped the build if the variable it changes was not `FAULT_ERROR_RATE`.
`kustomize build` of the PROD overlay before and after the change differed in exactly one line.

## Observation method

| Observation | Location | Purpose |
| --- | --- | --- |
| A probe: one request about every 1.8 seconds to `https://<PROD IP>/api/v1/bookings` (`scripts/probe.sh`) | ops VM, over the internet to PROD, the same path as a customer | A `401` answer means booking-service answered (not logged in); `500` means a failed answer; `000` means no answer within 2 seconds |
| `kubectl get rollout booking-service -w` | PROD shell (Session Manager) | Pods of the old and new version |
| The canary check (AnalysisRun) and the Rollout's events | PROD shell | Exact times and the measured values |
| Grafana, **FlyNest service levels**, PROD | ops VM, through the tunnel | Effect on customers |

The probe ran from 11:41:10 to 13:28:06 and sent 2,360 requests. The probe waits 1 second after each answer, and
an answer from PROD takes about 0.8 seconds, so it sent a request about every 1.8 seconds.

## Timeline (Dhaka time, 18 Dec 2026)

| Time | Event | Source |
| --- | --- | --- |
| 11:41:10 | Probe started; answers `401` (booking-service answers normally) | probe log |
| about 11:48 | PR #57 merged | GitHub |
| **11:49:10** | Argo CD applied it: revision 3 (`7b8b55bbb`) created, one new pod next to the old one (50%), canary check started | AnalysisRun `creationTimestamp`, Rollout events |
| 11:49:14 | First `500` seen by the probe | probe log |
| **11:50:10** | Canary check measured an error rate of **0.274** (limit 0.02) and failed; latency was fine (p95 9.5 ms) | AnalysisRun measurements |
| **11:50:10** | `RolloutAborted`: the canary Service switched back to the old version (`857b4ff95`), the new pod was scaled from 1 to 0 | Rollout events |
| 11:50:10 | Last `500` seen by the probe | probe log |
| 11:50 to 12:10 | Rollout `Degraded`: Git still asked for the bad version, so the Rollout waited, with the old version serving | `kubectl get rollout` |
| about 12:10 | PR #58 merged: `git revert -m 1` of the merge commit of #57 | GitHub |
| next Argo CD check (within 3 minutes) | `flynest` Synced and Healthy at revision `eee8897`; Rollout `Healthy`, with no new pods started | `kubectl get application`, `kubectl get rollout` |
| 13:28:06 | Probe stopped | probe log |

## Results

**The canary check.** The first measurement of the error rate, 60 seconds after the new pod started, was 27.4%
of its answers. One failed measurement is enough (`failureLimit: 0`), so the release was aborted at once. The
latency check passed (9.5 ms): this version was fast but wrong, so the error check is the one that caught it.
The `traffic` measurement shows "Inconclusive" because its test-traffic Job was stopped when the check ended
early; it does not count as a result.

**The pods.** The watch showed `CURRENT` go from 1 to 2 (old and new pod) and back to 1, while `AVAILABLE` never
went below 1. The events show that only the new version's ReplicaSet was scaled down; the old one was never
touched.

**The probe.**

| Answer | Count | When |
| --- | --- | --- |
| `401` (answered normally) | 2,352 | the whole time |
| `500` (failed answer from the bad pod) | 5 | 11:49:14, 11:49:21, 11:49:26, 11:49:52, 11:50:10: only while the bad pod ran |
| `000` (no answer within 2 seconds) | 3 | 11:41:59, 12:05:18, 12:51:14: none during either release |

The three `000` answers came 7 minutes before the release, in the quiet time between the abort and the revert,
and 40 minutes after the end, when nothing was changing in PROD.

**Cause (analysed on 21 Dec).** A probe request travels from the ops VM over the internet to
Traefik on the server, then to web (nginx), which passes `/api` requests to booking-service. CloudWatch still
holds booking-service's logs for 18 Dec. One minute around each `000` was analysed (four minutes for the third).

| `000` at | booking-service's log | Reading |
| --- | --- | --- |
| 11:41:59 | Every request answered `401` in 0 ms; one gap of 3.3 s between two requests (normal: 1.8 to 1.9 s) | One request was slow on the network: it reached booking-service late and was answered at once, but the answer came back after the probe's 2-second limit |
| 12:05:18 | The same, with one gap of 3.0 s | The same pattern |
| 12:51:14 | In the minute around it, every request answered `401` in 0 ms. Over 4 minutes, 130 requests at a steady rhythm (gaps 1.76 to 2.11 s), none missing | The request reached booking-service on time and was answered; the answer was lost on the way back. A broken connection also gives `000`, without the 2-second wait |

So in all three cases booking-service answered every request it received, at once, and without errors. The three
lost answers (3 of 2,360, about 0.13%) happened on the path between the ops VM and the pods, outside the FlyNest
services: the office internet, the trip from Dhaka to Virginia, Traefik or web. The exact point cannot be determined
for two reasons: the probe did not record curl's exit code (lesson 5), and web's nginx writes no line for the
requests it passes on, so that step is invisible in CloudWatch (lesson 7).

**Effect on customers.** About half of the booking requests went to the bad pod for 60 seconds, and about
27% of those failed. The probe saw 5 failed answers out of about 33 in that minute (about 15%). In Grafana, the
booking availability for 5-minute windows dipped to about 91% at 11:50 and was back at 100% by 11:55. The
1-hour burn rate peaked at 11.5, below the fast-burn alert level of 14.4, so no burn alert was sent. These numbers
include the canary check's own test traffic, which went only to the bad pod, so real customers saw a smaller
share of errors than the dashboard shows.

## Rollback with the Jenkins job, 24 Dec 2026

On 18 December, the manual rollback was a `git revert`. Since 22 December, the job `flynest-promote-prod` performs it with `ACTION` = `rollback`
([ADR-0021](../adr/0021-release-branch.md)). This test confirmed the job in PROD. The current version was not faulty: `booking-service`
returned to its previous image, which differs only in a README file.

| Time (Dhaka) | Event | Source |
| --- | --- | --- |
| 13:30:36 | The approved rollback moved `release/prod` | Commit [`80011d9`](https://github.com/SujoySadhu/FlyNest/commit/80011d9) |
| 13:30:40 | The rollback was recorded on `main` | Commit [`7592256`](https://github.com/SujoySadhu/FlyNest/commit/7592256) |
| 13:32:31 | The canary check of the previous image started, after a requested refresh of Argo CD | AnalysisRun |
| 13:35:31 | The last of the four measurements passed | AnalysisRun |

**Result:** the rollback took **4 min 55 s**, from the change in Git to the passed check. The number of available pods was never below 1, and the
pod then ran the previous image (`sha256:b2aff58b…`).

**Limitation:** failed requests were not measured during this test.

## Lessons learned

1. **A canary limits the damage; it does not prevent it.** For 60 seconds, some real requests failed. Sending a
   smaller share to the new version (for example 10% instead of 50%) would need traffic splitting in Traefik; with
   one pod per version, the split is about half and half. That is a possible improvement, not needed now.
2. **The check reacts as fast as it was designed to.** 60 seconds is the check's `initialDelay` before the first
   measurement. A shorter delay would catch a bad version sooner, but would judge it on fewer answers.
3. **After an automatic abort, Git must be fixed too.** The Rollout stays `Degraded` until Git changes, because Git
   still asks for the bad version. `git revert` of the release commit is the clean way back; it started no new pods.
4. **Argo CD's 3-minute check adds up to 3 minutes** before a revert reaches PROD.
5. **The probe should record curl's exit code.** Then a timeout (exit code 28) and a refused connection (exit
   code 7) can be told apart, and a `000` no longer needs explaining. This is a small change for the next run.

6. **A `401` proves that booking-service answered, not that a booking works.** The probe calls
   `/api/v1/bookings` without logging in. In the next rehearsal, the probe also logs in and searches flights (or makes a
   test booking) every few seconds, so a failed booking path shows up even when the service still answers.
7. **web should log the requests it passes on.** An nginx access log line with the status, the total time and
   booking-service's time (`$request_time`, `$upstream_response_time`) would show where a slow request spent its
   time. This is a small change, planned with the security review (T4.2.1).

## Procedure for a repetition

1. Start the probe on the ops VM, with today's PROD address from `bash scripts/server.sh status`:
   `bash /vagrant/scripts/probe.sh https://<PROD IP>/api/v1/bookings /home/vagrant/probe.log`
2. In the PROD shell, watch the Rollout: `sudo kubectl -n flynest get rollout booking-service -w`
3. Merge a pull request with the patch of #57 (`FAULT_ERROR_RATE` to `0.3` in the PROD overlay).
4. After the Rollout drops back to one pod, collect the state, the AnalysisRun and the events (Runbook 4.5).
5. Revert the merge commit (`git revert -m 1 <merge commit>`) in a new pull request and merge it.
6. When the Rollout is `Healthy`, stop the probe with Ctrl+C and keep its summary.
