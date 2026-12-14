# ADR-0012: Trivy gate rules and exceptions

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-14 | [T3.1.1 #660040](https://redmine.bjitgroup.com/issues/660040) |

## Context
- No image may reach ECR if its tests fail, a secret leaks or it has a serious known flaw (*Project Handbook, §4 "Client Must-haves"*: secure delivery pipeline).
- Our images are scanned since T2.3.1. Today there is **no Critical** in any image, but the three Python images still carry 47 to 50 **High** findings in Debian packages that have **no fix yet** ([Trivy triage](../reports/trivy-triage.md), section 3).
- A gate that fails on something we cannot fix would stop every build, and people would learn to switch it off.
- A secret can leak in two places: in a Git commit, or inside a built image (for example a `.env` file copied by mistake).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Stop on any **Critical** vulnerability and on **any secret**; record **High** for review | Blocks the worst risks every time; builds stay possible while Debian has no fix | High findings can wait for a person to review them |
| **B.** Stop on High and Critical | Strictest | Every Python build fails today on flaws with no fix; leads to blanket exceptions |
| **C.** Report only, never stop | Never blocks work | A Critical flaw can reach PROD unnoticed |

## Decision
**We chose A.**

The gates, in the order Jenkins runs them ([`Jenkinsfile`](../../Jenkinsfile)):

| Gate | Tool | Stops the build when | Report kept with the build |
|---|---|---|---|
| Secret scan of the new commits | Gitleaks | any finding | `reports/gitleaks.json` |
| Lint and unit tests | ESLint/Prettier, Ruff, `go vet`/`gofmt`; Node test runner, Vitest, pytest, `go test` | any failure | JUnit results in Jenkins |
| Image vulnerabilities | Trivy | any **Critical** | High: `reports/<service>-trivy-high.txt` |
| Secrets inside the image | Trivy | any secret, any severity | in the log |

- **High** findings do not stop the build. Each one is reviewed and recorded in the [Trivy triage table](../reports/trivy-triage.md) with a decision (fixed, accept, not affected) and a date.
- **Medium and Low** findings are not tracked.

**Exceptions** (only after a review):
- **Trivy:** one line per CVE in [`.trivyignore`](../../.trivyignore), with the reason and review date in a comment above it, and an **end date** (`exp:YYYY-MM-DD`). After that date the exception stops working by itself, and the build fails again until someone looks at it.
- **Gitleaks:** a path or rule allowlist in [`.gitleaks.toml`](../../.gitleaks.toml), with its reason. A real leaked secret is never allowlisted: it is replaced at once (*Runbook, section 10.1*).

Why:
- Option A blocks what matters most and keeps the gate honest: it never fails for a reason nobody can fix.
- Every exception is written down, reviewed and has an end date, so none is forgotten.

## Consequences
**Benefits**
- No image with a known Critical flaw or a baked-in secret is ever pushed.
- The High report of every build is kept, so the triage table can be checked against it.

**Risks we accept**
- A High finding can be in a release until it is reviewed. Reviews happen when the High report changes.
- Gitleaks checks only commits new since the last successful build. The whole history was scanned once by hand on 10 Dec ([ADR-0008](0008-secrets-and-teardown.md)) and can be scanned again at any time (*Runbook, section 10.4*).

**Revisit if**
- Debian publishes fixes for the open High findings: then consider stopping on High too.
- More than three exceptions are active at the same time.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Jenkins build **#6**: a planted failing test in payment-service; *Test Result* shows 1 failed, 48 passed; Build, Trivy, SBOM and Push skipped | The test gate stops the build before the push | Done, 14 Dec |
| Jenkins build **#7**: a planted fake GitHub token; Gitleaks `github-pat`, value `REDACTED`, `leaks found: 1`; stopped after 10 seconds | The commit secret gate works | Done, 14 Dec |
| Jenkins build **#8**: `Django==2.2` added to data-generator; Trivy `Total: 6 (CRITICAL: 6)` (for example CVE-2019-14234); SBOM and Push skipped | The image gate works | Done, 14 Dec |
| Jenkins build **#5** (all 7 services): 59 tests passed, no Critical and no secret in any image, 7 High reports and 7 SBOMs kept | All gates pass on clean code | Done, 14 Dec |
| The evidence branches were deleted after their builds; the builds are kept in Jenkins ("Keep this build forever") | Nothing planted reached `main` | Done, 14 Dec |
