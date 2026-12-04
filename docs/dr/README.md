# Decision Records (DRs)

> One file per decision: `NNN-short-title.md`, written from `template.md`.
> **Proposed** = written, not yet proven. **Accepted** = has at least one evidence link from the real system.
> All records must be complete by **Checkpoint 4 (Thu 2026-12-24)**, ticket T4.4.3.
> Planned list below. Check it matches the numbering in the Plan document before writing the files.

| DR | Decision | Written in ticket | Status |
|---|---|---|---|
| [001](001-own-application.md) | Build our own application (FlyNest, Flight Booking) | T1.1.1 | Proposed |
| [002](002-k3s.md) | k3s as the Kubernetes distribution (DEV and PROD) | T1.4.1 | Proposed |
| [003](003-terraform-remote-state.md) | Terraform with S3 remote state and native locking | T1.4.1 → T2.1.1 | Proposed |
| 004 | Network without NAT gateway or Elastic IP | T2.1.1 | Planned |
| [005](005-vagrant-dev.md) | DEV as Vagrant multi-machine (dev 4 GB, ops 4 GB) | T1.4.1 → T2.2.2 | Proposed |
| [006](006-gitops-argocd.md) | GitOps with Argo CD Core (app-of-apps) and Kustomize | T1.4.1 → T2.3.3 | Proposed |
| 007 | Session Manager instead of SSH | T2.1.3 | Planned |
| [008](008-secrets-and-teardown.md) | Where we keep secrets, and how one command deletes everything | T1.4.1 → T2.3.3 | Proposed |
| [009](009-rabbitmq.md) | RabbitMQ for booking events and email | T1.4.1 | Proposed |
| [010](010-one-postgresql.md) | One PostgreSQL instance, one database per service | T1.4.1 | Proposed |
| 011 | Images tagged by commit, promoted by digest | T2.3.2 | Planned |
| 012 | Trivy gate rules and exceptions | T3.1.1 | Planned |
| 013 | Image signing with Cosign | T3.1.1 | Planned |
| 014 | Canary releases with Argo Rollouts | T3.1.4 | Planned |
| [015](015-monitoring.md) | How we monitor DEV and PROD (each cluster monitors itself; one Grafana on ops; CloudWatch from outside) | T1.4.1 → T3.2.1 | Proposed |
| 016 | Daily export by `updated_at` to S3, then Databricks | T3.3.1 | Planned |
| 017 | Backup strategy (pg_dump every 4 h + EBS snapshots) | T4.1.1 | Planned |
| 018 | Databricks medallion pipeline with Asset Bundles | T4.3.3 | Planned |
| [019](019-jenkins-ops-vm.md) | Jenkins on the laptop ops VM | T1.4.1 → T2.3.2 | Proposed |
| 020 | ~~Metrics federation over port 9443 with mutual TLS~~ | — | Dropped: replaced by DR-015 |
