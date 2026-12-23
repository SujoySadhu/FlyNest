# ADR-0016: Daily export by `updated_at` to S3, then Databricks

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-18, updated 2026-12-22 | [T3.3.1 #660052](https://redmine.bjitgroup.com/issues/660052) |

## Context
- The client needs *"every day, data from the application is collected automatically … raw data is kept, so any report can be rebuilt"* (*Project Handbook, §4 "Client Must-haves", need 8*).
- The *Data Engineering Guideline* sets the path: export the new and changed records once a day by `updated_at` (§1, step 1), keep them raw in `trainee-<id>-<project>-s3-data-raw` with one folder per day and never edit them (step 2), upload the same files to a Unity Catalog volume (step 3), and start the Databricks job after the upload.
- Databricks Free Edition cannot read the S3 bucket of the project: the files must be pushed to it (*Data Engineering Guideline, §2*). Its token lives in Parameter Store (§2).
- The export job uses its own role: write to its raw bucket and read the token, nothing else (*Data Engineering Guideline, §5*).
- PROD stops at 17:00, so the export must run before that (§1). PROD is one k3s server with about 75% memory used ([ADR-0015](0015-monitoring.md)); there is no NAT gateway ([ADR-0004](0004-network-without-nat.md)), but the server has a public address and can reach Databricks.
- k3s has no built-in way to give one pod its own AWS role (EKS has IRSA; EKS is not used, [ADR-0002](0002-k3s.md)). The trainee permissions boundary lets the project's roles switch only into roles of the same trainee (`trainee-30259-*`).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** A Kubernetes CronJob in PROD, next to the database; it switches into its own small IAM role | Reads the databases inside the cluster (no port opened); uses existing images; in Git and deployed by Argo CD like everything else; runs only while PROD runs | k3s has no per-pod identity: any pod on the server could switch into the role; needs PROD to be up at 16:30 |
| **B.** An AWS Lambda on a schedule | Its own role is natural; runs even if a pod is broken | Must reach PostgreSQL inside the cluster: needs an open port or a VPC set-up, which is avoided; one more service to build and secure |
| **C.** Databricks reads the database or the S3 bucket itself | No additional component to operate | Free Edition cannot reach the project's network or bucket (§2); would open the database to the internet |
| **D.** The same CronJob with the server's own role (no separate role) | Simplest: the server role can already write the raw bucket and read parameters | Gives the export much more than it needs (ECR, every FlyNest secret, SNS, logs); against §5 of the guideline |

## Decision
**Option A is selected: a CronJob `daily-export` in PROD at 16:30 Dhaka time, with its own IAM role `trainee-30259-flynest-role-export`.**

How it works ([deploy/overlays/prod/daily-export.yaml](../../deploy/overlays/prod/daily-export.yaml)):
- **Step 1, export** (`postgres:16-alpine`, the database's own image): the rows of `bookings`, `payments` and `flights` whose `updated_at` falls on the run date **in Dhaka time**, one JSON line per row, plus `manifest.json` with the row count and amount sum per table. Payments leave out the gateway signature, idempotency key and request hash. Since 22 Dec all three are read by one database user made for the export, `export_reader`, which can only read, and only these tables and columns (T4.2.1).
- **Step 2, upload** (`amazon/aws-cli`): switches into the export role, copies the files to `s3://trainee-30259-flynest-s3-data-raw/<table>/date=YYYY-MM-DD/run=<UTC time>.jsonl`, reads the Databricks token from Parameter Store, uploads the same files to `/Volumes/workspace/flynest/raw/…`, and starts the Databricks job.
- **Every run writes new files** (`run=<time>`): raw files are never overwritten, edited or deleted. A run of the same day again adds a second file.
- The export role may only **add** raw files (`s3:PutObject`) and read the Databricks token. The server's role loses its own access to the raw bucket and is denied the token.
- A failed run is not retried by itself (`backoffLimit: 0`) and sends the email `DailyExportFailed` through Alertmanager.

Why:
- It follows the guideline's path step by step, with no port opened and nothing new to install.
- A role that can only add files cannot damage the raw data, even if the export has a bug.
- Exporting by Dhaka days matches the business day the report is about.
- This settles Q-02 (how the export gets its AWS access), which was waiting for an answer: the trainee boundary allows exactly this switch.

## Consequences
**Benefits**
- Raw data is kept for good, one folder per day, in S3 and in Databricks.
- Any day can be exported again by setting `RUN_DATE` (Runbook section 9.4).
- The export's access is small and visible in one Terraform file ([infra/terraform/prod/iam.tf](../../infra/terraform/prod/iam.tf)).

**Accepted risks**
- Any pod on the server could switch into the export role, because k3s cannot tell pods apart to AWS. The role can only add raw files and read one token, so the damage is limited. Since 22 Dec network policies let only the export and the backup reach the server's metadata address, which every switch needs, so no other FlyNest pod can (T4.2.1).
- If PROD is stopped at 16:30 (a holiday, a rebuild), that day has no run, and nothing inside PROD can report it. The heartbeat alarm already reports a stopped PROD ([ADR-0015](0015-monitoring.md)); the day can be exported later by hand.
- The Databricks token expires after 30 days and must be renewed in `secrets/` and Parameter Store.
- Rows changed several times on one day appear once, in their latest state. That is enough for a daily report.

**Revisit if**
- The data grows beyond a few thousand rows a day (then compress the files, and export in pages).
- PROD moves to EKS (then use IRSA, a per-pod role).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Export SQL tested on PostgreSQL 16 with the FlyNest table definitions: rows at 23:59:59 and 00:00 around Dhaka midnight are split correctly | The day boundary is right | Done (18 Dec) |
| Manual run `export-manual-4`: files in S3 and in the Databricks volume; Databricks job run `634800361724792` succeeded | The whole path works | Done (18 Dec, 14:55) |
| Every run on 18 Dec (four manual runs, then the scheduled one) added its own file per table in `date=2026-12-18`, none overwritten | Re-runs add new raw files | Done (18 Dec) |
| The scheduled run `daily-export-29959830` at 16:30: log starts with `assumed-role/trainee-30259-flynest-role-export`, files in S3 and the volume, Databricks run `653471937467290`, `Export finished` | It runs by itself, with its own role | Done (18 Dec, 16:30) |
| The `DailyExportFailed` email for the three failed manual runs at 15:34, then "resolved" at 15:39 after they were deleted | A failed run is reported | Done (18 Dec) |
| Running the same day twice leaves silver and gold unchanged (MERGE) | Safe re-runs end to end | Planned ([T4.3.3](https://redmine.bjitgroup.com/issues/660063), after silver and gold exist) |

Status becomes **Accepted** only when at least one item is Done.
