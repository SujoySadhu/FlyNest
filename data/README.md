# FlyNest data pipeline (Databricks Asset Bundle)

The daily business data, as code (T4.3.1, ADR-0018). The PROD daily export (ADR-0016) puts one day's
changed rows into the volume `workspace.flynest.raw` and starts the job; this bundle defines that job.

| Step | Where | What |
| --- | --- | --- |
| Bronze | `src/bronze.py` | The day's raw files as they came, plus file name and load time; a re-run replaces that day |
| Silver | `src/silver.py` | Typed, one row per ID (newest wins), email hashed, card details dropped; data checks, then MERGE |
| Checks | table `workspace.flynest_lake.data_checks` | Every check of every run; a failed check stops the run before silver changes |

Tables live in `workspace.flynest_lake`, apart from the raw volume, so they can be dropped and rebuilt
from the raw files at any time.

Commands (WSL, this folder; sign in once with `databricks auth login --profile flynest`):

- Check the definition: `databricks bundle validate --profile flynest`
- Deploy it: `databricks bundle deploy --profile flynest`
- Run one day: `databricks bundle run daily_pipeline --params run_date=2026-12-21 --profile flynest`
