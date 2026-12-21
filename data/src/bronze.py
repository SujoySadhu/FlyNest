# Databricks notebook source
# Bronze (T4.3.1): load one day's raw export files exactly as they came, plus where and when they
# were read. Every value stays text here; silver casts the types. Running the same day again
# replaces that day's rows, so a re-run never adds duplicates.

# COMMAND ----------
import datetime
from zoneinfo import ZoneInfo

from pyspark.sql import functions as F

dbutils.widgets.text("run_date", "")
dbutils.widgets.text("raw_root", "/Volumes/workspace/flynest/raw")
dbutils.widgets.text("schema", "workspace.flynest_lake")

# The day to load: the parameter, or today in Dhaka (the day the export ran).
run_date = dbutils.widgets.get("run_date").strip() or datetime.datetime.now(ZoneInfo("Asia/Dhaka")).date().isoformat()
datetime.date.fromisoformat(run_date)  # stops the run if the date is not YYYY-MM-DD
raw_root = dbutils.widgets.get("raw_root")
schema = dbutils.widgets.get("schema")
print(f"Bronze for {run_date}")

spark.sql(f"CREATE SCHEMA IF NOT EXISTS {schema}")

# COMMAND ----------
def day_folder(table):
    return f"{raw_root}/{table}/date={run_date}"


def folder_exists(path):
    try:
        return len(dbutils.fs.ls(path)) > 0
    except Exception:
        return False


for table in ["bookings", "payments", "flights"]:
    path = day_folder(table)
    if not folder_exists(path):
        print(f"{table}: no files for {run_date}")
        continue
    df = (
        spark.read.option("primitivesAsString", "true").json(path)
        .withColumn("_source_file", F.col("_metadata.file_path"))
        # run=<UTC time>.jsonl: the export run that wrote the file
        .withColumn("_run_id", F.regexp_extract("_source_file", r"run=([0-9TZ]+)\.jsonl", 1))
        .withColumn("_ingest_time", F.current_timestamp())
        .withColumn("run_date", F.lit(run_date))
    )
    (
        df.write.format("delta").mode("overwrite")
        .option("replaceWhere", f"run_date = '{run_date}'")
        .option("mergeSchema", "true")
        .saveAsTable(f"{schema}.bronze_{table}")
    )
    print(f"{table}: {df.count()} rows from {df.select('_source_file').distinct().count()} files")
