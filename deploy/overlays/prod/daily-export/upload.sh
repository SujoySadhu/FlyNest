#!/bin/sh
# Daily export, step 2 of 2 (T3.3.1): copy step 1's files to S3 and to the Databricks volume, then
# start the Databricks job. Runs in the aws-cli image with the PROD server's role (ADR-0016).
# Every run writes new files (run=<time>); raw files are never overwritten.
set -eu

RUN_DATE=$(cat /export/run-date)
RUN_ID=$(cat /export/run-id)

# Which AWS identity this step uses: it should be the export's own role (ADR-0016).
echo "AWS identity: $(aws sts get-caller-identity --query Arn --output text)"

echo "Copying run $RUN_ID of $RUN_DATE to s3://$BUCKET"
for table in bookings payments flights; do
  aws s3 cp "/export/$table.jsonl" "s3://$BUCKET/$table/date=$RUN_DATE/run=$RUN_ID.jsonl" --only-show-errors
done
aws s3 cp /export/manifest.json "s3://$BUCKET/manifest/date=$RUN_DATE/run=$RUN_ID.json" --only-show-errors

# The Databricks token stays inside this container: read from Parameter Store, never printed.
TOKEN=$(aws ssm get-parameter --name "$TOKEN_PARAMETER" --with-decryption --query Parameter.Value --output text)

echo "Uploading the same files to $DATABRICKS_VOLUME"
for table in bookings payments flights; do
  curl --silent --show-error --fail -X PUT \
    -H "Authorization: Bearer $TOKEN" --data-binary "@/export/$table.jsonl" \
    "$DATABRICKS_HOST/api/2.0/fs/files$DATABRICKS_VOLUME/$table/date=$RUN_DATE/run=$RUN_ID.jsonl?overwrite=false"
done
curl --silent --show-error --fail -X PUT \
  -H "Authorization: Bearer $TOKEN" --data-binary "@/export/manifest.json" \
  "$DATABRICKS_HOST/api/2.0/fs/files$DATABRICKS_VOLUME/manifest/date=$RUN_DATE/run=$RUN_ID.json?overwrite=false"

# run_date tells the job which day to process: also right when an earlier day is exported again.
echo "Starting Databricks job $DATABRICKS_JOB_ID for $RUN_DATE"
curl --silent --show-error --fail -X POST \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"job_id\": $DATABRICKS_JOB_ID, \"job_parameters\": {\"run_date\": \"$RUN_DATE\"}}" \
  "$DATABRICKS_HOST/api/2.1/jobs/run-now"
echo
echo "Export finished"
