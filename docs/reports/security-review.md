# Security review: who and what can reach FlyNest in PROD (T4.2.1)

> Version 1.0, 23 Dec 2026. Ticket [T4.2.1 #660058](https://redmine.bjitgroup.com/issues/660058). How to test and change
> the rules: [Runbook 14](../06-runbook.md). Outputs of every test are attached to the ticket.

**Result in short.** Only the office can open the website, and only two ports are open. Inside the cluster every
connection is blocked unless it is written down. No FlyNest pod may run as root. Each service can open only its own
database, and each AWS role can do only its own job. The review found six gaps, all closed on 22 and 23 December. Seven
risks remain; they are listed below with the reason we accept them.

## 1. What we checked

| Area | Rule | Test in PROD on 23 Dec | Result |
| --- | --- | --- | --- |
| Internet to server | Only ports 80 and 443, only from the office | Security group shows `103.197.206.34/32` on both; the phone on mobile data times out (22 Dec); the smoke test passes in the office | OK |
| Administration | Session Manager only: no SSH port, no SSH key ([ADR-0007](../adr/0007-session-manager.md)) | No port 22 in the security group | OK |
| Dashboards | Argo CD, Prometheus, RabbitMQ and Mailpit are never public | The only public entry is the `web` service. Prometheus listens on port 30090 of the server, which the security group closes | OK |
| Pod to pod | Blocked unless allowed: 19 network policies | `web` to PostgreSQL is refused; `notification-service` to PostgreSQL connects; the smoke test covers the rest | OK |
| Pod rights | Namespace enforces the Pod Security Standard `restricted` | A pod without security settings is refused (`violates PodSecurity "restricted:latest"`) | OK |
| Cluster API | No FlyNest pod gets a Kubernetes token | `automountServiceAccountToken: false` in every workload of `deploy/base` and the PROD overlay | OK |
| Databases | One user per service, for its own database only | `flight_user` on `bookings`: `permission denied for database` | OK |
| Daily export | Read-only user, only the exported tables | `export_reader` counts bookings, and is refused on `passengers` | OK |
| S3 | No public access; the backup bucket answers only through our private endpoint, except to my own user | Endpoint `available`; backup and image pulls work through it | OK |
| Secrets in Git | None, in the whole history | `gitleaks git`: 104 commits, no leaks found | OK |
| Images | Built by our pipeline, scanned and signed; pods pull by digest | Checked by every PROD release ([ADR-0012](../adr/0012-trivy-gate.md), [ADR-0013](../adr/0013-cosign-signing.md)) | OK |
| Changes to PROD | Only after an approval ([ADR-0021](../adr/0021-release-branch.md)) | The network policies waited in DEV overnight and reached PROD after approval #8 | OK |

## 2. AWS roles and users

All of them are written in `infra/terraform/prod`, and carry the academy's permission boundary where one is required.

| Role or user | May do | May not do |
| --- | --- | --- |
| Server (`role-ec2`) | Pull our images, read FlyNest's secrets, read `pg/` and `tools/` in the backup bucket, write our logs and metrics, send alerts, switch into the two job roles | Write to any bucket. Read a Databricks token: explicit deny, tested |
| Backup job (`role-backup`) | Add files under `pg/` | Read or delete a backup |
| Daily export (`role-export`) | Add raw files; read one Databricks token | Read any other secret or bucket |
| Scheduler (`role-scheduler`) | Start and stop this one server | Anything else |
| Heartbeat (`role-heartbeat`) | Write one metric namespace and its own log | Anything else |
| Jenkins (`flynest-ci`) | Push and read our images | Reach the server, the cluster or the secrets |
| DEV (`flynest-dev-pull`) | Pull our images | Push |

A few AWS actions accept only `*` as their resource (the ECR login, `PutMetricData`, three `ec2:Describe` calls). They give
no access to data; the metrics are limited to our own namespace.

## 3. What the review found, and what we changed

| Found | Why it mattered | Change |
| --- | --- | --- |
| The website was open to the whole internet | Nobody outside the office needs it yet, and the test site takes card-like data | Office address only |
| Every pod could reach every other pod | One broken service could try the database, or take the server's AWS role from the metadata address | Default-deny policies; only the backup and the export reach the metadata address |
| RabbitMQ, Mailpit and the jobs had no non-root rule | A break-out from a root container is far more dangerous | Non-root settings everywhere, and Kubernetes now enforces them |
| The daily export used the services' own database users, which can write | A mistake in the export could change bookings | Its own read-only user |
| The server could read a second, older copy of the Databricks token | It never needs it | Added to the explicit deny |
| After a restore, other services' users could connect to the restored database | The restore steps missed one `REVOKE` ([restore test](restore-test.md)) | Closed on 22 Dec; added to the Runbook and to `restore-all.sh` |

## 4. Risks we accept

| Risk | Why we accept it now | When it must change |
| --- | --- | --- |
| The certificate is self-signed | There is no domain name, and the address changes every day | Before real customers |
| One office address is the only network rule for visitors | Everyone in the office can open the test site; it holds only test data | Before real customers: open 443, add a web firewall |
| AWS cannot tell pods apart on k3s | Pods outside the `flynest` namespace (Argo CD, monitoring) can still ask for the server's role. They run official images and are reachable only inside the cluster | On EKS, with one role per pod |
| Kubernetes stores its secrets unencrypted in its own database | The disk is encrypted, and only an administrator reaches the server | Production: encrypt them with a KMS key |
| `react-router` has a known High finding | The fix is a new major version of the library, too large a change right before the freeze | First update after the freeze |
| `release/prod` is not protected on GitHub | One person works in this repository | When a second person can push |
| Refusal of the server's own role from outside the VPC was not tried live | It would mean copying the server's credentials to the laptop. The bucket policy and the endpoint are in place, and all our own traffic passes | An auditor asks for it |
