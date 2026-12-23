# ADR-0019: Jenkins on the laptop ops VM

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-10 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in [T2.3.2 #660034](https://redmine.bjitgroup.com/issues/660034) |

## Context
- Releases must be *"tested, security-checked, and the same build that passed DEV"* (*Project Handbook, §4, need 4*).
- PROD is a single 4 GiB server that also runs the whole application (*AWS Guideline, §2*).
- Jenkins was taught in the training. The repository is private on GitHub.
- Roles and users created by a trainee must carry the trainee permissions boundary (*AWS Guideline, §4*).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Jenkins on the laptop's `ops` VM (4 GB), configured as code, checking Git every 2 minutes | No AWS cost; PROD memory stays with the app; taught in training | Only works while the laptop is on; needs AWS access to push images |
| **B.** Jenkins on the PROD server | Always on | Takes 1–2 GB from the application; builds compete with customers |
| **C.** GitHub Actions | No server to run | Not the taught tool; pushing to AWS needs a role that may exceed the permissions |

## Decision
**Option A is selected: Jenkins on the `ops` VM, configured as code.**

Why:
- PROD's memory stays for the application, at no extra cost.
- It uses the tool taught in the training.

How it is built (all in Git except the secrets):
- [`infra/jenkins/Dockerfile`](../../infra/jenkins/Dockerfile): Jenkins LTS 2.580.2 pinned by digest, plus the Docker CLI, BuildKit and the AWS CLI. [`plugins.txt`](../../infra/jenkins/plugins.txt) pins every plugin version.
- [`infra/jenkins/jenkins.yaml`](../../infra/jenkins/jenkins.yaml) (Configuration as Code): one executor, admin login only, the two credentials and the `flynest-build` job. No setup wizard; changes made in the web page are lost on rebuild.
- [`Jenkinsfile`](../../Jenkinsfile) and [`scripts/ci-build-push.sh`](../../scripts/ci-build-push.sh): find the services changed since the last successful build; for each, `docker build --no-cache`, a Trivy scan that stops the build on any Critical, push to ECR tagged with the short commit, print the digest ([ADR-0011](0011-image-tags.md)).
- AWS access: a dedicated IAM user `trainee-30259-flynest-ci` (Terraform, [`ci.tf`](../../infra/terraform/prod/ci.tf)) with the boundary and a policy that can only push to the FlyNest ECR repositories. This replaces the earlier plan of a role reached with the trainee's own key: the trainee IAM policies allow such a user (Q-03), and it needs no personal key.
- GitHub access: a read-only deploy key for this repository only.
- Secrets (access key, deploy key, admin password) are files in the git-ignored `secrets/jenkins` folder, mounted read-only at `/run/secrets`. The ECR login lives in a temporary folder deleted at the end of each build.

## Consequences
**Benefits**
- No cluster credentials in Jenkins: Argo CD deploys ([ADR-0006](0006-gitops-argocd.md)).
- Jenkins rebuilt from code has the same job and credentials (shown on 10 Dec: the old Jenkins data was deleted and the new one configured itself).

**Accepted risks**
- CI is down when the laptop is off. Acceptable, because development happens on the same laptop.
- Jenkins uses the ops VM's Docker socket, which is the same as root on that VM. Acceptable: `ops` is a VM on the laptop used only for CI, not reachable from the internet.
- The CI access key does not expire. It can only push images; it is rotated with the steps in the [Runbook, section 5.5](../06-runbook.md#55-rotate-the-aws-key-of-jenkins) and deleted at handover with everything else.

**Revisit if**
- Two changes waiting in the queue regularly slow work down (one executor).
- Jenkins is killed for lack of memory on `ops`.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Build #2: started by polling after the merge, every stage green, 7 images built, scanned and pushed in 10 min, [Redmine #660034](https://redmine.bjitgroup.com/issues/660034) | The pipeline works | Done |
| `aws ecr describe-images`: each of the 7 repositories has tag `6736c73` with the digest printed in the build log | Images are delivered and traceable | Done |
| Fresh Jenkins (data volume deleted) logs `createOrUpdateConfig for flynest-build` and shows both credentials | CI is built from code | Done |
