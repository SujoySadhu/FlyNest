"""The PROD heartbeat (T3.2.3, ADR-0015).

Alertmanager in PROD sends its always-firing "Watchdog" alert to the SNS topic
trainee-30259-flynest-sns-heartbeat every minute, and SNS calls this function. The function
writes the number FlyNest/Heartbeat = 1 to CloudWatch. The CloudWatch alarm
trainee-30259-flynest-alarm-heartbeat emails us when the server runs but the number stops:
then Prometheus, Alertmanager or the cluster inside PROD is not working.
"""

import boto3

cloudwatch = boto3.client("cloudwatch")


def handler(event, context):
    cloudwatch.put_metric_data(
        Namespace="FlyNest",
        MetricData=[
            {
                "MetricName": "Heartbeat",
                "Dimensions": [{"Name": "Environment", "Value": "prod"}],
                "Value": 1,
                "Unit": "Count",
            }
        ],
    )
    return {"heartbeat": "sent"}
