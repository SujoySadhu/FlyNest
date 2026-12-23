# ADR-0015: Monitoring of DEV and PROD

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-04, accepted 2026-12-15 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in [T3.2.1 #660046](https://redmine.bjitgroup.com/issues/660046)–T3.2.3 |

## Context
Client requirements:
- *"We can see the health of every service, we are alerted when something breaks, and we agree a service level you measure"* (*Project Handbook, §4, need 5*).
- *"Nothing public that does not have to be"* (*need 7*).
- Logs are kept for 7 days; CloudWatch and SNS are allowed (*AWS Guideline, §4–5*).

Limits:
- PROD is one server with 4 GiB of memory, shared with the whole application.
- The `ops` VM on the laptop has 4 GB, shared with Jenkins ([ADR-0005](0005-vagrant-dev.md)).
- The laptop cannot be reached from the internet.

The earlier plan copied PROD's metrics to a central store on the `ops` VM through an open port (9443). That opened a port on PROD and needed too much memory on `ops`.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Monitoring in each cluster, plus a central store on `ops` that pulls PROD's metrics through port 9443 | 15 days of history in one place | Opens a port on PROD; heavy on `ops`; certificates to manage |
| **B.** Each cluster monitors itself; one Grafana on `ops` reads both, reaching PROD through Session Manager | No open port; light; simple | PROD keeps 7 days of history; PROD graphs need the private tunnel open |
| **C.** CloudWatch only | Fully managed by AWS | Costs money for each metric; little detail per service; weak for measuring a service level |
| **D.** A hosted monitoring service | Nothing to run | Data leaves AWS; another outside account; not an allowed service |

## Decision
**Option B is selected: each cluster monitors itself, CloudWatch watches from outside, and one Grafana on `ops` shows both.**

Design:
1. **Inside each cluster (DEV and PROD):** a trimmed monitoring stack, installed by Argo CD from its official chart ([ADR-0006](0006-gitops-argocd.md)):
   - **Prometheus** collects the numbers every 30 seconds. PROD keeps 7 days, capped at 2 GB of disk.
   - **node-exporter** reports the server's CPU, memory and disk.
   - **kube-state-metrics** reports whether each service is running and healthy.
   - **Alertmanager** sends alerts.
2. **Alerts:** PROD's Alertmanager sends alerts to **SNS**, which sends an email. It uses the server's own AWS role, so no keys are needed. The alert rules are kept in Git: service down, many errors, a service restarting again and again, disk filling up, service level at risk.
3. **Monitoring from outside the server:** if the whole PROD server stops, it cannot alert anyone about itself. Therefore, **CloudWatch alarms**, which run outside the server, send an email through SNS when:
   - the server fails its health check;
   - its CPU credits run low;
   - its regular heartbeat signal is missing.
4. **Logs:** Fluent Bit sends every service's logs to **CloudWatch Logs**, kept for 7 days.
5. **Graphs:** one **Grafana** on the `ops` VM, with dashboards stored as code in Git and a **DEV / PROD switch**.
   - It reads DEV's Prometheus directly over the VM network.
   - It reads PROD's Prometheus through a **Session Manager tunnel**: the same private access used for `kubectl`, with no open port.
   - It shows CPU and memory for both DEV and PROD.
6. **Service level:** PROD's Prometheus measures it, for example *"99% of booking requests succeed over 7 days"*, matching the 7 days of stored data.

## Implementation: metrics, alerts and logs (T3.2.1, 15 Dec)
- **A separate Argo CD project, "platform".** The "default" project remains restricted to the FlyNest repository, without cluster-wide objects. "platform" may install only from the official monitoring and Fluent Bit chart repositories, only into the `monitoring` namespace, with only four cluster-wide kinds (Namespace, CustomResourceDefinition, ClusterRole, ClusterRoleBinding). It is kept in Git (`deploy/argocd/<env>/platform-project.yaml`).
- **The monitoring stack** is kube-prometheus-stack **96.2.1** (`deploy/argocd/<env>/monitoring.yaml`), trimmed for small servers:
  - Grafana is off (one Grafana on `ops`, T3.2.2).
  - The k3s control-plane targets are off, because k3s runs them inside one program, so they would always show DOWN. The API server target is off too, because its metrics are large.
  - Only the FlyNest alert rules are active; the chart's default rules and admission webhooks are off.
  - Prometheus scrapes every 30 seconds and keeps 7 days, at most 2 GB, on a 3 GB volume, with a 400 MB memory limit.
- **The monitored targets and alert rules** are in `deploy/monitoring/`: a ServiceMonitor for the five services (labelled `flynest.io/metrics`), one for RabbitMQ's queue numbers (port 15692), and six rules: crash looping, server errors above 5%, p95 latency above 500 ms, memory above 85%, disk above 80%, and messages in the dead-letter queue. The ServiceMonitor also copies the Argo Rollouts pod label onto every number, so the canary checks can tell new pods from old ones (T3.1.4).
- **Its own Argo CD app, `flynest-monitoring`.** At first these objects were part of the `flynest` app. In DEV, the first sync came before the monitoring app had installed the ServiceMonitor type, and after 5 retries the app stayed OutOfSync. A failed object can also stop the later sync waves of the same app. So the objects moved to their own app, which retries up to 10 times (about 37 minutes) and cannot block the application.
- **Email alerts, PROD only.** Alertmanager sends to the SNS topic `trainee-30259-flynest-sns-alerts` (`infra/terraform/prod/alerts.tf`), signing in with the server's role, which may publish to that topic only. Alerts are grouped by alert and service, repeated every 4 hours, and a second email says when a problem is over. DEV keeps the default, which sends nothing.
- **Logs, PROD only.** Fluent Bit **0.59.0** (`deploy/argocd/prod/logging.yaml`) reads the log files of the six services, one input and one output per service, and sends each to its own CloudWatch log group. The service name comes from the file name, so Fluent Bit needs no access to the Kubernetes API. The web service's group stays almost empty, because nginx's access log is off; the backend services log every request.

## Implementation: Grafana (T3.2.2, 17 Dec)
- **A fixed port for Prometheus.** In both clusters the Prometheus Service is a NodePort on **30090** (`deploy/argocd/<env>/monitoring.yaml`). The chart also gives Prometheus's small config-reloader a random node port (30104 in PROD). In PROD the security group still opens only 80 and 443, so neither port can be reached from the internet.
- **DEV:** Grafana reads `192.168.56.10:30090` directly over the laptop's private VirtualBox network.
- **PROD: a tunnel opened by a person.** The first build gave the tunnel its own AWS user on the `ops` VM. AWS refused every session: the trainee permissions boundary (version v7) does not allow `ssm:StartSession` for any user or role created by a trainee (it allows only the server-side agent channels and `ssm:SendCommand`). The user and its key were removed the same evening. The tunnel is now opened by a person on the laptop, under that person's AWS login, with `scripts/server.sh tunnel`: it carries the laptop's `127.0.0.1:9091` through Session Manager to port 30090 on the server itself (`AWS-StartPortForwardingSession`; the trainees' group policy does not allow the `...ToRemoteHost` type, tested 17 Dec). A Windows port-forwarding rule makes that port reachable at `192.168.56.1:9091` on the VirtualBox network only, and a firewall rule lets only the `ops` VM (`192.168.56.20`) in (Runbook 6.4). WSL 1 shares Windows' network, so no other step is needed.
- **Assessment:** access to PROD's numbers is opened on purpose by a person, for a limited time, and CloudTrail records it under that person's name; no key for PROD access is stored on a VM. The cost: PROD graphs are empty while the tunnel is closed.
- **Grafana as code.** Grafana 13.3.0 on the `ops` VM loads its two data sources (DEV and PROD) and its dashboards from `infra/grafana/` at start; changes made in the web page are not kept. The admin password comes from `secrets/grafana/admin-password`.
- **The first dashboard, "FlyNest platform".** An **Environment** switch chooses DEV or PROD. It shows node CPU, node memory, pod CPU, pod memory, and node CPU steal, which shows when PROD runs out of CPU credits (the 17 Dec problem).

## Implementation: external monitoring (T3.2.3, 17 Dec)
- **Six CloudWatch alarms** in Terraform (`infra/terraform/prod/cloudwatch-alarms.tf`), all emailing through the alerts topic when they start and when they end: AWS health check failed; CPU above 80% for 10 minutes; extra CPU cost above US$0.50 (`CPUSurplusCreditBalance` above 600, replacing the planned "credit balance under 50", which means nothing since the server moved to unlimited CPU credits on 17 Dec); the heartbeat; memory above 90%; root disk above 85%.
- **The heartbeat.** A Prometheus rule, `Watchdog`, always fires. PROD's Alertmanager sends it every minute to its own SNS topic, `trainee-30259-flynest-sns-heartbeat`; SNS calls the Lambda `trainee-30259-flynest-lambda-heartbeat` (`infra/heartbeat/lambda_function.py`), which writes `FlyNest/Heartbeat = 1`. The Lambda's role has the permissions boundary and may only write that number and its own log.
- **No email every night.** The heartbeat alarm uses metric math: `IF(FILL(cpu, 0) > 0 AND FILL(hb, 0) == 0, 1, 0)`. The server's CPU number exists only while it runs, so a stopped server never counts as "no heartbeat". It waits 15 minutes, not 10, because after the 08:00 start the cluster needs several minutes before the first heartbeat.
- **Memory and disk from the CloudWatch agent** (pinned 1.300075.0b2061), installed by `scripts/bootstrap.sh` (step 11, PROD only) into the namespace `FlyNest`, which the server's role may already write.
- **Permissions checked first.** Before the design, the academy's group policies (ACCESS, SERVICES, ISOLATION) and the boundary were read: alarms, SNS topics, Lambda functions and roles are allowed when their names start with `trainee-30259-`.
- **Cost:** 6 of the 10 free alarms, 3 custom numbers (heartbeat, memory, disk) of the 10 free, and about 540 Lambda calls per working day, inside the free monthly allowance.

## Consequences
**Benefits**
- No port is opened on PROD for monitoring.
- Alerts work on their own: they go straight from PROD (or CloudWatch) to email, and never depend on the laptop.
- Light enough for PROD's 4 GiB and the 4 GB `ops` VM.

**Accepted risks**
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
| Grafana showing CPU and memory for DEV and PROD | Health of both environments is visible | Done (T3.2.2, 17 Dec) |
| DEV: the `up` table (every target 1) and the Alerts page (6 rules, Inactive). PROD: `count(up)` = 16 and `up == 0` empty (promtool) | Every target is watched and UP | Done (T3.2.1, 15 Dec) |
| The emails "[FlyNest PROD] TestAlert (firing)" and "(resolved)" from SNS | Alerts are delivered | Done (T3.2.1, 15 Dec) |
| `aws logs tail /trainee-30259/flynest/booking-service`: the smoke test's requests | Logs reach CloudWatch | Done (T3.2.1, 15 Dec) |
| `kubectl top nodes` on PROD with monitoring and logging: 2886 MB (75%) | It fits on PROD (under 3.5 GB) | Done (T3.2.1, 15 Dec) |
| A CloudWatch alarm email when the heartbeat stops: "ALARM: trainee-30259-flynest-alarm-heartbeat" at 21:57, then "OK" at 22:11 once Watchdog reached it | The external monitoring works | Done (T3.2.3, 17 Dec) |
| Security group of PROD with no monitoring port open (inbound 80 and 443 only) | Nothing public that need not be | Done (T3.2.2, 17 Dec) |
