# Databricks notebook source
# Gold (T4.3.2): the business report, calculated from the silver tables.
# - gold_days:             every day that passed the data checks, also days without bookings
# - gold_daily_sales:      bookings sold, revenue and refunds per day, route and fare class
# - gold_daily_rates:      per day: cancelled, refunded and expired bookings, declined payments
# - gold_flight_occupancy: how full each flight is
# All four are calculated again from the whole of silver on every run, so running a day twice, or
# rebuilding everything from the raw files, gives the same numbers. Days are Dhaka days.

# COMMAND ----------
from pyspark.sql import Window
from pyspark.sql import functions as F

dbutils.widgets.text("run_date", "")
dbutils.widgets.text("schema", "workspace.flynest_lake")

run_date = dbutils.widgets.get("run_date").strip() or "today"
schema = dbutils.widgets.get("schema")
spark.conf.set("spark.sql.session.timeZone", "UTC")  # so that dhaka_day() below is always right
print(f"Gold after the run for {run_date}")

# The export has the aircraft type, but not its number of seats. Each type has a fixed number
# (apps/flight-service/app/seed.py). A new type must be added here; until then this step fails.
SEATS_PER_AIRCRAFT = {"Boeing 737-800": 164, "ATR 72-600": 72}

for table in ["bookings", "payments", "flights"]:
    if not spark.catalog.tableExists(f"{schema}.silver_{table}"):
        # Only on an empty lakehouse, when the first days have no rows of this kind.
        dbutils.notebook.exit(f"silver_{table} does not exist yet, so there is nothing to report")

bookings = spark.table(f"{schema}.silver_bookings")
payments = spark.table(f"{schema}.silver_payments")
flights = spark.table(f"{schema}.silver_flights")


def dhaka_day(column):
    return F.to_date(F.from_utc_timestamp(F.col(column), "Asia/Dhaka"))


def percent(part, whole):
    """part of whole in percent; empty, not zero, when there is nothing to divide by."""
    return F.when(F.col(whole) > 0, F.round(F.col(part) * 100 / F.col(whole), 1))


def count_if(condition):
    return F.sum(F.when(condition, 1).otherwise(0)).cast("long")


def save(df, table):
    df.write.format("delta").mode("overwrite").option("overwriteSchema", "true").saveAsTable(f"{schema}.{table}")
    print(f"{table}: {spark.table(f'{schema}.{table}').count()} rows")


# COMMAND ----------
# The days whose latest run passed every data check.
runs = (
    spark.table(f"{schema}.data_checks")
    .groupBy("run_date", "export_run", "checked_at")
    .agg(F.min(F.col("passed").cast("int")).alias("all_passed"), F.count("*").alias("checks"))
    .withColumn("rank", F.row_number().over(Window.partitionBy("run_date").orderBy(F.col("checked_at").desc())))
)
days = runs.where("rank = 1 AND all_passed = 1").select(F.to_date("run_date").alias("day"), "export_run", "checks")
save(days, "gold_days")

# COMMAND ----------
# Sales. A sale counts on the day it was confirmed, and a refund on the day of the cancellation,
# so an old day's revenue never changes later. A hold that was never paid is not a sale.
route = F.concat_ws("-", F.trim("origin"), F.trim("destination")).alias("route")
nothing = F.lit(0).cast("decimal(12,2)")
sales = bookings.where("confirmed_at IS NOT NULL").select(
    dhaka_day("confirmed_at").alias("day"), route, "fare_class",
    F.lit(1).alias("sold"), "seats", F.col("total_bdt").alias("revenue"), nothing.alias("refund"),
)
refunds = bookings.where("cancelled_at IS NOT NULL AND refund_bdt > 0").select(
    dhaka_day("cancelled_at").alias("day"), route, "fare_class",
    F.lit(0).alias("sold"), F.lit(0).alias("seats"), nothing.alias("revenue"), F.col("refund_bdt").alias("refund"),
)
save(
    sales.unionByName(refunds).groupBy("day", "route", "fare_class").agg(
        F.sum("sold").alias("bookings_sold"),
        F.sum("seats").alias("seats_sold"),
        F.sum("revenue").alias("revenue_bdt"),
        F.sum("refund").alias("refunds_bdt"),
        (F.sum("revenue") - F.sum("refund")).alias("net_revenue_bdt"),
    ),
    "gold_daily_sales",
)

# COMMAND ----------
# Rates. Each booking belongs to the day it was made, whatever happens to it later. So yesterday's
# cancellation rate can still rise when one of yesterday's bookings is cancelled today.
made = bookings.groupBy(dhaka_day("created_at").alias("day")).agg(
    F.count("*").alias("bookings_made"),
    count_if(F.col("confirmed_at").isNotNull()).alias("bookings_paid"),
    count_if(F.col("confirmed_at").isNotNull() & (F.col("status") == "CANCELLED")).alias("paid_then_cancelled"),
    count_if(F.col("confirmed_at").isNotNull() & (F.col("refund_bdt") > 0)).alias("refunded"),
    count_if(F.col("status") == "EXPIRED").alias("holds_expired"),
)
tried = payments.groupBy(dhaka_day("created_at").alias("day")).agg(
    F.count("*").alias("payments_tried"),
    count_if(F.col("status") == "DECLINED").alias("payments_declined"),
)
all_days = days.select("day").union(made.select("day")).union(tried.select("day")).distinct()
save(
    all_days.join(made, "day", "left").join(tried, "day", "left").na.fill(0)
    .withColumn("cancellation_rate_pct", percent("paid_then_cancelled", "bookings_paid"))
    .withColumn("refund_rate_pct", percent("refunded", "bookings_paid"))
    .withColumn("hold_expiry_rate_pct", percent("holds_expired", "bookings_made"))
    .withColumn("payment_decline_rate_pct", percent("payments_declined", "payments_tried")),
    "gold_daily_rates",
)

# COMMAND ----------
# Occupancy: the seats of bookings that are confirmed now, compared with the aircraft's seats.
types = [r[0] for r in flights.select("aircraft").distinct().collect()]
unknown = [t for t in types if t not in SEATS_PER_AIRCRAFT]
if unknown:
    raise Exception(f"Gold failed for {run_date}: unknown aircraft {unknown}; add its seats to SEATS_PER_AIRCRAFT in gold.py")
seats_total = F.coalesce(*[F.when(F.col("aircraft") == t, n) for t, n in SEATS_PER_AIRCRAFT.items()])
sold = bookings.where("status = 'CONFIRMED'").groupBy(F.col("flight_id").alias("id")).agg(F.sum("seats").alias("sold"))
routes = bookings.groupBy("flight_no").agg(F.first(route, ignorenulls=True).alias("route"))
save(
    flights.join(sold, "id", "left").join(routes, "flight_no", "left").select(
        F.col("id").alias("flight_id"), "flight_no", "route", dhaka_day("departs_at").alias("departure_day"),
        "departs_at", "aircraft", "status",
        F.coalesce("sold", F.lit(0)).alias("seats_sold"), seats_total.alias("seats_total"),
    ).withColumn("occupancy_pct", percent("seats_sold", "seats_total")),
    "gold_flight_occupancy",
)
missing = sold.join(flights, "id", "left_anti").count()
if missing:
    print(f"Note: {missing} flights have bookings, but are not in the exported days, so they are not in gold_flight_occupancy")
