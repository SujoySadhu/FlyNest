# Architecture Decision Records (ADRs)

> One file per decision: `NNNN-short-title.md`, written from `template.md`.
> **Proposed** = written, not yet proven. **Accepted** = has at least one evidence link from the real system.
> All records must be complete by **Checkpoint 4 (Thu 2026-12-24)**, ticket T4.4.3.
> Planned list below. Check it matches the numbering in the Plan document before writing the files.
> Numbers are never reused: **0020 was dropped**, and the next new record is **0023**.

| ADR | Decision | Written in ticket | Status |
|---|---|---|---|
| [0001](0001-own-application.md) | Build our own application (FlyNest, Flight Booking) | T1.1.1 | Proposed |
| [0002](0002-k3s.md) | k3s as the Kubernetes distribution (DEV and PROD) | T1.4.1 → T2.2.1 | Accepted |
| [0003](0003-terraform-remote-state.md) | Terraform with S3 remote state and native locking | T1.4.1 → T2.1.1 | Accepted |
| [0004](0004-network-without-nat.md) | Network without NAT gateway or Elastic IP | T2.1.1 | Accepted |
| [0005](0005-vagrant-dev.md) | DEV as Vagrant multi-machine (dev 4 GB, ops 4 GB) | T1.4.1 → T2.2.2 | Accepted |
| [0006](0006-gitops-argocd.md) | GitOps with Argo CD Core (app-of-apps) and Kustomize | T1.4.1 → T2.3.3 | Accepted |
| [0007](0007-session-manager.md) | Session Manager instead of SSH | T2.1.3 | Accepted |
| [0008](0008-secrets-and-teardown.md) | Where we keep secrets, and how one command deletes everything | T1.4.1 → T2.3.3 | Accepted |
| [0009](0009-rabbitmq.md) | RabbitMQ for booking events and email | T1.4.1 | Proposed |
| [0010](0010-one-postgresql.md) | One PostgreSQL instance, one database per service | T1.4.1 | Proposed |
| [0011](0011-image-tags.md) | Images tagged by commit, promoted by digest | T2.3.2 | Accepted |
| [0012](0012-trivy-gate.md) | Trivy gate rules and exceptions | T3.1.1 | Accepted |
| [0013](0013-cosign-signing.md) | Image signing with Cosign | T3.1.1 | Accepted |
| [0014](0014-canary-argo-rollouts.md) | Canary releases with Argo Rollouts | T3.1.4 | Accepted |
| [0015](0015-monitoring.md) | How we monitor DEV and PROD (each cluster monitors itself; one Grafana on ops; CloudWatch from outside) | T1.4.1 → T3.2.1 | Accepted |
| [0016](0016-daily-export.md) | Daily export by `updated_at` to S3, then Databricks (its own IAM role) | T3.3.1 | Accepted |
| [0017](0017-backup-strategy.md) | Database backups with pg_dump to S3 (its own IAM role); no disk snapshots, as trainees may not create them | T4.1.1 → T4.1.2 | Accepted |
| [0018](0018-databricks-medallion.md) | Business data in Databricks: bronze, silver and gold as an Asset Bundle | T4.3.1 → T4.3.3 | Accepted |
| [0019](0019-jenkins-ops-vm.md) | Jenkins on the laptop ops VM | T1.4.1 → T2.3.2 | Accepted |
| 0020 | ~~Metrics federation over port 9443 with mutual TLS~~ | — | Dropped: replaced by ADR-0015 |
| [0021](0021-release-branch.md) | PROD follows a release branch that only the promotion job moves | T4.2.3 (review point 3.2) | Accepted |
| [0022](0022-autoscaling.md) | Autoscaling by CPU with HPA, and by queue length with KEDA | T4.2.2 | Accepted |
