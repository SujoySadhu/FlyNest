# Planted bad day (T4.3.1 data-check test)

A made-up export for 19 Dec 2026 (a Saturday, when PROD is off, so no real export exists that day). It holds one
booking with a **negative amount** and a manifest that agrees with it, so only the check "no negative amounts"
fails. Running the pipeline for 2026-12-19 must stop before silver changes.

Upload (WSL, from this folder), then run the job for that day. Create the two folders first and give the
full target path with the file name: `fs cp` does not create folders, and copying to a folder name that does
not exist creates a file with that name instead.

    databricks fs mkdir dbfs:/Volumes/workspace/flynest/raw/bookings/date=2026-12-19 --profile flynest
    databricks fs mkdir dbfs:/Volumes/workspace/flynest/raw/manifest/date=2026-12-19 --profile flynest
    databricks fs cp run=20261219T103000Z.jsonl dbfs:/Volumes/workspace/flynest/raw/bookings/date=2026-12-19/run=20261219T103000Z.jsonl --profile flynest
    databricks fs cp run=20261219T103000Z.json dbfs:/Volumes/workspace/flynest/raw/manifest/date=2026-12-19/run=20261219T103000Z.json --profile flynest
    databricks bundle run daily_pipeline --params run_date=2026-12-19 --profile flynest
