# ADR-0013: Image signing with Cosign

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-14 | [T3.1.1 #660040](https://redmine.bjitgroup.com/issues/660040) |

## Context
- PROD must run *"the same build that passed DEV"* (*Project Handbook, §4, need 4*). A digest names one exact image ([ADR-0011](0011-image-tags.md)), but it does not say **who** built it.
- A signature proves an image was built and pushed by the FlyNest pipeline, not by someone with ECR access or by a tampered tool.
- Limits: Jenkins runs on the laptop, with no cloud identity of its own. The trainee permission BOUNDARY has no `kms:*` actions and no AWS Signer (*AWS IAM limits for trainees*), so AWS-managed signing keys are not available.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Cosign with a dedicated key pair: the private key in the Jenkins credential store, the public key in Git | Works offline from AWS limits; anyone can check a signature with the key in Git | The private key must be protected and backed up |
| **B.** Cosign "keyless" (a short-lived certificate tied to a login identity) | No long-lived key to protect | Needs an identity provider for the CI system; Jenkins on a laptop has none |
| **C.** AWS Signer or a KMS key | Managed key, nothing to back up | Not allowed by the trainee BOUNDARY |
| **D.** No signing | Nothing to manage | No proof of where an image came from |

## Decision
**Option A is selected: Cosign v3 with a dedicated key pair.**

How it works:
- The key pair is made once with `cosign generate-key-pair`. The private key is **encrypted with a password**. Both live in the git-ignored `secrets/jenkins` folder and reach Jenkins as two credentials, `cosign-key` and `cosign-password` ([`jenkins.yaml`](../../infra/jenkins/jenkins.yaml)).
- The public key is in Git: [`infra/cosign/cosign.pub`](../../infra/cosign/cosign.pub).
- After each push, Jenkins signs the image **by digest**, then checks the signature with the public key in Git and prints the result in the build log ([`ci-build-push.sh`](../../scripts/ci-build-push.sh), step `sign`).
- Cosign v3 stores the signature in ECR next to the image (an OCI "referring artifact"). The CI user may read it back (`ecr:GetDownloadUrlForLayer`, `ecr:ListImages`, [`ci.tf`](../../infra/terraform/prod/ci.tf)).
- Cosign also records the signature in Sigstore's public transparency log (Rekor), its default. Anyone can then see **when** it was signed. The log holds only the digest, the signature and the public key: no code, no image and no repository name.

Why:
- It is the only option that works within the AWS limits and with a laptop CI.
- The check uses only the public key in Git, so the instructor can repeat it.

## Consequences
**Benefits**
- Each pushed image carries proof that the FlyNest pipeline built it, and the proof is checked on every build.

**Accepted risks**
- If the private key leaks, anyone could sign. It is encrypted, never printed, never in Git; if it is shown anywhere, a new pair is made and the public key in Git replaced.
- The cluster does not yet refuse unsigned images (no admission policy); the check runs in the pipeline only.
- ECR keeps the last 10 images per repository ([`ecr.tf`](../../infra/terraform/prod/ecr.tf)), and a signature may count as one, so about the last 5 signed builds are kept.
- `destroy-all.sh` backs up the images but not their signatures, so images restored after a full rebuild are unsigned until they are built again.
- Cosign v3 can stop with "409 createLogEntryConflict" when the public log answers slowly (Cosign issue #4711; Jenkins build #10, 14 Dec). The `sign` step tries up to 3 times; each try is a fresh signature with the same key, and `cosign verify` still stops the build if no signature is stored. Rejected alternatives: turning the public log off (weaker proof) and Cosign's older signature format (it ignores this error, but mixes two formats in ECR).

**Revisit if**
- The cluster should refuse unsigned images (an admission policy such as Kyverno), possibly in Week 4.
- The project moves to a CI system with its own identity: then keyless signing (option B).
- Cosign fixes issue #4711: then update the pinned version and keep the retry as a safety net.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Jenkins build **#5**: all 7 images signed by digest; each `cosign verify --key infra/cosign/cosign.pub` reports "The signatures were verified against the specified public key" | Pushed images are signed with the FlyNest key | Done, 14 Dec |
