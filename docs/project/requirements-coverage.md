# FlyNest: Requirements Coverage (visible + hidden)

> Every requirement found in the five guidelines (**visible**), plus the requirements they imply but don't state
> (**hidden**), mapped to where FlyNest covers them. Re-check this file before every checkpoint.
> ✅ covered · ⚠️ partly covered (fix listed) · ❌ gap (fix listed). Ticket Refs are from sheet v2.
> Checked: 2026-12-02, against `docs/guidelines/01`–`05`.

## 1. Summary

- **Visible requirements checked:** 111 → ✅ 84 · ⚠️ 21 · ❌ 6
- **Hidden requirements identified:** 16, each now an assumption, a decision or a question for the lead.
- **Most important fixes** (they would cost marks):
  1. **Raw data must never be overwritten** (Data §1): T3.3.1 said "overwriting the same date". → Change to write-once files.
  2. **Data checks must include "no future dates" and "totals match the source"** (Data §3). → Add 2 checks + an export manifest.
  3. **DEV must also be proven rebuildable from code** (Handbook §4 must-have 2, §9 "both environments"). → Add a timed DEV rebuild to T2.3.4.
  4. **Cost checked at least twice a week, and every weekend/holiday scale-down recorded** (Handbook §6.2). → Add a recurring Tue/Fri cost check.
  5. **The export job needs its own IAM role** (Data §5). → Q-02 to the lead; design option recorded.
  6. **Daily cut-off time** for time logs is not stated (Handbook §2.1). → New question Q-09.

## 2. Visible requirements

### 2.1 The application (Handbook §3)
| # | Requirement | Status | Where |
|---|---|---|---|
| H-01 | Category chosen and row in selection sheet on Day 1 | ✅ | T1.1.1 |
| H-02 | At least 4 services, each one business job, plus a customer screen | ✅ | 6 services + web (spec §2) |
| H-03 | Each part keeps its own data; at least two kinds of storage | ✅ | 5 PostgreSQL databases + Redis (+ RabbitMQ) |
| H-04 | Parts talk directly; at least one background job | ✅ | HTTP calls; notification worker, hold-expiry |
| H-05 | More than one programming language | ✅ | Node.js, Python, Go, TypeScript |
| H-06 | Real-looking product, not a toy; features earn no marks | ✅ | Spec scope; extra features optional (S2.4) |
| H-07 | Understand every service, how they talk, where data is stored | ✅ | `application-handbook.md`; presentation prep T5.1.4 |
| H-08 | Open-source rules (licence, delete DevOps files) | ✅ n/a | Own code (ADR-0001) |

### 2.2 Must-haves (Handbook §4) and acceptance criteria (§1.4)
| # | Requirement | Status | Where / fix |
|---|---|---|---|
| M-01 | PROD on AWS in the given account; DEV on a VM on my computer; changes tried in DEV first | ✅ | T2.1.x, T2.2.2, T3.1.2–3 |
| M-02 | Every environment destroyed and rebuilt from code, **by someone else, from my instructions** | ⚠️ | PROD rebuild in T2.3.4. **Add DEV rebuild (vagrant destroy/up + bootstrap, timed) to T2.3.4**, and a "Rebuild from zero" section in the runbook (T4.4.2), tested by someone who is **not** another trainee (Handbook §10: share nothing with trainees) |
| M-03 | Every service in containers on Kubernetes, DEV and PROD | ✅ | T2.3.3 |
| M-04 | A change to **one service** reaches PROD with no manual step except approval; tested, security-checked, same build as DEV | ✅ | T3.1.1–T3.1.3 (changed-service detection, digest promotion) |
| M-05 | Bad release rolled back **without downtime** | ✅ | T3.1.4–T3.1.5 (probe with 0 failures) |
| M-06 | Health of every service visible; alert when something breaks | ✅ | T3.2.1–T3.2.3 |
| M-07 | A service level **agreed with the client** and measured | ⚠️ | SLOs in T3.2.4. **Get the lead's agreement** to the SLO values (Q-07) and record it |
| M-08 | Backups taken, restore proven | ✅ | T4.1.1–T4.1.2 |
| M-09 | Break parts on purpose and show recovery | ✅ | T4.1.3 (5 failure tests) |
| M-10 | State recovery time and possible data loss | ✅ | RTO/RPO in T4.1.2, Recovery Plan T4.4.1 |
| M-11 | No secrets in code **or images** | ⚠️ | Gitleaks on code (T3.1.1). **Add Trivy secret scanning of images** (`--scanners vuln,secret`) to T3.1.1 |
| M-12 | Only the access each part needs | ⚠️ | IAM review + NetworkPolicies (T4.2.1). **Add: one database user per service with access to its own database only; Kubernetes service accounts without API tokens** (`automountServiceAccountToken: false`) |
| M-13 | Nothing public that doesn't have to be | ⚠️ | Only 443 public; 9443 my IP only. **Add explicitly: Argo CD, Grafana, Prometheus, RabbitMQ and Mailpit UIs are reached only through port-forward / Session Manager**, never public |
| M-14 | Daily business report built automatically | ✅ | T3.3.1, T4.3.1–T4.3.2 |
| M-15 | Cost known **now and per month**, kept low | ✅ | Cost Report T4.4.1 (state the monthly figure explicitly) |
| M-16 | Another engineer can operate, fix and rebuild from documents | ✅ | Runbook tested by someone else (T4.4.2) |
| M-17 | Explain and defend every decision live | ✅ | ADRs + T5.1.4 rehearsal |

### 2.3 Plan and standards (Handbook §5)
| # | Requirement | Status | Where / fix |
|---|---|---|---|
| P-01 | Requirements & scope: **how each must-have will be proven** | ⚠️ | SRS traceability. **Make sure the Plan has a table "must-have → evidence → checkpoint"** (this file can be linked) |
| P-02 | Architecture, updated at the end to what was built | ✅ | Diagram v1 (T1.4.1), v2 (T4.4.3) |
| P-03 | Tool choices with alternatives considered | ✅ | ADRs, "options considered" |
| P-04 | Milestones: one Epic per week | ✅ | Epics W1–W5 (#659079, #659361–#659364) |
| P-05 | Risks & cost | ✅ | Plan (Risks, Cost) |
| P-06 | Standards: repository, branching, commits, naming, **versioning** | ⚠️ | Branch/commit/naming defined. **Write the versioning rule**: application release tags `vMAJOR.MINOR.PATCH` (final `v1.0.0`); images tagged with the commit SHA and promoted by digest (ADR-0011) |
| P-07 | Private GitHub repo, lead added on Day 1 | ✅ | T1.1.1 |
| P-08 | Every commit traceable to a Redmine ticket | ✅ | `refs #id` |
| P-09 | **Never rewrite pushed history** | ⚠️ | **Add to standards: no force-push, no squash of pushed commits; protect `main`** |
| P-10 | Decision record: problem, options, decision, **why**, consequences | ✅ | `docs/adr/template.md` (Context = problem; Decision includes "because") |

### 2.4 Way of working, Redmine and evidence (Handbook §2, §6.1; Redmine Guideline)
| # | Requirement | Status | Where / fix |
|---|---|---|---|
| W-01 | Weekly checkpoint, **about 15 minutes, live: show, don't describe** | ⚠️ | Checkpoint tickets. **Plan each checkpoint demo for about 15 minutes** (the Handbook states it) |
| W-02 | Evidence page with links in Redmine before each checkpoint | ✅ | T1.4.2, T2.3.4, T3.2.5, T4.4.4 |
| W-03 | Missed checkpoint passed before the next; delay recorded | ✅ | Checkpoint tickets |
| W-04 | **Work shown at a checkpoint must keep working** | ✅ | Morning self-check (T2.1.4); smoke test in every pipeline run |
| W-05 | Start of day: ticket says what will be finished + blockers | ✅ | Daily routine (all Epics) |
| W-06 | End of day: code pushed, evidence, time logged **by the daily cut-off** | ⚠️ | Routine defined. **Cut-off time unknown → Q-09** |
| W-07 | Blockers reported early with `BLOCKED:` note | ✅ | Guide §6 |
| W-08 | Epic `W<n> · <goal>`, Story child of Epic, Task ≤ 8 h child of Story | ✅ | Sheet v2; Epics created 2026-12-02 |
| W-09 | Subject verb-first; Goal, Approach, Done when | ✅ | "Acceptance (Done when)" heading |
| W-10 | Parent, assignee, dates, estimate, priority always set | ✅ | Sheet v2 |
| W-11 | AI Contributed Hour honest | ✅ | Every task |
| W-12 | Time only on Tasks, real hours, same day, **no back-dating**, Activity + comment | ✅ | Guide §6 (Day 1 handled by an honest note) |
| W-13 | One or two tickets In Progress at a time | ✅ | Guide §6 |
| W-14 | Closed only with evidence; Story closed when Tasks closed | ✅ | Guide §6 |
| W-15 | Broken after closing → reopen or Bug linked to its Story | ✅ | Guide; Bug tracker id 1 |
| W-16 | **PROD broken or degraded → Incident ticket** (what, impact, cause, fix) | ❌ | **Add rule: every real PROD outage gets an Incident ticket (tracker 28)**; the failure tests in T4.1.3 reference them |
| W-17 | Work only in own project; never in the parent project | ✅ | Guide §3 |
| W-18 | Never delete tickets or rewrite history | ✅ | Guide §6 |
| W-19 | Time logs, commits and tickets tell the same story | ✅ | `refs #id` + same-day logging |
| W-20 | Evidence test: a stranger believes it from the ticket alone | ✅ | Evidence format "Type: what → proves what" |

### 2.5 AWS and cost (Handbook §6.2; AWS Guideline)
| # | Requirement | Status | Where / fix |
|---|---|---|---|
| A-01 | Own IAM user, new access key, MFA; keys never shared or in code | ✅ | T1.1.1 |
| A-02 | Only assigned access, **region and network range** | ⚠️ | **Waiting for Q-01** (blocks T2.1.1 on Mon 7 Dec) |
| A-03 | One region for everything | ✅ | ADR-0004 / Terraform provider |
| A-04 | Owner tag + five tags on every resource, set once in code | ✅ | T2.1.1 `default_tags` |
| A-05 | Names `trainee-<id>-<project>-<type>-<role>[-<nn>]`, lowercase, numbered from 01, < 63 chars | ⚠️ | **Use numbered names where there can be more than one, e.g. `trainee-30259-flynest-ec2-app-01`, `-ebs-data-01`** |
| A-06 | Log groups and parameters as paths `/trainee-<id>/<project>/<name>` | ⚠️ | **Use one log group per service: `/trainee-30259/flynest/<service>`** (T2.1.2, Fluent Bit config) |
| A-07 | One t3a.medium, gp3 ≤ 30 GB; no NAT, Elastic IP or load balancer | ✅ | T2.1.3, ADR-0004 |
| A-08 | Create everything from code; console changes are defects | ✅ | Terraform; T2.3.4 rebuild |
| A-09 | Only the allowed services | ✅ | Design uses EC2, VPC, EBS, S3, ECR, IAM, SSM, CloudWatch, SNS, Lambda, EventBridge, Cost Explorer |
| A-10 | Own IAM roles: five tags + permissions boundary | ✅ | T2.1.3, T2.1.4 (Lambda roles too) |
| A-11 | Session Manager instead of SSH; Parameter Store for secrets | ✅ | T2.1.3, ADR-0007/008 |
| A-12 | Logs kept 7 days | ✅ | T2.1.2 |
| A-13 | Stop server every working day end, start next working day, **automated, comes back healthy by itself** | ✅ | T2.1.4 (Mon–Fri, holiday skip, self-check) |
| A-14 | **Check cost at least twice a week** | ❌ | **Add a recurring check every Tue and Fri** (Cost Explorer filtered by Owner, one line in `docs/cost-record.md`); log 15 min on that day's task |
| A-15 | **Before every weekend and holiday: scale down or destroy, and record it** | ⚠️ | Schedule stops PROD. **Record it every Friday and on 15 and 24 Dec in `cost-record.md`** |
| A-16 | Budget: only the budget assigned; no paid third-party services, domains or certificates | ⚠️ | Self-signed TLS, free tools. **Budget amount unknown → Q-10** |
| A-17 | Destroy everything at handover | ✅ | T5.2.2 |

### 2.6 Data (Handbook must-have 8; Data Engineering Guideline)
| # | Requirement | Status | Where / fix |
|---|---|---|---|
| D-01 | Daily incremental export (e.g. by `updated_at`), scheduled on the platform, before shutdown | ✅ | T3.3.1 (19:30 Dhaka) |
| D-02 | Raw kept exactly as exported, one folder per day, in `trainee-<id>-<project>-s3-data-raw` | ✅ | T1.3.1, T3.3.1 |
| D-03 | **Never edit or delete raw files** | ❌ | T3.3.1 said "overwriting the same date". **Change: each run writes a new file `…/date=YYYY-MM-DD/run=<timestamp>.jsonl` and never replaces one; S3 versioning on; no lifecycle expiry on the raw bucket.** Re-runs stay safe because silver uses MERGE |
| D-04 | Push, don't pull: same job uploads to a Unity Catalog volume | ✅ | T3.3.1 |
| D-05 | Bronze → silver: fix types, remove duplicates, handle missing values | ✅ | T4.3.1 |
| D-06 | Check: not empty **or a recorded reason** | ⚠️ | **Allow an empty day only with a reason written to a log table** |
| D-07 | Check: no duplicates in silver | ✅ | T4.3.1 |
| D-08 | Check: required fields present | ✅ | T4.3.1 |
| D-09 | Check: values make sense: no negative amounts, **no future dates**, known status | ⚠️ | **Add "no future dates"** |
| D-10 | Check: **totals match the source (row counts and sums)** | ❌ | **Add: export writes a manifest (row count + amount sum per table); the job compares silver with it** |
| D-11 | Any failed check fails the job, report not updated, email alert: **which day, which step, why** | ⚠️ | T4.3.3 alert. **Make the failure message name the date, step and reason** |
| D-12 | Date parameter; same day twice = same result (MERGE) | ✅ | T3.3.1, T4.3.1 |
| D-13 | Backfill any past day | ✅ | T4.3.3 |
| D-14 | Drop silver/gold and rebuild from raw, proven once | ✅ | T4.3.3 |
| D-15 | Gold tables + AI/BI dashboard with today's numbers | ✅ | T4.3.2 |
| D-16 | Everything as code (Asset Bundles, CLI) | ✅ | T4.3.2 |
| D-17 | Own Databricks account; never share workspace or token; token in Parameter Store path | ✅ | T1.3.1 |
| D-18 | Keep within Free Edition quota: one run a day, only that day's data, ≤ 5 tasks at once | ✅ | Design; **keep the job at ≤ 5 tasks** |
| D-19 | Bucket and workspace private | ✅ | T2.1.2 |
| D-20 | No personal details in reports: drop/mask names, emails, phones before silver | ✅ | T4.3.1 (masking) |
| D-21 | **Export job uses its own role: write raw bucket + read token, nothing else** | ⚠️ | **Open → Q-02.** Current design would use the EC2 instance role (too broad). Options recorded in A-14 |
| D-22 | Show: several days of run history in a row | ✅ | Runs daily from 18 Dec (weekdays); CP4 on 24 Dec |
| D-23 | **Data flow diagram + short data runbook: re-run, backfill, fix a failed day** | ⚠️ | **Add a "Data" section to the runbook (T4.4.2) and a data-flow diagram in docs/architecture/** |
| D-24 | Test the full path in Week 1 | ✅ | T1.3.1 |

### 2.7 Deliverables, freeze, presentation, rules (Handbook §7–§10; Timeline)
| # | Requirement | Status | Where |
|---|---|---|---|
| F-01 | Clean first commit of application code only, Day 1 | ⚠️ | **No Git repository yet in the workspace**; first commit must contain only application code (T1.2.1) |
| F-02 | Handover documents + decision records by CP4 | ✅ | T4.4.1–T4.4.3 |
| F-03 | Release declaration: versions in PROD, measured results, cost, known issues | ✅ | T5.1.3 `docs/RELEASE.md` |
| F-04 | Slides (≤ 8) on Redmine at final freeze | ✅ | T5.1.2–T5.1.3 |
| F-05 | Feature freeze Mon 28, final freeze Tue 29 (tag), order drawn | ✅ | E5 |
| F-06 | 20-minute presentation, platform running before the slot | ✅ | T5.2.1 |
| F-07 | Live: application, a change to PROD, health and an alert, one recovery; live task possible; diagnose calmly | ✅ | T5.1.4, T5.2.1 |
| F-08 | Start the destroy live at the end | ✅ | T5.2.1 |
| F-09 | Same day: proof nothing billable left, reflection (incl. hardest problem), close tickets, complete time logs | ✅ | T5.2.2–T5.2.3 |
| F-10 | No work 16 and 25 Dec; servers stopped before both | ✅ | E3, E4, T2.1.4 |
| F-11 | Work alone; share nothing | ✅ | Overview §2 |
| F-12 | AI allowed, but every line explainable | ✅ | Local agent instructions (not committed); AI hours logged in Redmine |
| F-13 | **Small parts from public examples allowed, with the source noted** | ❌ | **Add `docs/sources.md`**: every copied snippet or example with its source link |
| F-14 | **If a secret leaks: rotate at once and report** | ❌ | **Add a "Secret leaked" procedure to the runbook** (rotate, Incident ticket, tell the lead) |
| F-15 | Changes after a freeze are visible and not assessed | ✅ | E5 acceptance |

## 3. Hidden requirements (implied, not written)

| # | Hidden requirement | Why it's implied | How FlyNest handles it |
|---|---|---|---|
| X-01 | DEV and PROD must run **the same manifests**, differing only by overlay | "Changes are tried there first" only means something if DEV matches PROD | Kustomize base + overlays (ADR-0006) |
| X-02 | PROD must survive the **nightly stop/start** with no manual help | "Comes back healthy by itself" + checkpoints re-checked later | k3s and workloads start on boot; morning self-check email |
| X-03 | Data persists across stop/start and node reboots | Daily stops would otherwise wipe bookings | Persistent volumes on EBS; failure test (e) reboot |
| X-04 | The export must finish **before** the 20:00 shutdown | Data §1 note | Export 19:30; alert if not finished |
| X-05 | SLOs must be measured only when PROD is running | PROD is off at night and weekends | Business-hours SLO (A-06, Q-07) |
| X-06 | Email in PROD is simulated (Mailpit), not real delivery | No paid third-party services; no real customers | **New assumption A-09** |
| X-07 | Admin and tool UIs never public | "Nothing public that does not have to be" | Port-forward / Session Manager only (M-13) |
| X-08 | Secrets also absent from **images, logs and Terraform state outputs** | "No secrets in code or images" | Trivy secret scan; application logging rules; `sensitive = true` in Terraform outputs |
| X-09 | Per-service least privilege inside the app (database users) | "Only the access each part needs" | M-12 fix |
| X-10 | Evidence must come from the **real system**, not mock-ups | Evidence test | Evidence format; screenshots never alone |
| X-11 | A **checkpoint demo must be repeatable** on any later day | "Work shown… must keep working" | Smoke test in pipeline + self-check |
| X-12 | Time zone for dates and cut-offs is Dhaka | BJIT, Bangladesh | All schedules in Asia/Dhaka |
| X-13 | Rebuild instructions must work for **someone else** | Must-have 2 "by someone else" | Runbook "Rebuild from zero", tested by another person |
| X-14 | Cost includes **storage left after stopping** (EBS, snapshots, S3, ECR) | "Know what it costs now and per month" | Cost Report lists running and idle costs |
| X-15 | The lead must **approve** the application and checkpoints | Handbook §1.5 | Selection confirmed Day 1; checkpoint feedback notes |
| X-16 | Presentation order drawn on 29 Dec → be ready from the first slot | Handbook §7.1 | Rehearsal on 29 Dec (T5.1.4) |
| X-17 | The person who tests the runbook must **not** be another trainee | Handbook §10 forbids sharing documents with or asking help from trainees | T4.4.2: the lead or someone outside the trainee group |

## 4. Changes this causes: **applied to sheet v2 on 2026-12-02** (Stories and Tasks are not yet in Redmine)

| Ticket | Change |
|---|---|
| T2.1.2 | Log groups per service `/trainee-30259/flynest/<service>`; raw bucket: versioning on, **no expiry** |
| T2.1.3 | Numbered names (`…-ec2-app-01`, `…-ebs-data-01`) |
| T2.3.4 | Add timed **DEV rebuild** (vagrant destroy/up + bootstrap) |
| T3.1.1 | Trivy **secret** scan of images |
| T3.3.1 | Write-once raw files (`run=<timestamp>`), manifest with counts and sums, own IAM role (after Q-02) |
| T4.2.1 | One database user per service; service accounts without API tokens; tool UIs never public |
| T4.3.1 | Checks: no future dates; totals match manifest; empty day only with a recorded reason |
| T4.3.3 | Failure email names date, step and reason |
| T4.4.1 | Cost Report states cost now **and per month** (running + idle) |
| T4.4.2 | Runbook: "Rebuild from zero", "Data: re-run, backfill, fix a failed day", "Secret leaked" |
| T4.4.3 | Data-flow diagram; `docs/sources.md` |
| All weeks | Cost check every Tue and Fri; weekend/holiday scale-down recorded; Incident ticket for any real PROD outage; checkpoint demos about 15 minutes |
| Standards (Plan) | Versioning rule; never rewrite pushed history (protect `main`) |
