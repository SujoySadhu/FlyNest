# ADR-0001: Custom application (FlyNest, Flight Booking)

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-03, accepted 2026-12-23 | [T1.1.1 #659202](https://redmine.bjitgroup.com/issues/659202) |

## Context
- The client needs a real-looking microservices product (*Project Handbook, §3.1 "What the application must have"*):
  - at least four services, each doing one business job, plus a customer screen;
  - at least two ways of storing data;
  - services that talk to each other, and one background job;
  - more than one programming language.
- Open-source code, custom code written with AI help, or a combination of both is permitted.
- Application features earn no marks: *"a simple product on an excellent platform beats a rich product on a weak one"* (*Project Handbook, §1.3*).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Reuse an open-source flight-booking app | Less code to write | Few complete ones; most are monoliths or one language; all their Docker and pipeline files must be deleted; licence to track |
| **B.** Custom application (FlyNest), written with AI help | Fits every rule by design; no licence risk; every service fully understood | About one day to write and check |
| **C.** Open-source core with custom services | Some reuse | Two code styles and licences; most drawbacks of A |

## Decision
**Option B is selected: the custom application FlyNest.**

Why:
- It meets every rule in §3.1 by design.
- It stays small and fully understood, so the four weeks go into the platform.

What FlyNest is:
- **Services:** auth and payment (Node.js), booking with a hold-expiry worker (Go), flight and notification (Python), web front end (React).
- **Data:** PostgreSQL and Redis; booking events through RabbitMQ.
- **Extra:** a data generator for realistic traffic.

## Consequences
**Benefits**
- No licence or provenance questions.
- Every service can be explained at checkpoints.

**Accepted risks**
- Application bugs are ours to fix, and that time earns no marks. Mitigation: features are frozen after Week 1.

**Revisit if**
- Not expected: the category is approved.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| [First commit 19fa6ba](https://github.com/SujoySadhu/FlyNest/commit/19fa6ba) | The code is original, and the first commit holds application code only | Done |
| [Smoke test passed twice, Redmine #659549](https://redmine.bjitgroup.com/issues/659549) | The application works end to end | Done |
