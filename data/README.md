# FlyNest data pipeline (Databricks Asset Bundle)

The daily business data, as code (T4.3.1, T4.3.2, ADR-0018). The PROD daily export (ADR-0016) puts one day's
changed rows into the volume `workspace.flynest.raw` and starts the job; this bundle defines that job.

| Step | Where | What |
| --- | --- | --- |
| Bronze | `src/bronze.py` | The day's raw files as they came, plus file name and load time; a re-run replaces that day |
| Silver | `src/silver.py` | Typed, one row per ID (newest wins), email hashed, card details dropped; data checks, then MERGE |
| Gold | `src/gold.py` | Four report tables, calculated again from all of silver on every run: `gold_days`, `gold_daily_sales`, `gold_daily_rates`, `gold_flight_occupancy` |
| Dashboard | `src/daily_report.lvdash.json` | One page with the business numbers from gold (T4.3.2) |
| Failure email | `src/report_failure.py`, `resources/pipeline_failed.alert.yml` | After a failed step: an email with the day, the step and the reason; history in `run_failures` (T4.3.3) |
| Checks | table `workspace.flynest_lake.data_checks` | Every check of every run; a failed check stops the run before silver changes |

Tables live in `workspace.flynest_lake`, apart from the raw volume, so they can be dropped and rebuilt
from the raw files at any time.

How the report counts:

- **Revenue** counts on the day a booking was paid; a **refund** on the day it was cancelled. Days are Dhaka days.
- **Rates** belong to the day the booking was made, so a recent day can still change.
- **Occupancy** uses fixed seats per aircraft type (`SEATS_PER_AIRCRAFT` in `gold.py`). A new type must be added there;
  until then the gold step fails and sends an email.
- A day without bookings shows zero, because `gold_days` holds every day that passed the checks.

Commands (WSL, this folder; sign in once with `databricks auth login --profile flynest`):

- Check the definition: `databricks bundle validate --profile flynest`
- Deploy it: `databricks bundle deploy --profile flynest`
- Run one day: `databricks bundle run daily_pipeline --params run_date=2026-12-21 --profile flynest`
- Open the dashboard: `databricks bundle open daily_report --profile flynest`
