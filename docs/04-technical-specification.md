# FlyNest Technical Specification

| Field | Value |
| --- | --- |
| Version | 2.0 (as built) |
| Date | 23 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Ticket | [T4.4.3 #660067](https://redmine.bjitgroup.com/issues/660067) |

This document describes the design of the FlyNest platform as it is built. Operating procedures are in the [Runbook](06-runbook.md), and the
reasons for each decision are in the [decision records](adr/README.md).

## 1. System overview

FlyNest is a flight-booking application with a website, five services and background jobs. It runs in containers on Kubernetes, in a test
environment (DEV) and a live environment (PROD).

![FlyNest architecture](architecture/architecture-v2.png)

**Source:** [architecture-v2.drawio](architecture/architecture-v2.drawio)

| Area | Implementation |
| --- | --- |
| Infrastructure | Terraform for AWS, Vagrant for the laptop, one [bootstrap script](../scripts/bootstrap.sh) for both clusters |
| Delivery | Jenkins builds, checks and releases. Argo CD deploys from Git |
| Secrets | AWS Parameter Store. The bootstrap script creates the Kubernetes secrets |
| Monitoring | Prometheus and Alertmanager in each cluster, Grafana on the laptop, CloudWatch from outside |
| Data | Daily export to S3 and Databricks, which creates the business report |

## 2. Environments

| Property | DEV | PROD | ops |
| --- | --- | --- | --- |
| Location | VM on the laptop | AWS EC2, `us-east-1` | VM on the laptop |
| Size | 2 vCPU, 4 GB | `t3a.medium`: 2 vCPU, 4 GiB, disk 30 GB (gp3) | 2 vCPU, 4 GB, swap 2 GB |
| Address | `192.168.56.10` | Public address, new after every start | `192.168.56.20` |
| Runs | FlyNest, Argo CD, Argo Rollouts, KEDA, Prometheus | As DEV, and Fluent Bit, database backup, daily export | Jenkins, Grafana |
| Git branch | `main` | `release/prod` | None |
| Operating hours | While the laptop runs | 08:00 to 17:00 on working days | While the laptop runs |

DEV and PROD use the same Kubernetes version, base configuration and images. The differences are defined in
[deploy/overlays](../deploy/overlays/).

**Installed versions**

| Component | Version | Component | Version |
| --- | --- | --- | --- |
| k3s | v1.34.13+k3s1 | Jenkins | 2.580.2 LTS |
| Argo CD Core | v3.4.16 | Grafana | 13.3.0 |
| Argo Rollouts (chart) | 2.44.1 | Trivy | 0.77.0 |
| KEDA (chart) | 2.21.2 | Gitleaks | 8.28.0 |
| kube-prometheus-stack (chart) | 96.2.1 | Syft | 1.42.4 |
| Fluent Bit (chart) | 0.59.0 | Cosign | 3.0.5 |

## 3. Application

| Component | Technology | Port | Pods | Memory request / limit | Data |
| --- | --- | --- | --- | --- | --- |
| `web` | React, nginx | 8080 | 1 | 32 / 64 MiB | None |
| `auth-service` | Node.js | 8001 | 1 | 96 / 192 MiB | Database `auth`, Redis |
| `flight-service` | Python, FastAPI | 8002 | 1 to 3 | 128 / 256 MiB | Database `flights`, Redis |
| `booking-service` | Go | 8003 | 1 to 3 | 64 / 192 MiB | Database `bookings`, RabbitMQ |
| `hold-expiry` | Go (image of `booking-service`) | None | 1 | 32 / 96 MiB | Database `bookings`, RabbitMQ |
| `payment-service` | Node.js, simulated gateway | 8004 | 1 | 96 / 192 MiB | Database `payments` |
| `notification-service` | Python | 8005 | 1 to 3 | 96 / 192 MiB | Database `notifications`, RabbitMQ |
| `postgres` | PostgreSQL 16 | 5432 | 1 | 192 / 384 MiB | Volume 2 GiB |
| `rabbitmq` | RabbitMQ 3.13 | 5672 | 1 | 192 / 384 MiB | Volume 1 GiB |
| `redis` | Redis 7 | 6379 | 1 | 48 / 96 MiB | None (temporary data only) |
| `mailpit` | Mailpit 1.22.3 | 1025, 8025 | 1 | 32 / 96 MiB | None (test inbox) |

**Request path**

1. The customer opens the website over HTTPS. Traefik forwards every request to `web`.
2. `web` serves the pages, and forwards `/api/v1` to `auth-service`, `flight-service` or `booking-service`.
3. `booking-service` reserves the seats in `flight-service`, and requests the payment from `payment-service`.
4. `booking-service` publishes an event to RabbitMQ. `notification-service` receives it and sends the e-ticket.

**Design rules**

- Each service accesses only its own database, with its own database user.
- The services store no permanent data in memory. A pod can be replaced at any time.
- A seat hold is a database row that expires after 15 minutes. `hold-expiry` releases expired holds.
- Bookings and payments use idempotency keys, so that a repeated request does not create a second booking or charge.
- Failed messages are moved to a dead-letter queue.
- Every service provides health, readiness, version and metrics endpoints, and writes JSON logs.

## 4. Network and access

| Element | Configuration |
| --- | --- |
| VPC | `10.20.0.0/16` |
| Public subnet | `10.20.1.0/24` in `us-east-1a`, with an internet gateway |
| Inbound traffic | Ports 80 (redirected to HTTPS) and 443, only from the office address |
| Certificate | Self-signed, provided by Traefik |
| Administration | AWS Session Manager. There is no SSH port and no SSH key |
| Access to S3 | Gateway endpoint. The backup bucket accepts requests only through this endpoint and from the trainee's own user |
| Inside the cluster | All connections are blocked, except those permitted by 19 network policies in PROD (16 in DEV) |

There is no NAT gateway, Elastic IP or load balancer ([ADR-0004](adr/0004-network-without-nat.md)).

## 5. Identity, secrets and security

| Identity | Permissions |
| --- | --- |
| Server role | Read images, FlyNest secrets and backups; write logs and metrics; send alerts; use the two job roles |
| Backup role | Add database backups |
| Export role | Add raw data; read the Databricks token |
| Scheduler role | Start and stop the PROD server |
| Heartbeat role | Write the heartbeat metric and its log |
| User `flynest-ci` (Jenkins) | Push and read images |
| User `flynest-dev-pull` (DEV) | Read images |

**Secrets** are stored encrypted in Parameter Store and in the git-ignored folder `secrets/` on the workstation. They are not contained in
Git, images or Terraform state ([ADR-0008](adr/0008-secrets-and-teardown.md)).

**Security controls**

| Control | Implementation |
| --- | --- |
| Pods | The namespace enforces the Pod Security Standard `restricted`. No FlyNest pod runs as root |
| Images | Scanned with Trivy, signed with Cosign, and deployed by digest |
| Source code | Gitleaks scans every build for secrets |
| Databases | One user for each service. A separate read-only user for the export |

The [security review](reports/security-review.md) contains the tests and the accepted risks.

## 6. Delivery

**Build and release to DEV** ([Jenkinsfile](../Jenkinsfile)). Jenkins checks `main` every 2 minutes, and builds only the changed services.

| Step | Action | Condition for the next step |
| --- | --- | --- |
| 1 | Secret scan with Gitleaks | No secret found |
| 2 | Code checks and unit tests | All pass |
| 3 | Image build | Successful |
| 4 | Image scan with Trivy | No critical vulnerability ([ADR-0012](adr/0012-trivy-gate.md)) |
| 5 | Software bill of materials with Syft | Created |
| 6 | Push to ECR and signature | Signature verified |
| 7 | New digest in the DEV overlay | Argo CD reports the release as healthy |
| 8 | Smoke test on DEV | Complete booking journey passed |

**Release to PROD** ([Jenkinsfile.promote](../Jenkinsfile.promote)). The job is started and approved by a person.

1. The job checks that DEV runs the newest `main`, that all applications are healthy, that the images are signed, and that the smoke test
   passes.
2. After the approval, the job copies the digests from DEV to PROD and moves the branch `release/prod`.
3. Argo CD deploys the branch. PROD runs the same images as DEV; they are not built again.

**Canary release**

| Service | Procedure |
| --- | --- |
| `booking-service`, `flight-service` | The new version runs beside the old one. After 90 seconds, its error rate (below 2%) and 95th-percentile response time (below 0.5 seconds) are measured four times. One failed measurement removes the new version automatically |
| `web` | The new version runs beside the old one for 2 minutes. The release can be stopped manually |
| Other services | Rolling update |

**Rollback.** The release job restores the images of an earlier release with `ACTION` = `rollback`. Bookings and seats are not affected,
because they are stored in the database. Database changes must be compatible with the previous version, because they are not reversed
automatically.

## 7. Scaling

| Service | Metric | Pods |
| --- | --- | --- |
| `flight-service`, `booking-service` | CPU above 70% of the request | 1 to 3 |
| `notification-service` | 10 waiting emails for each pod (KEDA) | 1 to 3 |

Pods are removed after 3 minutes with low load. With 50 simultaneous customers, no request failed, and 95% of the searches were answered in less than
89 ms ([load test](reports/load-test.md)).

## 8. Monitoring and alerting

| Function | Implementation |
| --- | --- |
| Metrics | Prometheus in each cluster. PROD keeps 7 days |
| Dashboards | Grafana on the ops VM. PROD is read through a Session Manager tunnel |
| Logs | Fluent Bit sends the service logs of PROD to CloudWatch Logs, which keeps them for 7 days |
| Alerts | 11 alert rules and a permanent heartbeat rule in [monitoring.yaml](../deploy/monitoring/monitoring.yaml). PROD sends emails through SNS |
| External monitoring | Six CloudWatch alarms: server status, CPU, additional CPU cost, memory, disk and heartbeat |

**Service levels**, measured from 09:00 to 17:00 on working days ([definition](slo.md)):

| Service level | Target |
| --- | --- |
| Booking requests without a server error | 99.5% |
| Flight searches answered within 0.25 seconds | 95% |

The response to each alert is defined in [Runbook 7](06-runbook.md#7-alert-response).

## 9. Data flow

![Daily data flow](architecture/data-flow.png)

**Source:** [data-flow.drawio](architecture/data-flow.drawio)

1. At 16:30, the job `daily-export` reads the bookings, payments and flights that changed on this day.
2. It stores the files and a manifest in S3, uploads the same files to Databricks, and starts the Databricks job.
3. **Bronze** stores the rows as received.
4. **Silver** checks the data, keeps one row for each ID, replaces the email address with a hash, and removes the card data.
5. **Gold** calculates sales, rates and seat occupancy. The dashboard reads only gold.

A failed check stops the job before silver is changed, and sends an email with the day, step and reason. A day can be processed again
without duplicates ([ADR-0018](adr/0018-databricks-medallion.md)).

## 10. Backup and recovery

| Property | Value |
| --- | --- |
| Backup | One file for each of the five databases, at 08:40, 12:40 and 16:40, in S3 for 7 days |
| Recovery time, one database | 9 min 17 s (target: under 30 minutes) |
| Recovery time, whole server | 26 min 27 s (target: under 30 minutes) |
| Possible data loss | Up to about 4 hours |

The procedure and the test results are in the [Recovery Plan and Test Report](07-recovery.md).

## 11. Naming and tags

- **Resource names:** `trainee-30259-flynest-<type>-<role>`, for example `trainee-30259-flynest-s3-data-raw`.
- **Tags on every resource:** `Name`, `Owner`, `Project`, `Environment` and `CostCenter`.
- **Secrets:** below `/trainee-30259/flynest/`.

## 12. Tool selection

| Area | Tool | Alternatives | Reason | Record |
| --- | --- | --- | --- | --- |
| Kubernetes | k3s | kubeadm, EKS, MicroK8s, kind | Certified Kubernetes for one small server. EKS is not permitted | [0002](adr/0002-k3s.md) |
| Infrastructure | Terraform | CloudFormation, AWS CLI scripts | Changes are displayed before they are applied | [0003](adr/0003-terraform-remote-state.md) |
| Laptop VMs | Vagrant, VirtualBox | Manual VMs, kind, k3d | VMs are defined as code | [0005](adr/0005-vagrant-dev.md) |
| Deployment | Argo CD Core | `kubectl` from Jenkins, Flux CD, full Argo CD | Git is the only source of the configuration. Jenkins cannot change a cluster | [0006](adr/0006-gitops-argocd.md) |
| Configuration | Kustomize, Helm for third-party tools | Helm for all | Small differences between DEV and PROD in plain YAML | [0006](adr/0006-gitops-argocd.md) |
| CI | Jenkins on the laptop | Jenkins on the server, GitHub Actions | No load on PROD | [0019](adr/0019-jenkins-ops-vm.md) |
| Release | Argo Rollouts | Rolling update, blue-green | Automatic removal of a faulty version | [0014](adr/0014-canary-argo-rollouts.md) |
| Messages | RabbitMQ | Redis Streams, HTTP, Kafka | Reliable delivery with low memory usage | [0009](adr/0009-rabbitmq.md) |
| Database | One PostgreSQL, one database per service | One instance per service, RDS | Separate data with low memory usage. RDS is not permitted | [0010](adr/0010-one-postgresql.md) |
| Secrets | Parameter Store, bootstrap script | Secrets Manager, External Secrets Operator | Free, and no additional component on the server | [0008](adr/0008-secrets-and-teardown.md) |
| Server access | Session Manager | SSH | No open port and no key | [0007](adr/0007-session-manager.md) |
| Monitoring | Prometheus, Alertmanager, Grafana | CloudWatch only, hosted service | Detailed metrics without cost and without an open port | [0015](adr/0015-monitoring.md) |
| Logs | Fluent Bit, CloudWatch Logs | Loki, Elasticsearch | No storage on the server | [0015](adr/0015-monitoring.md) |
| Image scan | Trivy | Grype, Snyk | One free tool for images and dependencies | [0012](adr/0012-trivy-gate.md) |
| Image signature | Cosign | Notary v2 | Simple verification with a public key | [0013](adr/0013-cosign-signing.md) |
| Autoscaling | HPA, KEDA | HPA only | Scaling by the number of waiting emails | [0022](adr/0022-autoscaling.md) |
| Data platform | Databricks Free Edition | Report on the server, manual notebooks | Pipeline and dashboard as code, without load on the server | [0018](adr/0018-databricks-medallion.md) |

## 13. Changes from the design (version 1.1)

| Design | As built | Reason |
| --- | --- | --- |
| External Secrets Operator | Bootstrap script reads Parameter Store | Less memory on the server ([ADR-0008](adr/0008-secrets-and-teardown.md)) |
| Nightly disk snapshot | Database backups only | Trainees cannot create snapshots ([ADR-0017](adr/0017-backup-strategy.md)) |
| cert-manager | Certificate of Traefik | No domain name, and one component less |
| PROD follows `main` | PROD follows `release/prod` | Every change requires an approval ([ADR-0021](adr/0021-release-branch.md)) |
| Role for Jenkins with one-hour access | Dedicated IAM user that can only push and read images | Permissions of the academy's account ([ADR-0019](adr/0019-jenkins-ops-vm.md)) |
| Website open to the internet | Office address only | No access from outside is required yet ([ADR-0004](adr/0004-network-without-nat.md)) |

## 14. Limitations and future architecture

PROD runs on one server. Its failure interrupts the service until the server is rebuilt. The
[Production Hardening Roadmap](reports/production-hardening-roadmap.md) describes the target architecture without single points of failure:

![Target architecture](architecture/architecture-future-ha.png)

**Source:** [architecture-future-ha.drawio](architecture/architecture-future-ha.drawio)

**Known limitations**

- Booking is unavailable for about 30 seconds when RabbitMQ restarts (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)).
- The certificate is self-signed.
- Up to about 4 hours of changes can be lost when the server's disk is lost.

## Revision history

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 4 Dec 2026 | Sujoy (trainee 30259) | First issue, for approval at Checkpoint 1 |
| 1.1 | 7 Dec 2026 | Sujoy (trainee 30259) | Promotion of one build from DEV to PROD; rollback without loss of bookings and seats |
| 2.0 | 23 Dec 2026 | Sujoy (trainee 30259) | As-built version with final components, versions, diagrams and changes from the design |
