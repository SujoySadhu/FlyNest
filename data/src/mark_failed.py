# Databricks notebook source
# The last step of a failed run (T4.3.3). Databricks judges a run by its last steps, so a run whose
# alert was sent well would count as a success. This step fails on purpose, so the run stays red.
raise Exception("This run failed: see the first red step")
