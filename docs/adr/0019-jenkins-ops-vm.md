# ADR-0019: Jenkins on the laptop ops VM

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-03 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in T2.3.2 |

## Context
- Releases must be *"tested, security-checked, and the same build that passed DEV"* (*Project Handbook, §4, need 4*).
- PROD is a single 4 GiB server that also runs the whole application (*AWS Guideline, §2*).
- Jenkins was taught in the training. The repository is private on GitHub.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Jenkins on the laptop's `ops` VM (4 GB), configured as code, checking Git every 2 minutes | No AWS cost; PROD memory stays with the app; taught in training | Only works while the laptop is on; needs AWS access to push images |
| **B.** Jenkins on the PROD server | Always on | Takes 1–2 GB from the application; builds compete with customers |
| **C.** GitHub Actions | No server to run | Not the taught tool; pushing to AWS needs a role that may be outside our limits |

## Decision
**We chose A: Jenkins on the `ops` VM, configured as code (a Jenkinsfile and Configuration as Code).**

Why:
- PROD's memory stays for the application, at no extra cost.
- It uses the tool taught in the training.

How it fits:
- Jenkins builds, tests and scans the images, pushes them to ECR, and records the new image version in Git.
- Argo CD deploys it ([ADR-0006](0006-gitops-argocd.md)).

## Consequences
**Benefits**
- No cluster credentials in Jenkins.
- The whole build can be rebuilt from code.

**Risks we accept**
- CI is down when the laptop is off. Acceptable, because development happens on the same laptop.
- Jenkins runs outside AWS, so it cannot get a server role. Plan: our own role that can only push images to ECR (with the required permissions boundary). Jenkins switches into it with my access key, kept only in Jenkins's protected credential store, and each build's access expires after one hour (see [ADR-0008](0008-secrets-and-teardown.md)). To be confirmed with the trainer.

**Revisit if**
- The trainer does not allow an access key for the laptop.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| A Jenkins run with every stage green | The pipeline works | Planned (T2.3.2) |
| The Jenkinsfile and Configuration as Code files in the repository | CI is built from code | Planned (T2.3.2) |
