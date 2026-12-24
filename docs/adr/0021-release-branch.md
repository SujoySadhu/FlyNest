# ADR-0021: PROD follows a release branch that only the promotion job moves

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-22 | [T4.2.3 #664309](https://redmine.bjitgroup.com/issues/664309) |

## Context
- *"A change to one service reaches PROD without manual steps except our approval: tested, security-checked, and the same build that passed DEV. A bad release can be rolled back without downtime"* (*Project Handbook, §4, need 4*).
- Until now PROD's Argo CD followed `main`. Images went through the approval ([ADR-0011](0011-image-tags.md)), but a change to `deploy/base`, an alert rule or a CronJob reached PROD as soon as it was merged, without DEV and without approval ([ADR-0014](0014-canary-argo-rollouts.md)). The Checkpoint 3 review asked for this gap to be closed (point 3.2).
- Week 4 adds network policies and autoscaling. Both are configuration, and both can stop the shop when they are wrong.
- Jenkins must still have no access to the PROD cluster ([ADR-0006](0006-gitops-argocd.md)).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** PROD follows a branch `release/prod`; only the promotion job moves it, after the approval | Everything in Git is approved together, images and configuration; the branch always shows what PROD runs; Argo CD needs only another branch name | A second branch to understand; a rollback needs one extra commit on `main` |
| **B.** PROD follows a fixed commit written in `deploy/argocd/prod/flynest.yaml`, changed by the job | No second branch | The root app that reads this file must itself follow something: `main` again, so the gap stays for everything in `deploy/argocd/prod` |
| **C.** Git tags (`prod-1`, `prod-2`, …) and Argo CD follows the newest | A name for every release | Any pushed tag is released at once; ordering rules are easy to get wrong |
| **D.** Keep `main`, and turn off automatic sync in PROD | Nothing new in Git | A person must start each sync on the server: a second manual step, which need 4 does not allow; hand-made changes are no longer put back |

## Decision
**Option A is selected: PROD's `root`, `flynest` and `flynest-monitoring` apps follow the branch `release/prod`. Only the job `flynest-promote-prod` moves it, after a manual approval.**

How a **release** works ([ci-promote-prod.sh](../../scripts/ci-promote-prod.sh), [Jenkinsfile.promote](../../Jenkinsfile.promote)):
1. The candidate is the newest `main`. Every Argo CD app in DEV must be Synced and Healthy on exactly that commit, DEV must run each new image, each new image must carry the FlyNest signature, and the DEV smoke test must pass.
2. Jenkins stops and shows the waiting commits, the files under `deploy/` that change in PROD, and each image, old and new. Only `admin` can approve.
3. After the approval the job checks that `main` has not moved, writes DEV's digests into `deploy/overlays/prod`, and makes one commit that names the approver and the build (also when no image changed). `main` and `release/prod` move to that commit in one push: both or neither.
4. Argo CD in PROD deploys `release/prod`.

How a **rollback** works (`ACTION` = `rollback`):
1. The job finds the images PROD ran before the last image change, and checks that they are still in ECR.
2. After the approval it puts them back in a commit made on `release/prod` itself. So no waiting change of `main` comes along, and DEV does not have to be healthy.
3. It then records that commit on `main` with a merge, so `release/prod` can move forward again.

Why:
- One approval now covers everything Argo CD deploys in PROD, and `git log release/prod` is the list of what PROD ran.
- The branch only ever moves forward and is never force-pushed, so its history cannot be rewritten by the job.
- The apps installed from official charts (monitoring, logging, Argo Rollouts) are covered too: their settings are in `deploy/argocd/prod`, which the root app reads from `release/prod`.

## Consequences
**Benefits**
- A merge to `main` can no longer change PROD. It reaches DEV, and waits.
- The approver sees configuration changes before they reach PROD.
- A rollback no longer needs a pull request.

**Accepted risks**
- **Terraform is not covered.** AWS changes are applied by hand from the laptop after reading `terraform plan`.
- **A rollback puts back images only.** A wrong configuration is undone with a normal release: revert it on `main`, let DEV deploy it, promote.
- **After a rollback, DEV still runs the bad image,** and the next release offers it again. Fix or revert it on `main` first; the approval screen shows the digests.
- `release/prod` is not protected on GitHub (not checked yet whether the GitHub plan allows it), so a person with write access could still push to it. The rule is in the Runbook (4.1): only the job moves it.
- If something is merged between the check and the approval, the job stops and must be run again.

**Revisit if**
- More people can push to the repository: then protect the branch on GitHub.
- More than one version must run in PROD at the same time.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Ten cases against a throwaway Git server with a simulated DEV, 22 Dec: releases with and without images, refusals (DEV behind, DEV Degraded, unsigned image, `main` moved during the approval), a rollback with DEV broken, and a release after it | The job's logic is right, and it refuses unsafe releases | Done |
| A harmless change merged to `main`: in DEV, not in PROD; after the approval, in PROD | The approval gates configuration | Done: the network policies were in DEV on 22 Dec while PROD had none, and reached PROD after approval #8 on 23 Dec ([#664309](https://redmine.bjitgroup.com/issues/664309)) |
| `kubectl get applications` in PROD: `root`, `flynest`, `flynest-monitoring` on `release/prod` | PROD no longer follows `main` | Done, also on the server that was built new on 23 Dec |
| `ACTION` = `rollback` in PROD, 24 Dec: `booking-service` returned to its previous image in 4 min 55 s, and `main` recorded it ([rollback rehearsal](../reports/rollback-rehearsal.md#rollback-with-the-jenkins-job-24-dec-2026)) | The rollback works in PROD | Done |
