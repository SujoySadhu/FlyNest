# ADR-0014: Canary releases with Argo Rollouts

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-17, accepted 2026-12-18 | [T3.1.4 #660043](https://redmine.bjitgroup.com/issues/660043); rehearsed in [T3.1.5 #660044](https://redmine.bjitgroup.com/issues/660044) |

## Context
- The client needs *"a bad release rolls back automatically with no failed customer requests"* (*Project Handbook, §4 "Client Must-haves", need 4*).
- Today a new image replaces the old pod completely. A broken version reaches every customer, and only a person can roll it back (a Git revert).
- PROD is one server with 4 GiB of memory, already about 75% used ([ADR-0015](0015-monitoring.md)). Each service runs one pod.
- There is no service mesh, and the ingress is the Traefik that comes with k3s ([ADR-0002](0002-k3s.md)).
- Prometheus already runs in both clusters and copies Argo Rollouts' pod label onto every number (T3.2.1).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Argo Rollouts, basic canary: split traffic by counting pods, check Prometheus between steps | Automatic check and rollback; no extra traffic component; small controller (128 Mi limit); fits GitOps (a Rollout is a normal object in Git) | With one pod per service the only split is 50%; the check needs traffic to judge |
| **B.** Argo Rollouts with Traefik traffic routing (exact percentages) | Any percentage (for example 20%) | Needs Traefik's weighted-service objects and more permissions; more parts to manage on one server |
| **C.** Flagger | Similar features | Built for a service mesh or a specific ingress; another tool; less common with Argo CD |
| **D.** Keep rolling updates, roll back by hand | Nothing new | A bad release reaches everyone; does not meet need 4 |

## Decision
**Option A is selected: Argo Rollouts (chart 2.44.1, app v1.11.0) with a basic canary for booking-service, flight-service and web.**

The steps:
| Service | Steps |
|---|---|
| booking-service, flight-service | Set weight 50% (one new pod next to the old one) → the `canary-health` check (about 3 minutes) → 100% |
| web | Set weight 50% → pause 2 minutes → 100% (nginx publishes no request numbers to check) |

The `canary-health` check ([deploy/base/canary-analysis.yaml](../../deploy/base/canary-analysis.yaml)) looks only at the new version's pods:
- **traffic**: a small Job calls a real page of the new pod about once a second for 2.5 minutes, through a `-canary` Service that reaches only the new pod. Without it, the check would have no numbers in DEV, where nobody uses the website.
- **error-rate**: under 2% of the answers may be server errors (5xx).
- **latency**: 95% of the answers must come within 0.5 seconds.
- Kubernetes' own checks (`/healthz`, `/readyz`, `/version`) are left out. One failed measurement, or no numbers at all, fails the release.

Why:
- It meets need 4 with the existing Prometheus, and adds only one small controller.
- The ticket first planned 20% → 50% → 100%. With one pod per service and no traffic router, 20% cannot exist (a pod cannot be split), so the steps are 50% → 100%.
- The check is strict on purpose: a version that was never tested must not pass.
- The controller was installed first (T3.1.4 part A, 15 Dec), and the services were changed the next day, so a problem in either step was easy to find.

## Consequences
**Benefits**
- A broken booking-service or flight-service release is stopped and removed by itself, with only about half of the requests reaching it, and only for at most about 3 minutes.
- Every release leaves a record: the AnalysisRun with each measurement.
- Jenkins and the PROD promotion work as before: they still only change image digests in Git ([ADR-0011](0011-image-tags.md)).

**Accepted risks**
- During the check, about half of real customers use the new version. A broken version can fail some of their requests for up to about 3 minutes.
- The first switch from Deployment to Rollout removes the old pod before the new one is ready: about 20 to 30 seconds without that service, once per environment.
- One extra pod of the service runs during a release, plus the small traffic Job (32 Mi). PROD has room for this today.
- The other services (auth, payment, notification, hold-expiry) still use normal rolling updates.
- No Rollouts dashboard or kubectl plugin (about 145 MB). `kubectl get rollout` and `kubectl get analysisrun` are used instead (Runbook 4.5).
- Only image digests go through the approval ([ADR-0011](0011-image-tags.md)). A change to `deploy/base`, such as a Rollout's steps, reaches PROD as soon as it is merged. Fixed in Week 4: PROD follows a release branch that only the promotion job moves ([ADR-0021](0021-release-branch.md)).

**Revisit if**
- Services run more than one pod: then finer steps (for example 25%) are possible without a traffic router.
- PROD memory goes over about 85% during a release.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Argo Rollouts controller running in DEV and PROD (T3.1.4 part A) | The controller works with the Argo CD setup (not yet the canary itself) | Done (15 Dec) |
| A good release in DEV: Rollout steps and a Successful AnalysisRun (Jenkins build #17) | The check passes a healthy version | Done (T3.1.4, 17 Dec) |
| The same in PROD after promotion (booking-service digest `8b837d07`, AnalysisRun Successful) | Works in PROD | Done (T3.1.4, 17 Dec) |
| A PROD release with `FAULT_ERROR_RATE=0.3`: the check measured 0.274 errors and Argo Rollouts aborted it 60 seconds after it started; no failed connection during the release ([rollback rehearsal report](../reports/rollback-rehearsal.md)) | Automatic rollback without downtime | Done (T3.1.5, 18 Dec) |
| A good flight-service release in PROD stopped, because Prometheus had no numbers for the new pod after 60 seconds; the old version kept serving, and the repeated check passed. The first measurement now waits 90 seconds | No numbers means no release. A bad version now stays about 30 seconds longer | Done (T4.2.2, 23 Dec) |

Status becomes **Accepted** only when at least one item is Done.
