# ADR-0011: Images tagged by commit, promoted by digest

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-10 | [T2.3.2 #660034](https://redmine.bjitgroup.com/issues/660034) |

## Context
- A release must be *"the same build that passed DEV"* (*Project Handbook, §4, need 4*).
- Every running image must be traceable to the code it came from.
- The ECR repositories are set to immutable tags: a tag, once pushed, can never point to another image.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Tag each image with the short Git commit (for example `6736c73`); DEV and PROD refer to it by its digest | One look at a tag finds the code; the digest guarantees PROD runs the exact bytes tested in DEV | Tags are not human-friendly version numbers |
| **B.** `latest` | Simple | Does not say what is running; cannot be used with immutable tags |
| **C.** Version numbers (`v1.2.0`) for every build | Human-friendly | Needs a version decision on every commit; a version alone does not prove the image is the same |

## Decision
**Option A is selected: Jenkins tags each image with the short commit; deployments name the image by digest (`image@sha256:...`).**

Why:
- The commit tag links an image to its code; the digest proves DEV and PROD run the same image.
- It fits immutable ECR tags: a commit is built once.

How it works:
- [`scripts/ci-build-push.sh`](../../scripts/ci-build-push.sh) tags `<repository>:<short commit>`, skips the build if that tag is already in ECR, and prints the digest in the build log.
- The image also carries OCI labels: `revision` (commit), `version`, `created`, `source`.
- Release versions (`v1.0.0`) are Git tags on the repository, given at the final freeze.
- The deployment files in Git refer to `image@digest` (T2.3.3); promoting to PROD copies the digest that ran in DEV.
- Since T3.1.3 the `flynest-promote-prod` job does that copy, after a manual approval: it reads the digests from the DEV overlay, checks that DEV runs them, and writes the same digests to the PROD overlay (Runbook 4.3). Nothing is rebuilt for PROD.
- `destroy-all.sh` saves the images of both overlays, because DEV can run a newer image than PROD until it is promoted.

## Consequences
**Benefits**
- Every running container can be traced to one commit and one exact image.

**Accepted risks**
- Short commits are 7 characters; a clash is very unlikely in this repository.

**Revisit if**
- Images are built from more than one branch.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Build #2: `6736c73: digest: sha256:529783...` for web, and the same for all 7 services | Tag by commit and digest in the log | Done |
| `aws ecr describe-images`: tag `6736c73` in all 7 repositories, digests equal to the build log | The tags in ECR match the build | Done |
| DEV and PROD manifests using `image@sha256:...` | Deployments name images by digest | Done (T2.3.3) |
| The [release commit d0af7f0](https://github.com/SujoySadhu/FlyNest/commit/d0af7f0) of 22 Dec: all six digests are equal in the [DEV](../../deploy/overlays/dev/kustomization.yaml) and [PROD](../../deploy/overlays/prod/kustomization.yaml) overlays | Promotion copies the digest, no rebuild | Done |
