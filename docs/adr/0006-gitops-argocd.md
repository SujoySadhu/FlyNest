# ADR-0006: GitOps with Argo CD Core (app-of-apps) and Kustomize

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-10 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in [T2.3.3 #660035](https://redmine.bjitgroup.com/issues/660035) |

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
- Jenkins only builds and records the new image version in Git; Argo CD deploys it. Jenkins can never change a cluster. In DEV only, it gets a **read-only** view, to wait for Argo CD and check the running digests (T3.1.2); PROD gives it nothing.

## How it is built (T2.3.3)
- `deploy/base`: plain Kustomize YAML for the whole app. Argo CD sync waves set the order:
  data stores (wave 0), database migrations as sync hooks (wave 1), the services (wave 2),
  web and the Ingress (wave 3), then the flight seed after a successful sync (PostSync hook).
- `deploy/overlays/dev` and `prod`: the image digests (the same in both, ADR-0011); PROD serves HTTPS only.
- `deploy/argocd/<env>`: the apps the root app creates (app-of-apps). **DEV** syncs by itself, with self-heal.
  **PROD** has no automatic sync: a person starts each release, and Argo CD records who.
- `scripts/bootstrap.sh` creates the root app, the repository credentials and the Argo CD project.
- Images are pulled from ECR by the kubelet's `ecr-credential-provider` plugin: on PROD with the server's role,
  on DEV with a pull-only IAM user. No registry password is stored in the cluster.
- Until the canary step (ADR-0014), a new release is a commit that changes the digests in the overlays.
- **DEV release (T3.1.2):** after a green build of `main`, Jenkins writes the new digests into
  `deploy/overlays/dev` with `kustomize edit set image` and pushes that one commit
  (`scripts/ci-deploy-dev.sh`). Argo CD deploys it; Jenkins waits until the app is Synced and Healthy
  on that commit, checks each deployment runs the new digest, then runs the smoke test against DEV.
  Its DEV access is a read-only service account (`infra/k8s/jenkins-dev-reader.yaml`, made by `bootstrap.sh` step 10).

## Things we learned
- **Argo CD Core has no "default" project.** The API server normally creates it, and Core has none.
  `bootstrap.sh` now creates it, limited to this repository and this cluster, with no cluster-wide objects.
- **Starting a PROD sync without a UI:** write a sync operation into the app
  (`kubectl patch application flynest ... '{"operation":{"initiatedBy":{"username":"sujoy"},"sync":{"revision":"main"}}}'`).
  This is what the UI's Sync button does.

## Consequences
**Benefits**
- Promotion to PROD is a Git commit a person approves.
- The same image moves from DEV to PROD.
- Rollback is a `git revert`.

**Risks we accept**
- No always-on UI: it is started locally when needed (checkpoints, debugging).
- No Argo CD notifications: alerts come from Prometheus and Alertmanager instead.
- Jenkins needs write access to the Git repository to record new image versions. It uses a separate deploy key (`github-push-key`) limited to this one repository; it checks out with the read-only one.
- Jenkins' DEV release commits go straight to `main`, without a pull request. They change only the DEV digests, and only after every gate passed; PROD still changes only through a reviewed pull request.
- Rollback without downtime also needs canary releases (ADR-0014, planned).

**Revisit if**
- More people need access with their own logins and permissions. Then switch to the full install (option A).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Argo CD Core `v3.4.16` installed by `scripts/bootstrap.sh`; 4 pods Running in PROD, [Redmine #660030](https://redmine.bjitgroup.com/issues/660030) | The GitOps engine runs on PROD | Done |
| `kubectl get applications -n argocd`: `root` and `flynest` Synced and Healthy, in DEV and in PROD, [Redmine #660035](https://redmine.bjitgroup.com/issues/660035) | DEV and PROD match Git | Done |
| PROD release started by hand (`initiatedBy: sujoy`); DEV synced by itself after each merge | Promotion to PROD needs a person; DEV follows `main` | Done |
| Smoke test `Booking journey passed` against DEV and PROD | The deployed app works end to end | Done |
| `kubectl top nodes` in PROD: 2,194 MiB (57 %) with the whole app and Argo CD Core | The memory budget (under 3.2 GB) holds | Done |
| The Git commit that promoted a new image to PROD | Releases go through Git | Planned (first new release) |
