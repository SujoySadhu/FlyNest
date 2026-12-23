# ADR-0018: Business data in Databricks: bronze, silver and gold as an Asset Bundle

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-21, finished 2026-12-23 | [T4.3.1 #660061](https://redmine.bjitgroup.com/issues/660061), [T4.3.2 #660062](https://redmine.bjitgroup.com/issues/660062), [T4.3.3 #660063](https://redmine.bjitgroup.com/issues/660063) |

## Context
- The client wants a daily business report built from the application's data; failures must be reported, re-runs must not duplicate, and raw data must be kept so any report can be rebuilt (*Data Engineering Guideline*, sections 1, 3 and 4).
- The PROD export ([ADR-0016](0016-daily-export.md)) already writes each day's changed rows (bookings, payments, flights) and a manifest of row counts and amount sums to the volume `workspace.flynest.raw`, then starts one Databricks job.
- Databricks Free Edition: serverless compute only, a small daily quota, no access to the project's S3 bucket ("push, don't pull"). The guideline asks for jobs, tables and the dashboard as code.
- Silver and gold must not hold readable personal data (guideline section 5).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Asset Bundle in `data/`: a job with notebook tasks (bronze, silver with checks, gold), tables in their own schema, deployed with the Databricks CLI | All as code and reviewed in Git; one command deploys; the existing job ID is kept (`bundle deployment bind`); plain PySpark and SQL that are easy to explain | Notebooks are less structured than a Python package |
| **B.** Lakeflow declarative pipeline (DLT) with expectations | Built-in data-quality rules and lineage | Uses more of the Free Edition quota; expectations alone do not compare with the export manifest; harder to run one chosen day |
| **C.** Jobs and tables created by hand in the UI | Fastest to start | Not reproducible, not reviewable; against the guideline |

## Decision
**Option A is selected.** The bundle `flynest-data` ([data/](../../data/)) defines the job `trainee-30259-flynest-daily-pipeline`, bound to the existing job `39062037077815`, so the PROD export starts it unchanged.
- **Parameter `run_date`** (empty means today in Dhaka). Any past day can be run again or backfilled.
- **Bronze** keeps one day's raw rows as text, with the source file and load time; a re-run replaces that day.
- **Silver** casts types, keeps each ID once (the newest `updated_at` wins), replaces the contact email with a SHA-256 hash and drops card details, then **MERGEs** on the ID.
- **Data checks run before silver changes**: manifest present, not empty, row counts and amount sums equal the manifest, no duplicate IDs, required fields, readable types, no negative amounts, known statuses, no future dates. Every result is stored in `data_checks`; one failure stops the run, so the report keeps its last good numbers.
- **All tables live in `workspace.flynest_lake`**, apart from the raw volume, so the schema can be dropped and rebuilt from raw without any risk to the raw files.
- **Gold** is calculated again from the whole of silver on every run: days processed, sales, rates and seat occupancy. So a re-run cannot count anything twice. How each number is counted is in [data/README.md](../../data/README.md).
- **The dashboard** is a file in the same bundle and reads only gold.
- **Failure email.** Databricks' own email names only the step. So after a failure one more step writes the day, the step and the reason to `run_failures`, and an alert sends that row by email. A last step then fails on purpose, because Databricks would otherwise count the run as a success.

## Consequences
**Benefits**
- `databricks bundle deploy` recreates the job, the dashboard and the alert from Git.
- Re-running a day gives the same tables (tested locally and in Databricks).
- A bad export cannot reach the report: the planted negative amount for 19 Dec stopped the run.

**Accepted risks**
- The email hash is not reversible but is the same for the same address, so it still links one customer's bookings; that is wanted for reports and holds no readable address.
- Free Edition has no service guarantee; a missed day is run again by hand with its date.
- Days without an export (weekends, PROD off) have no manifest; running the job for such a day fails by design.
- The dashboard shows mostly test bookings, which are cancelled at the end of each test. Therefore, its refund rate is high.
- Occupancy uses a fixed number of seats per aircraft type, because the export has no seat total. An unknown type stops the gold step with a clear error.

**Revisit if**
- Data grows beyond one day per run in Free Edition's quota (then incremental loads with Auto Loader).
- A paid workspace allows declarative pipelines without quota concerns (then option B).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| [Run for 21 Dec](https://dbc-5778f818-1694.cloud.databricks.com/jobs/39062037077815/runs/972952958571251): bronze = silver = manifest (7 bookings, 73,840; 13 payments, 136,240; 126 flights) | The pipeline loads a day completely | Done |
| [Run for 19 Dec](https://dbc-5778f818-1694.cloud.databricks.com/jobs/39062037077815/runs/492441296894912) with the planted bad row ([data/tests/bad-day](../../data/tests/bad-day/)): failed on "no negative amounts" | The checks stop bad data | Done |
| Silver sample: only `contact_email_hash`, no email or card columns | Personal data is masked | Done |
| Dashboard with seven export days (13, 14, 15, 17, 18, 21, 22 Dec), deployed from the bundle ([#660062](https://redmine.bjitgroup.com/issues/660062)) | The business report works, all from code | Done |
| [Run of 22 Dec, 18:00](https://dbc-5778f818-1694.cloud.databricks.com/jobs/39062037077815/runs/127964347889745) for the planted bad day: the email names 2026-12-19, `silver` and "no negative amounts" ([#660063](https://redmine.bjitgroup.com/issues/660063)) | A failure is reported with its day, step and reason | Done |
| 21 Dec processed again on 23 Dec: rows, amounts and fingerprints of all seven silver and gold tables identical | Re-runs are safe | Done |
| `DROP SCHEMA ... CASCADE` on 23 Dec, bundle deployed, seven days processed in a loop: all seven tables identical to before | The report can be rebuilt from the raw files and the code | Done |
