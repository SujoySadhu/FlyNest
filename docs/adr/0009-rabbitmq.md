# ADR-0009: RabbitMQ for booking events and email

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-03, accepted 2026-12-23 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686) |

## Context
- The product needs *"at least one job [that] happens in the background, for example sending a confirmation after an order"* (*Project Handbook, §3.1*).
- In FlyNest, a confirmed or cancelled booking sends an email. Email must never slow down or break the booking itself.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** RabbitMQ | Messages survive restarts; failed emails retried or parked; management screen; metrics built in | One more service to run (about 150 MB) |
| **B.** Redis Streams (Redis is already used) | No new component | Weaker delivery guarantees by default; mixes cache and events |
| **C.** Booking calls notification directly over HTTP | Simplest | Not a background job; booking fails when email is down |
| **D.** Kafka | Event history and replay | Far too heavy for a 4 GiB server |

## Decision
**Option A is selected: RabbitMQ.**

Why:
- Reliable background delivery with retries, at low cost.
- Booking keeps working even when email is slow or down.

## Consequences
**Benefits**
- Failed messages are kept, not lost.
- Queue length is a useful alert signal.

**Accepted risks**
- Another service to run and monitor. It holds no long-term business data, so a restart loses nothing important.

**Revisit if**
- PROD memory is too tight. Fallback: Redis Streams.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| E-ticket email received in Mailpit, [Redmine #659549](https://redmine.bjitgroup.com/issues/659549) | The booking event reached the notification service | Done |
| Smoke test passed twice, [Redmine #659549](https://redmine.bjitgroup.com/issues/659549) | The full journey, including events, works | Done |
