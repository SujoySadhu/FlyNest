# Databricks notebook source
# Silver (T4.3.1): clean one day's bronze rows, check them, then MERGE them into the silver tables.
# - Types are cast, each ID is kept once (the newest updated_at wins), the contact email is replaced
#   by a hash, and card details are dropped: silver holds no personal data in readable form.
# - The data checks (Data Guideline section 3) run on the whole day first. Every result is written
#   to data_checks; if one fails, the run stops before any silver table changes, and the job's
#   failure email names the day, the table and the check.
# - MERGE on the ID makes a re-run of the same day give the same tables.

# COMMAND ----------
import datetime
from decimal import Decimal
from zoneinfo import ZoneInfo

from pyspark.sql import Window
from pyspark.sql import functions as F

dbutils.widgets.text("run_date", "")
dbutils.widgets.text("raw_root", "/Volumes/workspace/flynest/raw")
dbutils.widgets.text("schema", "workspace.flynest_lake")

run_date = dbutils.widgets.get("run_date").strip() or datetime.datetime.now(ZoneInfo("Asia/Dhaka")).date().isoformat()
datetime.date.fromisoformat(run_date)
raw_root = dbutils.widgets.get("raw_root")
schema = dbutils.widgets.get("schema")
print(f"Silver for {run_date}")

# COMMAND ----------
# What each table looks like in silver: its types, the fields that must be present, the known
# statuses, the amount that must match the manifest, and what is removed for privacy.
TEXT, MONEY, TIME, WHOLE, FLAG = "string", "decimal(12,2)", "timestamp", "int", "boolean"
TABLES = {
    "bookings": {
        "columns": {
            "id": TEXT, "pnr": TEXT, "user_id": TEXT, "flight_id": TEXT, "flight_no": TEXT,
            "origin": TEXT, "destination": TEXT, "departs_at": TIME, "arrives_at": TIME,
            "fare_class": TEXT, "seats": WHOLE, "unit_fare_bdt": MONEY, "total_bdt": MONEY,
            "currency": TEXT, "status": TEXT, "hold_expires_at": TIME, "payment_id": TEXT,
            "payment_ref": TEXT, "refund_bdt": MONEY, "refund_ref": TEXT, "seats_released": FLAG,
            "confirmed_at": TIME, "cancelled_at": TIME, "expired_at": TIME,
            "created_at": TIME, "updated_at": TIME,
        },
        "required": ["id", "pnr", "flight_no", "origin", "destination", "status", "total_bdt", "created_at", "updated_at"],
        "statuses": ["HELD", "CONFIRMED", "CANCELLED", "EXPIRED"],
        "amount": "total_bdt",
        "not_negative": ["unit_fare_bdt", "total_bdt", "refund_bdt"],
        "hash": {"contact_email": "contact_email_hash"},
        "drop": ["idempotency_key"],
    },
    "payments": {
        "columns": {
            "id": TEXT, "payment_ref": TEXT, "booking_id": TEXT, "amount_bdt": MONEY,
            "refunded_bdt": MONEY, "currency": TEXT, "status": TEXT, "decline_reason": TEXT,
            "created_at": TIME, "updated_at": TIME,
        },
        "required": ["id", "payment_ref", "booking_id", "amount_bdt", "status", "created_at", "updated_at"],
        "statuses": ["APPROVED", "DECLINED", "REFUNDED", "PARTIALLY_REFUNDED"],
        "amount": "amount_bdt",
        "not_negative": ["amount_bdt", "refunded_bdt"],
        "hash": {},
        "drop": ["card_brand", "card_last4"],
    },
    "flights": {
        "columns": {
            "id": TEXT, "flight_no": TEXT, "route_id": TEXT, "departs_at": TIME, "arrives_at": TIME,
            "aircraft": TEXT, "status": TEXT, "created_at": TIME, "updated_at": TIME,
        },
        "required": ["id", "flight_no", "departs_at", "arrives_at", "status", "updated_at"],
        "statuses": ["SCHEDULED", "DELAYED", "CANCELLED", "DEPARTED"],
        "amount": None,
        "not_negative": [],
        "hash": {},
        "drop": [],
    },
}

# COMMAND ----------
# The manifest of the day's latest export run: how many rows (and how much money) it wrote.
def latest_manifest():
    path = f"{raw_root}/manifest/date={run_date}"
    try:
        files = [f.path for f in dbutils.fs.ls(path) if f.path.endswith(".json")]
    except Exception:
        files = []
    if not files:
        return None
    latest = sorted(files)[-1]
    row = spark.read.option("multiLine", "true").option("primitivesAsString", "true").json(latest).first()
    return row.asDict(recursive=True)


def bronze_rows(table):
    name = f"{schema}.bronze_{table}"
    if not spark.catalog.tableExists(name):
        return None
    return spark.table(name).where(F.col("run_date") == run_date)


def typed(df, spec):
    """The day's rows with their real types; each ID once, the newest version wins."""
    out = df
    for column, kind in spec["columns"].items():
        source = F.col(column) if column in df.columns else F.lit(None)
        out = out.withColumn(column, source.cast(kind)).withColumn(f"_raw_{column}", source.cast("string"))
    for column, new in spec["hash"].items():
        out = out.withColumn(new, F.sha2(F.lower(F.trim(F.col(column))), 256))
    newest = Window.partitionBy("id").orderBy(F.col("updated_at").desc(), F.col("_run_id").desc())
    return out.withColumn("_rank", F.row_number().over(newest))


manifest = latest_manifest()
run_id = manifest["run_id"] if manifest else None
results = []  # (table, check, passed, detail)


def check(table, name, passed, detail):
    results.append((table, name, bool(passed), detail))
    print(f"{'PASS' if passed else 'FAIL'}  {table}: {name}: {detail}")


check("all", "manifest present", manifest is not None,
      f"latest export run {run_id}" if manifest else f"no manifest for {run_date}")

batches = {}
now = datetime.datetime.now(datetime.timezone.utc)
for table, spec in TABLES.items():
    if manifest is None:
        break
    expected = manifest["tables"].get(table, {})
    expected_rows = int(expected.get("rows", 0))
    raw = bronze_rows(table)
    day = typed(raw, spec) if raw is not None else None
    latest = day.where(F.col("_run_id") == run_id) if day is not None else None
    rows = latest.count() if latest is not None else 0

    # Not empty, or the export says there was nothing that day (the recorded reason).
    if rows > 0:
        check(table, "not empty", True, f"{rows} rows")
    elif expected_rows == 0:
        check(table, "not empty", True, "no rows: the manifest says nothing changed that day")
    else:
        check(table, "not empty", False, f"no rows, but the manifest says {expected_rows}")
    # Totals match the manifest.
    check(table, "row count matches the manifest", rows == expected_rows, f"{rows} rows, manifest {expected_rows}")
    if rows == 0:
        continue
    if spec["amount"]:
        key = next(k for k in expected if k != "rows")
        total = latest.agg(F.sum(spec["amount"])).first()[0] or Decimal("0")
        check(table, f"sum of {spec['amount']} matches the manifest", Decimal(str(total)) == Decimal(str(expected[key])),
              f"{total} vs manifest {expected[key]}")
    # No duplicate business IDs in the export run.
    distinct = latest.select("id").distinct().count()
    check(table, "no duplicate IDs", distinct == rows, f"{rows - distinct} duplicates")
    # Required fields present.
    missing = {c: latest.where(F.col(c).isNull()).count() for c in spec["required"]}
    check(table, "required fields present", sum(missing.values()) == 0,
          ", ".join(f"{c}: {n} missing" for c, n in missing.items() if n) or "all present")
    # Every value could be read with its type (a value that cannot is a broken row, not a null).
    unreadable = {c: latest.where(F.col(c).isNull() & F.col(f"_raw_{c}").isNotNull()).count() for c in spec["columns"]}
    check(table, "values have the right type", sum(unreadable.values()) == 0,
          ", ".join(f"{c}: {n} unreadable" for c, n in unreadable.items() if n) or "all readable")
    # Values make sense: no negative amounts, known statuses, no dates in the future.
    negative = {c: latest.where(F.col(c) < 0).count() for c in spec["not_negative"]}
    check(table, "no negative amounts", sum(negative.values()) == 0,
          ", ".join(f"{c}: {n} negative" for c, n in negative.items() if n) or "none")
    unknown = latest.where(~F.col("status").isin(spec["statuses"])).count()
    check(table, "known status", unknown == 0, f"{unknown} rows with an unknown status")
    future = latest.where(F.col("updated_at") > F.lit(now + datetime.timedelta(minutes=10))).count()
    check(table, "no future updated_at", future == 0, f"{future} rows changed in the future")

    keep = [*spec["columns"], *spec["hash"].values()]
    batches[table] = day.where(F.col("_rank") == 1).select(*keep).withColumn("_loaded_at", F.current_timestamp())

# COMMAND ----------
# Record every check, then stop if one failed: silver and the report stay as they were.
checked_at = datetime.datetime.now(datetime.timezone.utc)
(
    spark.createDataFrame(
        [(run_date, run_id, checked_at, t, n, p, d) for t, n, p, d in results],
        "run_date string, export_run string, checked_at timestamp, table_name string, check_name string, passed boolean, detail string",
    )
    .write.format("delta").mode("append").saveAsTable(f"{schema}.data_checks")
)
failed = [f"{t}: {n} ({d})" for t, n, p, d in results if not p]
if failed:
    raise Exception(f"Data checks failed for {run_date}, export run {run_id}: " + "; ".join(failed))

# COMMAND ----------
for table, batch in batches.items():
    target = f"{schema}.silver_{table}"
    batch.limit(0).write.format("delta").mode("ignore").saveAsTable(target)
    batch.createOrReplaceTempView("day_batch")
    spark.sql(f"""
        MERGE INTO {target} AS t
        USING day_batch AS s
        ON t.id = s.id
        WHEN MATCHED AND s.updated_at >= t.updated_at THEN UPDATE SET *
        WHEN NOT MATCHED THEN INSERT *
    """)
    print(f"{table}: {batch.count()} rows merged; silver now has {spark.table(target).count()} rows")
