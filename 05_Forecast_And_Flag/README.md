# Lab 05: How to forecast a series and flag a night that does not fit

**BigQuery sandbox | No API key needed | Practises: matching a use case to a model type (forecasting, anomaly detection)**

## Goal

Forecast how many rows the `web_events` pipeline should load each night, with a band around the forecast, and use
the band to find a night that does not fit. In Part D, we find that on 15 November web_events
loaded about a third of its usual rows and its status says `success`. A status check passes it; the forecast band
does not.

## What you will learn

- How to look at a time series in SQL before modelling it: its level, its weekly pattern, its gaps.
- How to train an `ARIMA_PLUS` model on one series and read what it found with `ML.ARIMA_EVALUATE`.
- How to forecast with `ML.FORECAST` and read the prediction interval (the band).
- How to flag the nights outside the band in plain SQL, and why a flag is a question rather than a verdict.
- How BigQuery's own `ML.DETECT_ANOMALIES` and the pre-trained `AI.FORECAST` do the same jobs.

## Coming from

Labs 01 to 04 predicted one run from its features. Many data engineering questions are about a series instead:
rows per night, files per hour, cost per day. This lab uses a different model type for that, and turns it into a
data quality check.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`05_lab.sql`](05_lab.sql).

**Part A: Look at the Series.** Two weeks of web_events loads, and the weekly pattern.
**Part B: Train a Forecasting Model.** `ARIMA_PLUS` on one series, the candidates it tried, and the one it chose.
**Part C: Forecast With a Band.** The forecast and its 95% band beside what really loaded, as a table and a chart.
**Part D: Flag the Nights Outside the Band.** A status check against a band check on the same 15 nights, and which
flags matter.
**Part E: Let BigQuery Flag the Nights.** `ML.DETECT_ANOMALIES` with anomaly probabilities, and
`AI.FORECAST` with no training.
**Challenge.** One model for all eight pipelines, every pipeline-night outside its band, and which flags are worth an alert.

## Checkpoints

| After | You should see |
|---|---|
| Part A | Saturday and Sunday the busiest weekdays; 31 October failed with 0 rows |
| Part B | `web_events_rows` trained on 161 nights; chosen (0, 1, 1) with drift and a `WEEKLY` season |
| Part C | On 15 November a forecast of 21.8 million, a band of 19.5 to 24.0 million, and an actual of 6,806,607 |
| Part D | Status: 15 nights of `success`. Band: five nights flagged; 15 November far below |
| Part E | `is_anomaly` true on the same five nights, 15 and 21 November at probability 1.0; TimesFM's wider band flags only 15 November |

## Before you start

[Lab 00](../00_Set_Up_BigQuery/README.md) done. This lab needs no model from earlier labs. Everything runs in a sandbox.

## Resources

- [Forecast a single time series with ARIMA_PLUS](https://docs.cloud.google.com/bigquery/docs/arima-single-time-series-forecasting-tutorial).
- [Anomaly detection overview](https://docs.cloud.google.com/bigquery/docs/anomaly-detection-overview).
- [`AI.FORECAST` and the TimesFM model](https://docs.cloud.google.com/bigquery/docs/timesfm-model).
