# Databricks notebook source
# Data path test (T1.3.1): read every booking file in the raw volume and count the rows.
# The count must equal the number of lines in the export uploaded to S3 and to the volume.

df = spark.read.json("/Volumes/workspace/flynest/raw/bookings/")
print("rows:", df.count())
