#!/bin/sh
# Database backup, step 2 of 2 (T4.1.1, ADR-0017): copy the five dumps to the backup bucket with the
# backup job's own role, which may only add files under pg/. The bucket removes dumps after 7 days.
set -eu

RUN_ID=$(cat /backup/run-id)
echo "AWS identity: $(aws sts get-caller-identity --query Arn --output text)"
for db in auth flights bookings payments notifications; do
  aws s3 cp "/backup/$db.dump" "s3://$BUCKET/pg/$db/$RUN_ID.dump" --only-show-errors
  echo "s3://$BUCKET/pg/$db/$RUN_ID.dump"
done
echo "Backup finished"
