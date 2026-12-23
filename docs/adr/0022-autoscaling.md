# ADR-0022: Autoscaling by CPU with HPA, and by queue length with KEDA

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-23 | [T4.2.2 #660059](https://redmine.bjitgroup.com/issues/660059) |

## Context
- Search and booking must stay fast when many customers come, and the service levels must hold ([SLOs](../slo.md)).
- There is one server with 4 GB of memory, and about 1 GB of it is free. More pods must fit, and must go away again.
- The email worker mostly waits for the mail server. When it falls behind, its CPU stays low, but its queue grows.
- booking-service and flight-service are Argo Rollouts ([ADR-0014](0014-canary-argo-rollouts.md)), so the autoscaler must work with that type.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Kubernetes' own HPA by CPU for the two web services, KEDA by queue length for the email worker | Each service grows by what really limits it; HPA needs nothing new; HPA works with Rollouts | KEDA is one more tool (two pods) |
| **B.** HPA by CPU for all three | Nothing new to install | The email worker would not grow when emails wait |
| **C.** HPA for all, with the queue length from Prometheus through an adapter | One scaling method | The adapter is also a new tool, with harder rules to write and to explain |
| **D.** A fixed number of pods | Simplest | 3 pods of everything all day do not fit in 4 GB, and 1 pod is not enough in a rush |

## Decision
**Option A is selected.** [autoscaling.yaml](../../deploy/base/autoscaling.yaml) lets each of the three services run 1 to 3 pods.
- flight-service and booking-service grow above 70% of the CPU they reserve.
- notification-service gets one pod for every 10 waiting emails.
- Pods are removed after 3 quiet minutes, so a short pause does not stop and start them.
- KEDA 2.21.2 comes from its official chart. It may read secrets and change workloads only in `flynest` and its own namespace. One network rule lets it reach RabbitMQ. Its checking webhook is off, to save memory.

## Consequences
**Benefits**
- The shop grows in under a minute without a person, and gives the memory back.
- The same settings run in DEV and PROD.

**Accepted risks**
- **More pods do not help when the server itself is lost or full.** That needs more servers (Production Hardening Roadmap).
- **Database connections.** At 3 pods each, all services together could open 105 connections in the worst case, and PostgreSQL allows 100. It cannot happen with today's load: each request uses one connection for a moment. Raise PostgreSQL's limit before raising the number of pods.
- `replicas` is no longer in Git for these services, so Git shows the range, not the number running now.
- **PROD has little spare memory.** At about 80% in quiet times there is room for a few more small pods, not for all three services at their maximum on a bad day. `NodeMemoryHigh` warns at 85%.
- On a new server the `flynest` app must wait until KEDA is installed. It tries again by itself.

**Revisit if**
- There is more than one server: then raise the limits and spread the pods.
- KEDA is needed for more than one service: then turn its webhook on.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| [Load test](../reports/load-test.md), 23 Dec, 50 customers: 1 → 3 and 1 → 2 pods, back to 1 in 3.5 minutes, no failed request, highest memory 83% | The web services grow and shrink, and the service levels hold | Done |
| Queue test, 23 Dec, 8,000 emails: 1 → 3 pods in about 20 seconds, back to 1 | KEDA reads the queue and scales | Done |
| The three autoscalers in PROD, 23 Dec: all show numbers, smoke test passed. Memory first rose to 93% and was brought back to about 80% ([load test](../reports/load-test.md), "In PROD") | PROD has the same settings, and they fit | Done |
