# ADR-0015: How we monitor DEV and PROD

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-04 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in T3.2.1–T3.2.3 |

## Context
What the client needs:
- *"We can see the health of every service, we are alerted when something breaks, and we agree a service level you measure"* (*Project Handbook, §4, need 5*).
- *"Nothing public that does not have to be"* (*need 7*).
- Logs are kept for 7 days; CloudWatch and SNS are allowed (*AWS Guideline, §4–5*).

Our limits:
- PROD is one server with 4 GiB of memory, shared with the whole application.
- The `ops` VM on the laptop has 4 GB, shared with Jenkins ([ADR-0005](0005-vagrant-dev.md)).
- The laptop cannot be reached from the internet.

The earlier plan copied PROD's metrics to a central store on the `ops` VM through an open port (9443). That opened a port on PROD and needed too much memory on `ops`.

## Options considered
| Option | Good | Bad |
|---|---|---|
| **A.** Monitoring in each cluster, plus a central store on `ops` that pulls PROD's metrics through port 9443 | 15 days of history in one place | Opens a port on PROD; heavy on `ops`; certificates to manage |
| **B.** Each cluster monitors itself; one Grafana on `ops` reads both, reaching PROD through Session Manager | No open port; light; simple | PROD keeps 7 days of history; PROD graphs need the private tunnel open |
| **C.** CloudWatch only | Fully managed by AWS | Costs money for each metric; little detail per service; weak for measuring a service level |
| **D.** A hosted monitoring service | Nothing to run | Data leaves AWS; another outside account; not an allowed service |

## Decision
**We chose B: each cluster monitors itself, CloudWatch watches from outside, and one Grafana on `ops` shows both.**

How it works:
1. **Inside each cluster (DEV and PROD):** a trimmed monitoring stack, installed by Argo CD from its official chart ([ADR-0006](0006-gitops-argocd.md)):
   - **Prometheus** collects the numbers every 30 seconds. PROD keeps 7 days, capped at 2 GB of disk.
   - **node-exporter** reports the server's CPU, memory and disk.
   - **kube-state-metrics** reports whether each service is running and healthy.
   - **Alertmanager** sends alerts.
2. **Alerts:** PROD's Alertmanager sends alerts to **SNS**, which emails me. It uses the server's own AWS role, so no keys are needed. The alert rules are kept in Git: service down, many errors, a service restarting again and again, disk filling up, service level at risk.
3. **A watcher outside the server:** if the whole PROD server stops, it cannot alert anyone about itself. So **CloudWatch alarms**, which run outside the server, email me through SNS when:
   - the server fails its health check;
   - its CPU credits run low;
   - its regular "I am alive" signal (heartbeat) stops arriving.
4. **Logs:** Fluent Bit sends every service's logs to **CloudWatch Logs**, kept for 7 days.
5. **Graphs:** one **Grafana** on the `ops` VM, with dashboards stored as code in Git and a **DEV / PROD switch**.
   - It reads DEV's Prometheus directly over the VM network.
   - It reads PROD's Prometheus through a **Session Manager tunnel**: the same private access used for `kubectl`, with no open port.
   - It shows CPU and memory for both DEV and PROD.
6. **Service level:** PROD's Prometheus measures it, for example *"99% of booking requests succeed over 7 days"*, matching the 7 days of stored data.

## Consequences
**Benefits**
- No port is opened on PROD for monitoring.
- Alerts work on their own: they go straight from PROD (or CloudWatch) to email, and never depend on the laptop.
- Light enough for PROD's 4 GiB and the 4 GB `ops` VM.

**Risks we accept**
- PROD keeps only 7 days of metrics. That is enough for a weekly service level and a four-week project.
- PROD graphs can only be seen while the private tunnel is open.
- DEV alerts are shown in DEV's Alertmanager but not emailed, because DEV is a test copy.

**Revisit if**
- Prometheus in PROD uses too much memory. Then collect fewer metrics or keep fewer days.
- The client wants long-term history. Then store older metrics in S3.

This record replaces the earlier plan for ADR-0020 (copying metrics through port 9443).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Grafana showing CPU and memory for DEV and PROD | Health of both environments is visible | Planned (T3.2.2) |
| A test alert email from PROD Alertmanager through SNS | Alerts reach me | Planned (T3.2.1) |
| A CloudWatch alarm email when the heartbeat stops | The outside watcher works | Planned (T3.2.3) |
| Security group of PROD with no monitoring port open | Nothing public that need not be | Planned (T3.2.2) |
