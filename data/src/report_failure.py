# Databricks notebook source
# Runs only when bronze, silver or gold failed (T4.3.3). It writes one row to run_failures: the day,
# the step and the reason. The alert "pipeline_failed" then sends that row by email.

# COMMAND ----------
import datetime
from zoneinfo import ZoneInfo

from pyspark.sql import functions as F

for name in ["run_date", "bronze", "silver", "gold", "started_at", "run_url"]:
    dbutils.widgets.text(name, "")
dbutils.widgets.text("schema", "workspace.flynest_lake")

schema = dbutils.widgets.get("schema")
spark.conf.set("spark.sql.session.timeZone", "UTC")  # started_at is in UTC
run_date = dbutils.widgets.get("run_date").strip() or datetime.datetime.now(ZoneInfo("Asia/Dhaka")).date().isoformat()

# The first step that did not succeed is the one that broke; the steps after it were only skipped.
step = next(s for s in ["bronze", "silver", "gold"] if dbutils.widgets.get(s) != "success")

# COMMAND ----------
# Failed data checks of this run, if silver got that far.
failed_checks = []
if step == "silver" and spark.catalog.tableExists(f"{schema}.data_checks"):
    started = F.to_timestamp(F.lit(dbutils.widgets.get("started_at")))
    rows = (
        spark.table(f"{schema}.data_checks")
        .where((F.col("run_date") == run_date) & ~F.col("passed") & (F.col("checked_at") >= started))
        .select("table_name", "check_name", "detail").collect()
    )
    failed_checks = [f"{r.table_name}: {r.check_name} ({r.detail})" for r in rows]

reason = "Data check failed: " + "; ".join(failed_checks) if failed_checks else "The step stopped with an error; the run page shows it"
print(f"{run_date}, {step}: {reason}")

spark.sql(f"CREATE SCHEMA IF NOT EXISTS {schema}")
(
    spark.createDataFrame(
        [(run_date, step, reason, dbutils.widgets.get("run_url"), datetime.datetime.now(datetime.timezone.utc))],
        "run_date string, step string, reason string, run_url string, failed_at timestamp",
    )
    .write.format("delta").mode("append").saveAsTable(f"{schema}.run_failures")
)
