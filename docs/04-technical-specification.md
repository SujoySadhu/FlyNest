# FlyNest — Technical Specification

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |
| 1.1 | 7 Dec 2026 | Sujoy (trainee 30259) | Promotion of one build from DEV to PROD; rollback that keeps booking and seat data |

## 1. Introduction

**Purpose.** This document describes the technical design of the FlyNest platform: its environments, components, connections, security, delivery, monitoring and data flow.

**Scope.** This is the design version. An as-built version follows before handover.

## 2. System overview

| Area | Design |
| --- | --- |
| Application | A web front end, five services and background jobs |
| Environments | DEV on a laptop virtual machine; PROD on one AWS server; both run k3s |
| Infrastructure | Terraform for AWS; Vagrant for the laptop machines; one bootstrap script installs k3s and Argo CD |
| Delivery | Jenkins builds and checks; Argo CD deploys from Git |
| Secrets | AWS Parameter Store, copied into Kubernetes by External Secrets |
| Monitoring | Prometheus and Alertmanager in each cluster; Grafana on the laptop; CloudWatch from outside |
| Data | Daily export to S3 and Databricks, which builds the business report |

The architecture diagram (v1) accompanies this document.

## 3. Environments

| | DEV | PROD | Tools |
| --- | --- | --- | --- |
| Location | Laptop virtual machine | AWS us-east-1 | Laptop virtual machine |
| Size | 2 vCPU, 4 GB | t3a.medium: 2 vCPU, 4 GiB, 30 GB disk | 4 GB + 2 GB swap |
| Runs | k3s, FlyNest, Argo CD Core, monitoring | k3s, FlyNest, Argo CD Core and Rollouts, External Secrets, monitoring, log shipping, scheduled jobs | Jenkins, Grafana |
| Built by | Vagrant + bootstrap script | Terraform + bootstrap script | Vagrant |
| Hours | While the laptop is on | Started each working morning, stopped each evening | While the laptop is on |

## 4. Application components

| Component | Language | Port | Data |
| --- | --- | --- | --- |
| web | React (served by nginx) | 8080 | — |
| auth-service | Node.js | 8001 | PostgreSQL `auth` |
| flight-service | Python | 8002 | PostgreSQL `flights`, Redis cache |
| booking-service + hold-expiry worker | Go | 8003 | PostgreSQL `bookings`; publishes events |
| payment-service (simulated gateway) | Node.js | 8004 | PostgreSQL `payments` |
| notification-service | Python | 8005 | PostgreSQL `notifications`; sends email |
| PostgreSQL 16 | — | 5432 | One database and user per service |
| Redis 7 | — | 6379 | Seat holds and cache |
| RabbitMQ 3.13 | — | 5672 | Booking events |

**How the services connect**
- Customer → Ingress (HTTPS) → web → services through the REST API.
- booking → flight to hold seats; booking → payment to take payment.
- booking → RabbitMQ (event) → notification → email (e-ticket).
- Each service uses only its own database.

Every service exposes health, readiness, metrics and version endpoints, writes JSON logs and reads its settings from environment variables.

## 5. Network and access

- One VPC with a public subnet and an internet gateway; no NAT gateway, Elastic IP or load balancer. Network range: to be assigned by the client.
- Security group: inbound 80 (redirected to HTTPS) and 443 only. No SSH and no monitoring port.
- Administrative access only through AWS Session Manager.
- The public IP changes daily because the server stops every night; a morning check reports the new address.
- Inside the cluster, network policies allow only the expected service-to-service paths.

## 6. Identity and secrets

| Identity | Permissions |
| --- | --- |
| PROD server role | Pull images from ECR; Session Manager; read FlyNest parameters; publish alerts to SNS; write backups and raw data to S3 |
| Jenkins image-push role | Push images to FlyNest ECR repositories only, with access lasting one hour |
| Databricks token | Upload files and run jobs; expires after 30 days |

- All roles use the permissions boundary the client requires.
- Secrets are stored only in Parameter Store as encrypted values. Terraform creates each entry with a placeholder; the real value is set once by hand, so it never appears in code or Terraform state.
- One command deletes every project resource, including the secrets.

## 7. Delivery pipeline

1. Jenkins checks the Git repository every two minutes.
2. For each changed service: unit tests → secret scan → build image → vulnerability scan → software bill of materials → image signing → push to ECR.
3. Jenkins records the new image version for DEV in Git; Argo CD deploys it to DEV and a smoke test runs.
4. After manual approval, the same image version is recorded for PROD.
5. Argo CD deploys it to PROD as a canary release; a failing release rolls back automatically.

The FlyNest services use Kustomize (one base, DEV and PROD overlays). Third-party tools are installed from their official Helm charts.

### 7.1 One build, promoted from DEV to PROD

- Each image is built once, tagged with its Git commit and identified by its digest (`sha256:…`). A digest can never point to different content.
- The DEV overlay records the digest. After approval, Jenkins writes the **same digest** into the PROD overlay; PROD never gets a rebuilt image.
- The image signature is checked before PROD. An unsigned image, or one with a different digest, is refused.
- DEV and PROD differ only in their overlays (replicas, memory, host names) and in their own secrets in Parameter Store. The image is identical.
- Proof: the running image digest is the same in DEV and PROD.

### 7.2 Rollback without losing bookings or seats

- **The services keep nothing in memory.** Bookings, payments and seat holds live in PostgreSQL on a persistent volume. Replacing or rolling back a service's pods does not touch the data.
- **Canary:** the new version first gets a small share of the traffic while Prometheus checks its error rate. If the check fails, Argo Rollouts scales the new version to zero and the old version keeps serving. Customers see no downtime.
- **Seat holds:** each hold is a row in the database with an expiry time (15 minutes). Holds survive a rollback, and expired holds are released by the booking service's expiry job, whichever version runs.
- **No double bookings or charges:** bookings, payments and refunds use idempotency keys, and every state change is a conditional update. A request retried during a rollback gives the same result, not a second booking.
- **Messages:** RabbitMQ queues are durable, and failed messages go to a dead-letter queue, so no confirmation email is lost while a service restarts.
- **Redis** only caches search results. Losing it slows search, but nothing is lost.
- **Database changes:** every migration is backward compatible (add first, remove only in a later release), so the old and new versions can both run on the same schema. The database schema is never rolled back automatically.
- **Manual rollback:** reverting the PROD overlay commit in Git makes Argo CD deploy the previous digest.

## 8. Monitoring and alerting

- Each cluster runs Prometheus, Alertmanager, node-exporter and kube-state-metrics. PROD keeps seven days of metrics.
- PROD alerts go to SNS, which sends email. CloudWatch alarms watch the server from outside: status check, CPU credits and heartbeat.
- Container logs go to CloudWatch Logs and are kept for seven days.
- Grafana on the laptop shows DEV directly and PROD through a Session Manager tunnel.
- Service level: measured in PROD, for example 99% of booking requests succeed over seven days.

## 9. Data flow

1. A daily job exports the bookings and payments changed that day as JSON lines.
2. The files are stored in S3 by date, one new file per run; raw files are never overwritten.
3. The same files are uploaded to Databricks, where a daily job cleans and checks the data and builds the business report.
4. Re-running a day produces the same numbers.

## 10. Backup and recovery

- Database backup every four hours and before the evening stop, stored in S3.
- Nightly disk snapshot.
- A timed restore test measures the recovery time and the possible data loss.

## 11. Naming and tagging

- Resource names: `trainee-30259-flynest-<type>-<role>`, for example `trainee-30259-flynest-s3-data-raw`.
- Five tags on every resource: Name, Owner, Project, Environment and CostCenter.
- Secrets are stored under `/trainee-30259/flynest/`.

## 12. Tool choices

| Area | Tool | Alternatives considered | Why chosen | Decision record |
| --- | --- | --- | --- | --- |
| Kubernetes | k3s | kubeadm, EKS, MicroK8s, kind | Certified Kubernetes that fits one 4 GiB server; EKS not allowed | ADR-0002 |
| Infrastructure as code | Terraform (S3 state, native locking) | CloudFormation, AWS CLI scripts | Plan before apply; tags set once; only allowed services | ADR-0003 |
| Laptop machines | Vagrant + VirtualBox | Hand-made VMs, kind or k3d on the host | Machines defined as code and rebuilt with one command | ADR-0005 |
| Deployment | Argo CD Core (GitOps) | Jenkins push with kubectl, Flux CD, full Argo CD | Git is the source of truth; no cluster credentials in CI; light and nothing exposed | ADR-0006 |
| Manifests | Kustomize (own services), Helm (third-party tools) | Helm for everything | Plain YAML for small DEV/PROD differences; official charts for vendor tools | ADR-0006 |
| CI | Jenkins on the laptop | Jenkins on the server, GitHub Actions | No load on PROD; taught in the training | ADR-0019 |
| Release strategy | Argo Rollouts canary | Rolling update, blue-green | Automatic rollback without downtime on one server | ADR-0014 (planned) |
| Messaging | RabbitMQ | Redis Streams, direct HTTP, Kafka | Reliable background delivery at low memory cost | ADR-0009 |
| Database | PostgreSQL, one database per service | One instance per service, Amazon RDS | Data ownership at low cost; RDS not allowed | ADR-0010 |
| Secrets | Parameter Store + External Secrets Operator | Secrets Manager, Sealed Secrets, SOPS | Allowed and free; no secret ever in Git | ADR-0008 |
| Admin access | Session Manager | SSH with a bastion or open port 22 | No open admin port; required by the client | ADR-0007 (planned) |
| Monitoring | Prometheus, Alertmanager, Grafana | CloudWatch only, hosted monitoring | Full detail at no cost; no open port | ADR-0015 |
| Logs | Fluent Bit → CloudWatch Logs | Loki, Elasticsearch | No storage load on the server; seven-day retention built in | — |
| Ingress and TLS | Traefik (built into k3s), cert-manager with a self-signed authority | ingress-nginx, Let's Encrypt | No extra component; no public domain available | — |
| Image scanning | Trivy | Grype, Snyk | Free; scans images, dependencies and configuration in one tool | ADR-0012 (planned) |
| Secret scanning | Gitleaks | TruffleHog | Fast, simple to run in the pipeline and before commits | — |
| Software bill of materials | Syft | CycloneDX tools | Standard formats; pairs with image scanning | — |
| Image signing | Cosign | Notary v2 | Simple key-based signing checked before PROD | ADR-0013 (planned) |
| Autoscaling | HPA + KEDA (queue length) | HPA only | Scales the email worker on queue length, not just CPU | ADR-0022 |
| Load testing | k6 | JMeter, Locust | Scripted tests, small footprint | — |
| Test email inbox | Mailpit | MailHog, real email service | Maintained, self-hosted, no outside service | — |
| Data platform | Databricks Free Edition with Asset Bundles | Report job on the server, notebooks made by hand | Required by the client; jobs and dashboard as code; no load on the server | ADR-0018 (planned) |

## 13. Open items

- Network range for the VPC, from the client.
- How Jenkins and the DEV cluster get AWS access from the laptop, to be confirmed with the client.
