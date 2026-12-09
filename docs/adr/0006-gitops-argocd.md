# ADR-0006: GitOps with Argo CD Core (app-of-apps) and Kustomize

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-03 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in T2.3.3 |

## Context
- *"A change to one service reaches PROD without manual steps except our approval: tested, security-checked, and the same build that passed DEV. A bad release can be rolled back without downtime"* (*Project Handbook, §4, need 4*).
- DEV and PROD differ only in a few values: replicas, resources and the image version.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Argo CD full install; app-of-apps; Kustomize overlays | Cluster always matches Git; rollback is a Git revert; no cluster credentials in CI; always-on web UI | About 0.5 GB per cluster; API server, login service and UI are extra parts to run and secure |
| **A2.** **Argo CD Core** (headless); app-of-apps; Kustomize overlays | Same GitOps engine as A, with fewer parts and less memory; no API server or UI exposed; access through Kubernetes permissions only; UI on demand with `argocd admin dashboard` | No always-on UI, no Argo CD user accounts or notifications |
| **B.** Jenkins pushes with `kubectl` or Helm | Simple, no extra component | Jenkins needs cluster admin rights; drift goes unnoticed; PROD must be reachable from the laptop |
| **C.** Flux CD | Lighter than Argo CD | No built-in UI to show at checkpoints |
| **D.** Our own Helm chart for each service, instead of Kustomize | Powerful templating; versioned packages | Templates hide the real YAML; more to write and debug than the few DEV/PROD differences need |

## Decision
**We chose A2: Argo CD Core, with app-of-apps and Kustomize overlays, in both DEV and PROD.**

Why:
- Git is the single source of truth for what runs.
- Core gives the full GitOps engine with less memory, and nothing extra to expose or secure on a 4 GiB server.
- The same install in DEV and PROD keeps them identical.
- The web UI is still available when needed: `argocd admin dashboard` runs it locally on the laptop, through the existing cluster access.

Kustomize and Helm, each where it fits:
- **Our own six services: Kustomize.** One plain-YAML base plus small DEV and PROD overlays. It is built into `kubectl`, and Jenkins updates the image with one command (`kustomize edit set image`).
- **Third-party tools** (monitoring stack, Argo Rollouts, External Secrets Operator): their **official Helm charts**, installed by Argo CD with our values files in Git. We use the charts their makers maintain instead of copying their YAML.
- Jenkins only builds and records the new image version in Git; Argo CD deploys it. Cluster credentials never enter CI.

## Consequences
**Benefits**
- Promotion to PROD is a Git commit a person approves.
- The same image moves from DEV to PROD.
- Rollback is a `git revert`.

**Risks we accept**
- No always-on UI: it is started locally when needed (checkpoints, debugging).
- No Argo CD notifications: alerts come from Prometheus and Alertmanager instead.
- Jenkins needs write access to the Git repository to record new image versions. It uses a deploy key limited to this one repository.
- Rollback without downtime also needs canary releases (ADR-0014, planned).

**Revisit if**
- More people need access with their own logins and permissions. Then switch to the full install (option A).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Argo CD Core `v3.4.16` installed by `scripts/bootstrap.sh`; 4 pods Running in PROD, [Redmine #660030](https://redmine.bjitgroup.com/issues/660030) | The GitOps engine runs on PROD | Done |
| `argocd app list --core` and the local dashboard showing all apps Synced and Healthy | DEV and PROD match Git | Planned (T2.3.3) |
| `kubectl top pods -n argocd` in PROD | Argo CD Core's memory use | Planned (T2.3.3) |
| The Git commit that promoted an image to PROD | Releases go through Git | Planned (T2.3.3) |
