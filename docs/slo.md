# FlyNest service levels (SLOs)

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 17 Dec 2026 | Sujoy (trainee 30259) | First version (T3.2.4) |

This page defines what "FlyNest works well enough" means in numbers, how it is measured, and what to do when
a target is at risk. It answers the client's need 5: *problems are found before customers notice*
([BRD](01-brd.md), need 5).

## The two service levels

| | SLO 1: booking availability | SLO 2: fast search |
| --- | --- | --- |
| **Customer expectation** | "My booking works." | "Search answers quickly." |
| **Measured as (the SLI)** | The share of booking-service requests that did **not** fail with a server error (5xx) | The share of flight searches (`/api/v1/flights/search`) answered within **0.25 seconds** |
| **Target** | **99.5%** | **95%** |
| **Error budget** | 0.5% of booking requests may fail | 5% of searches may be slower |
| **When counted** | Business hours, 09:00 to 17:00 Dhaka, working days | The same |
| **Left out** | Kubernetes' own checks (`/healthz`, `/readyz`, `/version`, `/metrics`) | Everything except the search route |

### Why these choices

- **Business hours only.** The PROD server runs from 08:00 to 17:00 on working days. The first hour after the start is
  the cluster starting up, not customers. Prometheus works in UTC, so the rules count 03:00 to 11:00 UTC.
- **250 ms instead of the planned 300 ms.** Flight-service measures response times in fixed steps (0.25 s, then 0.5 s).
  A share "under 300 ms" can only be guessed between two steps. 250 ms is the closest **exact** target, and it is
  stricter than planned. Adding a 0.3 s step would change the frozen application; it can be done later if needed.
- **Server errors only.** A 4xx answer (for example, a wrong card or a missing login) is the customer's mistake and the
  service working correctly, so it does not use the budget.

## How it is measured

Prometheus rules in [`deploy/monitoring/monitoring.yaml`](../deploy/monitoring/monitoring.yaml), group `slo`:

| Recording rule | Meaning |
| --- | --- |
| `flynest:booking_requests:rate5m` | Booking requests per second (5-minute window), in business hours |
| `flynest:booking_errors:rate5m` | Of those, failed with 5xx (0 when there were none) |
| `flynest:booking_error_ratio:rate5m`, `...rate30m`, `...rate1h`, `...rate6h` | The share of failed booking requests over each window |
| `flynest:search_requests:rate5m` | Searches per second |
| `flynest:search_fast:rate5m` | Of those, answered within 0.25 s |

The alerts use these recording rules. The dashboard uses the same formulas on the raw numbers (a Prometheus
"subquery"), so it can also show the time before the rules existed. Values over a longer time (for example 24 hours)
add up the 5-minute values, so they also count business hours only. The rules were checked with `promtool` before merging, including a test that the business-hours filter works.

## Where to see it

Grafana on the ops VM ([Runbook 6.3](06-runbook.md)), dashboard **FlyNest service levels**: both service levels for
the selected time (24 hours by default), the error budget left, and the burn rate over time. Choose DEV or PROD
with **Environment**; PROD needs the tunnel open.

## Alerts: error-budget burn rate

The **burn rate** is how fast the error budget is being used: 1 means exactly on budget. Two alerts follow the
multi-window method from Google's *Site Reliability Workbook*: each needs a long and a short window together, so it
fires quickly in a real problem and stops soon after the problem ends.

| Alert | Fires when | Severity | Meaning |
| --- | --- | --- | --- |
| `BookingErrorBudgetFastBurn` | Burn rate above 14.4 over 1 hour **and** over 5 minutes, for 2 minutes | critical | A real problem now: about 7% of booking requests fail |
| `BookingErrorBudgetSlowBurn` | Burn rate above 6 over 6 hours **and** over 30 minutes, for 15 minutes | warning | A slower problem that will use the budget within days |

In PROD both alerts are emailed through SNS, like every other alert ([ADR-0015](adr/0015-monitoring.md)).

**What to do:** open the **FlyNest services** dashboard (errors and response time per service), then follow
[Runbook 7](06-runbook.md#7-alert-response). If a release just happened, the canary should have stopped it; if it did not, roll back
in Jenkins ([Runbook 4.4](06-runbook.md#44-roll-back-prod)).

## Known limits

- **Little traffic.** PROD has few real users: mostly smoke tests and the canary checks. With few requests, one
  failed request is a large share, so the numbers jump. The data generator (Week 4) makes them steadier.
- **No separate SLO for the website.** nginx publishes no request numbers; the website is covered by the smoke test.
- **Seven days of data.** Prometheus keeps 7 days, so the longest window the dashboard can show is a week.
