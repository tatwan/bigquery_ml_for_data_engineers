# Lab 05: How to forecast a series and flag a night that does not fit

## Goal

Forecast how many rows the `web_events` pipeline should load each night, with a band around the forecast, and use
the band to find a night that does not fit. A data engineer asks this question every morning: did last night's load
bring in all the data? In Part D, we find that on 15 November web_events loaded about a third of its
usual rows and its status says `success`. A status check passes it; the forecast band catches it, along with a few
ordinary nights that you learn to tell apart from it.

## What you will learn

- How to look at a time series in SQL before modelling it: its weekly pattern and its gaps.
- How to train an `ARIMA_PLUS` model on one series and read what it found with `ML.ARIMA_EVALUATE`.
- How to forecast with `ML.FORECAST` and read the prediction interval (the band).
- How to flag the nights outside the band in plain SQL, and why a flag is a question rather than a verdict.
- How to chart a forecast and its band in BigQuery Studio's Visualization tab.
- How BigQuery's own `ML.DETECT_ANOMALIES` and the pre-trained `AI.FORECAST` do the same jobs.

## Before you start

You need `my_dataset.pipeline_runs` from [Lab 00](../00_Set_Up_BigQuery/README.md). This lab trains its own model
and needs nothing from Labs 01 to 04. Everything runs in a sandbox. The SQL is also in [`05_lab.sql`](05_lab.sql).

---

## Part A: Look at the Series

Every model so far learned from many rows, each with its own features. A **time series** is different: one number per
night, and the main thing to learn from is the series' own past. Before modelling, we look at that past.

### Step 1: Look at two weeks of loads

```sql
SELECT run_date, FORMAT_DATE('%A', run_date) AS weekday, rows_loaded, status
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND run_date BETWEEN '2026-10-26' AND '2026-11-08'
ORDER BY run_date;
```

![image-20261128134101513](images/image-20261128134101513.png)

`FORMAT_DATE('%A', ...)` writes the weekday's name.

**What you should see:** 14 nights, between 14.9 and 23.1 million rows each, a little higher at the weekend. On
Saturday 31 October `status` is `failed` and `rows_loaded` is 0: a failed run wrote nothing.

### Step 2: Find the weekly pattern

```sql
SELECT FORMAT_DATE('%A', run_date) AS weekday,
       COUNT(*) AS nights,
       ROUND(AVG(rows_loaded)) AS avg_rows
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND status = 'success' AND run_date <= '2026-11-08'
GROUP BY weekday
ORDER BY avg_rows DESC;
```

![image-20261128134115051](images/image-20261128134115051.png)

**What you should see:** 7 rows, with `avg_rows` written like `1.838753E7`. That is scientific notation:
1.838753 × 10⁷, about 18.4 million. BigQuery Studio writes large FLOAT64 values this way; `ROUND` returns a FLOAT64,
so `CAST(ROUND(AVG(rows_loaded)) AS INT64)` would print the plain number.

Saturday (18.4 million) and Sunday (17.6 million) are on top; Monday to Friday are all between 14.2 and 14.5
million. Weekend clicks run about a quarter higher, so a forecast for a Sunday has to start higher than one for a
Tuesday.

**What to take into Part B:** a weekly pattern, and gaps where a run failed. We train only on successful runs up to
8 November and keep the 15 nights after it to check the forecast.

**Checkpoint A.** You can name the two busiest weekdays and say what the failed nights look like in the series.

---

## Part B: Train a Forecasting Model

`ARIMA_PLUS` is BigQuery ML's model for one time series. From the timestamps and values alone it estimates the
trend, the weekly pattern and one-off spikes, and it searches for the settings that fit best. (It can also model
yearly patterns and holidays, but those need more than a year of history, and holidays are off unless you name a
`holiday_region`.) You give it two columns: when, and how much.

### Step 1: Train the model

```sql
CREATE OR REPLACE MODEL my_dataset.web_events_rows
OPTIONS (
  model_type = 'ARIMA_PLUS',
  time_series_timestamp_col = 'run_date',
  time_series_data_col = 'rows_loaded'
) AS
SELECT run_date, rows_loaded
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND status = 'success' AND run_date <= '2026-11-08';
```

| Line | What it does |
|---|---|
| `model_type = 'ARIMA_PLUS'` | A time series model: trend, weekly pattern and spikes, plus an ARIMA model for what is left |
| `time_series_timestamp_col = 'run_date'` | The column that says when; one row per night |
| `time_series_data_col = 'rows_loaded'` | The value to forecast |
| `WHERE ... status = 'success' AND run_date <= '2026-11-08'` | 161 successful nights. The 4 failed nights are left out, so the series has 4 gaps, which `ARIMA_PLUS` fills by itself |

`rows_loaded` plays the label's part: it is the value we forecast. There are no feature columns: the series' own
past is the input.

**What you should see:** `web_events_rows` under `my_dataset`. Open it and select the **Evaluation** tab:

![image-20261128134146572](images/image-20261128134146572.png)

Each row is one **candidate** model BigQuery tried, with different ARIMA settings: 12 in all. Two columns decide
between them:

- **Log Likelihood**: how well the candidate fits the training nights. Higher (closer to zero) is better.
- **AIC**: the same fit with a penalty for every extra setting, so a more complex model must fit clearly better to
  win. Lower is better. The top candidate (0, 1, 1) has the lowest AIC, 5,052.47; the next one, (1, 1, 1), fits a
  hair better (−2,523.215 against −2,523.236) but uses one more setting, so its AIC is higher.

### Step 2: Read the chosen model

```sql
SELECT non_seasonal_p, non_seasonal_d, non_seasonal_q, has_drift,
       seasonal_periods, has_holiday_effect, has_spikes_and_dips, has_step_changes
FROM ML.ARIMA_EVALUATE(MODEL my_dataset.web_events_rows,
                       STRUCT(FALSE AS show_all_candidate_models));
```

`show_all_candidate_models` FALSE returns only the model BigQuery chose, instead of every row of the Evaluation tab.

![image-20261128134206683](images/image-20261128134206683.png)

**What you should see:** one row:

- `non_seasonal_p` 0, `non_seasonal_d` 1, `non_seasonal_q` 1: the ARIMA settings of the winning candidate. `p` is
  how many past nights it uses directly, `d` how many times it subtracts each night from the next to remove the
  trend, and `q` how many past forecast errors it uses. You do not need to set them; BigQuery searched for them.
- `has_drift` true: the series rises steadily over time, so the forecast keeps rising too. (In our run the
  Evaluation tab showed Has Drift False on its top row; when the two disagree, read the chosen model from this
  query.)
- `seasonal_periods` `WEEKLY`: the weekend pattern from Part A Step 2.
- `has_holiday_effect`, `has_spikes_and_dips` and `has_step_changes` false: no holidays modelled, no one-off values
  cleaned, no sudden change of level in the training nights.

**Checkpoint B.** `web_events_rows` exists; it chose (0, 1, 1) with drift and a `WEEKLY` season.

---

## Part C: Forecast With a Band

### Step 1: Forecast and compare with the real loads

The 15 nights after 8 November are in the run log, so we can compare the forecast with what really loaded.

```sql
SELECT DATE(f.forecast_timestamp) AS night,
       FORMAT_DATE('%a', DATE(f.forecast_timestamp)) AS day,
       ROUND(f.forecast_value) AS forecast,
       ROUND(f.prediction_interval_lower_bound) AS lower_bound,
       ROUND(f.prediction_interval_upper_bound) AS upper_bound,
       r.rows_loaded AS actual
FROM ML.FORECAST(MODEL my_dataset.web_events_rows,
                 STRUCT(15 AS horizon, 0.95 AS confidence_level)) AS f
LEFT JOIN my_dataset.pipeline_runs AS r
  ON r.pipeline = 'web_events' AND r.run_date = DATE(f.forecast_timestamp)
ORDER BY night;
```

`ML.FORECAST` returns one row per future night: the forecast and a **prediction interval**, the band within which
the model expects the real value 95% of the time (`confidence_level`). The model stores timestamps, so `DATE()`
turns `forecast_timestamp` back into a night for the join.

![image-20261128134222381](images/image-20261128134222381.png)

**What you should see:** 15 rows, 9 to 23 November, the forecast columns again in scientific notation. Weekend
nights (14, 15, 21 and 22 November) have higher forecasts, as the weekly pattern says.

Look at **15 November**, a Sunday: the forecast is 21.8 million, the band runs from 19.5 to 24.0 million, and
`actual` is 6,806,607. That night is far below the band.

### Step 2: Chart the forecast and the band

Numbers in a table hide the shape. Select the **Visualization** tab under the results, choose **Line**, `night` as
the dimension and `forecast`, `lower_bound`, `upper_bound` and `actual` as the measures:

![image-20261128134303252](images/image-20261128134303252.png)

**Read it:** the forecast (green) sits between the band's two edges, and it rises at each weekend. The actual line
(blue) follows the band on most nights and falls through the floor on 15 November. It also climbs above the band's
top on 21 November.

Hold the pointer over a night to read its four values:

![image-20261128134324081](images/image-20261128134324081.png)

On 9 November, the actual 15.25 million is just under the lower bound, 15.31 million: outside the band by about
60,000 rows. Part D finds that night too.

**What the band does not prove:** the 95% is the model's own estimate, from the training nights. If the series
changes in a way the training nights never showed (a new data source, a busier month), more nights fall outside
than 1 in 20. Part D shows that happening.

---

## Part D: Flag the Nights Outside the Band

### Step 1: Check the status column

First, the check most pipelines already have:

```sql
SELECT status, COUNT(*) AS nights
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND run_date BETWEEN '2026-11-09' AND '2026-11-23'
GROUP BY status;
```

![image-20261128134343620](images/image-20261128134343620.png)

**What you should see:** one row: `success`, 15 nights. By its status, web_events had a perfect fortnight.

### Step 2: Check against the band

```sql
SELECT DATE(f.forecast_timestamp) AS night,
       r.rows_loaded AS actual,
       ROUND(f.prediction_interval_lower_bound) AS lower_bound,
       ROUND(f.prediction_interval_upper_bound) AS upper_bound,
       r.status,
       CASE
         WHEN r.rows_loaded < f.prediction_interval_lower_bound THEN 'below the band'
         WHEN r.rows_loaded > f.prediction_interval_upper_bound THEN 'above the band'
       END AS flag
FROM ML.FORECAST(MODEL my_dataset.web_events_rows,
                 STRUCT(15 AS horizon, 0.95 AS confidence_level)) AS f
JOIN my_dataset.pipeline_runs AS r
  ON r.pipeline = 'web_events' AND r.run_date = DATE(f.forecast_timestamp)
WHERE r.rows_loaded NOT BETWEEN f.prediction_interval_lower_bound AND f.prediction_interval_upper_bound
ORDER BY night;
```

The `WHERE` keeps only nights outside the band, and the `CASE` says on which side.

![image-20261128134357466](images/image-20261128134357466.png)

**What you should see:** five nights, every one with `status` `success`:

| night | flag | How far outside the band |
|---|---|---|
| 9 Nov | below | about 60,000 rows under 15.31 million |
| 15 Nov | below | about 12.7 million under 19.53 million |
| 18 Nov | above | about 470,000 rows over 19.74 million |
| 21 Nov | above | about 3.3 million over 25.38 million |
| 23 Nov | above | about 50,000 rows over 20.34 million |

**Read it:** a 95% band should leave about 1 night in 20 outside, less than one of these 15. Five means the band is
too narrow for these nights, which are busier than the training nights. So the flags are not equal:

- 9, 18 and 23 November are just outside: ordinary variation.
- 21 November is a busy Saturday, the largest load in the log. Someone checks it and finds nothing wrong.
- **15 November is the problem.** The run reported success and wrote 6.8 million rows, about a third of a normal
  Sunday. Every report on web traffic for that day was two thirds short, and no alert fired.

A count check against a forecast band catches a **silent partial load**; a status check cannot, because nothing
failed. A flag is a question, not a verdict, and how far outside the band a night falls tells you which flag to
check first.

**Key lesson:** `status = 'success'` says the job ran. It does not say the data arrived. Checking the volume against
what the series' own history predicts is anomaly detection you can write in SQL.

**In production:** the model trains on the history up to yesterday, nightly or weekly, and the check runs after each
load against that night's forecast. That is two scheduled statements, the retrain and the check, in the pipeline tool you already use. Retraining each
night also keeps the band close to the latest level, which this model, trained two weeks before these nights, is
missing.

**Checkpoint D.** Five nights flagged, all with `status` `success`; 15 November the one far below the band, and one
sentence on why the status check missed it.

---

## Part E: Let BigQuery Flag the Nights

Parts C and D built the band check by hand. BigQuery has a function that does it, and a pre-trained model that
forecasts with no training at all. Both run in a sandbox. In a billed project, Google charges every
`ML.DETECT_ANOMALIES` query and bills `AI.FORECAST` at the prediction rate; on data this size the cost is tiny.

### Step 1: Detect anomalies with the same model

```sql
SELECT run_date, rows_loaded, is_anomaly, ROUND(anomaly_probability, 3) AS anomaly_probability
FROM ML.DETECT_ANOMALIES(MODEL my_dataset.web_events_rows,
  STRUCT(0.95 AS anomaly_prob_threshold),
  (SELECT run_date, rows_loaded
   FROM my_dataset.pipeline_runs
   WHERE pipeline = 'web_events' AND status = 'success' AND run_date > '2026-11-08'))
ORDER BY run_date;
```

`ML.DETECT_ANOMALIES` does Part D's check for you: it compares each new value with the model's band and returns
`is_anomaly`. `anomaly_prob_threshold` plays the role of `confidence_level`.

![image-20261128134425420](images/image-20261128134425420.png)

**What you should see:** 15 rows. `run_date` comes back as a TIMESTAMP and `rows_loaded` as a FLOAT64, because the
function returns the series in the model's own types. `is_anomaly` is true on the same five nights Part D flagged:
9, 15, 18, 21 and 23 November.

`anomaly_probability` adds what Part D's flag did not have: a measure of how unusual each night is. A night is an
anomaly when its probability is above the threshold, 0.95. The three marginal nights sit just above it (0.956,
0.982 and 0.955); 15 and 21 November are at 1.0. Run the query again with `STRUCT(0.99 AS anomaly_prob_threshold)`
and, from these probabilities, only 15 and 21 November stay flagged.

### Step 2: Forecast without training

```sql
SELECT forecast_timestamp, ROUND(forecast_value) AS forecast,
       ROUND(prediction_interval_lower_bound) AS lower_bound,
       ROUND(prediction_interval_upper_bound) AS upper_bound,
       ai_forecast_status
FROM AI.FORECAST(
  (SELECT run_date, rows_loaded
   FROM my_dataset.pipeline_runs
   WHERE pipeline = 'web_events' AND status = 'success' AND run_date <= '2026-11-08'),
  data_col => 'rows_loaded',
  timestamp_col => 'run_date',
  horizon => 15,
  confidence_level => 0.95);
```

`AI.FORECAST` uses TimesFM, a forecasting model Google trained in advance on many time series. There is no `CREATE
MODEL`: you pass the history in the query and get a forecast back.

![image-20261128134505944](images/image-20261128134505944.png)

**What you should see:** 15 rows with a forecast and a band, and `ai_forecast_status` empty, which means it worked.

Compare 15 November with `web_events_rows` from Part C:

| Model | Forecast | Band |
|---|---:|---|
| `ARIMA_PLUS` (`web_events_rows`) | 21.8 million | 19.5 to 24.0 million |
| TimesFM (`AI.FORECAST`) | 21.8 million | 16.9 to 27.4 million |

The two forecasts agree almost exactly; TimesFM's band is about twice as wide. Check the actual loads against it and
**only 15 November falls outside**: the three nights just outside the `ARIMA_PLUS` band (9, 18 and 23 November),
and the busy 21 November (28.64 million against a top of 28.75), are all inside TimesFM's band. A wider band raises fewer flags and still
catches the partial load. A narrower band catches smaller problems and raises more false alarms: the same trade as
the threshold in Lab 02.

**When to use which:** `ARIMA_PLUS` trains on your series, tells you what it found (Part B), and is stored as a
model you can reuse in a view or in `ML.DETECT_ANOMALIES`. `AI.FORECAST` needs no training and suits many short
series, or a first look at a new one. Check Google's page for its current status and pricing before you build on
it.

---

## What you can do now

- Look at a time series in SQL before modelling it: weekday pattern, level, gaps.
- Train `ARIMA_PLUS` on one series and read its chosen settings with `ML.ARIMA_EVALUATE`.
- Forecast with `ML.FORECAST` and read the prediction interval.
- Flag nights outside the band with a `CASE` in plain SQL, and treat a flag as a question.
- Use `ML.DETECT_ANOMALIES` and `AI.FORECAST` for the same jobs.

## Challenge

`ARIMA_PLUS` can forecast many series in one model: add `time_series_id_col = 'pipeline'` and pass all eight
pipelines. Train `rows_per_pipeline` on every pipeline's successful nights up to 8 November, forecast 15 nights, and
flag every pipeline-night outside its band. How many pipeline-nights are flagged, how many of them are real
problems, and how would you cut the flags down to the ones worth an alert?

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
CREATE OR REPLACE MODEL my_dataset.rows_per_pipeline
OPTIONS (
  model_type = 'ARIMA_PLUS',
  time_series_timestamp_col = 'run_date',
  time_series_data_col = 'rows_loaded',
  time_series_id_col = 'pipeline'
) AS
SELECT run_date, pipeline, rows_loaded
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date <= '2026-11-08';

SELECT f.pipeline, DATE(f.forecast_timestamp) AS night, r.rows_loaded AS actual,
       ROUND(f.prediction_interval_lower_bound) AS lower_bound,
       ROUND(f.prediction_interval_upper_bound) AS upper_bound
FROM ML.FORECAST(MODEL my_dataset.rows_per_pipeline,
                 STRUCT(15 AS horizon, 0.95 AS confidence_level)) AS f
JOIN my_dataset.pipeline_runs AS r
  ON r.pipeline = f.pipeline AND r.run_date = DATE(f.forecast_timestamp)
WHERE r.status = 'success'
  AND r.rows_loaded NOT BETWEEN f.prediction_interval_lower_bound AND f.prediction_interval_upper_bound
ORDER BY f.pipeline, night;
```

`ML.FORECAST` returns a `pipeline` column when the model has a `time_series_id_col`, so the join matches each
forecast to its own pipeline.

![image-20261128134916457](images/image-20261128134916457.png)

**What we got:** 22 flagged pipeline-nights (the screenshot shows the first 18). Every pipeline but customers_cdc
has at least one; orders_to_lake alone has 7, on both sides of its band. Only one is a planted problem: web_events
on 15 November. ads_spend's two flags are above its band, most likely because its level doubled on 25 October, two
weeks before the training cut-off, and its model has not fully caught up.

The arithmetic explains the rest. Eight pipelines over 15 nights is about 120 checks; at 95%, about 6 would fall
outside by chance even with a perfect band. 22 means several bands are too narrow, orders_to_lake's most of all: its
loads swing from 1.8 to 6.8 million rows in these nights.

Three ways to cut the flags to the ones worth an alert:

- **Rank by size.** Add `ROUND((r.rows_loaded - f.forecast_value) / f.forecast_value, 2) AS change_vs_forecast` and
  order by its absolute value. web_events on 15 November, about 70% below its forecast, should top the list.
- **Flag only drops.** A load far below its forecast is missing data; one above it is usually a busy night. Keep
  `rows_loaded < prediction_interval_lower_bound`.
- **Use `ML.DETECT_ANOMALIES` with a higher threshold:** Part E showed that 0.99 keeps only the nights far
  outside.

</details>

## Clean up

```sql
DROP MODEL IF EXISTS my_dataset.rows_per_pipeline;
```

Keep `web_events_rows` if you want to repeat the checks; nothing later depends on it.

## Resources

- [Forecast a single time series with ARIMA_PLUS](https://docs.cloud.google.com/bigquery/docs/arima-single-time-series-forecasting-tutorial)
  and [many time series with one query](https://docs.cloud.google.com/bigquery/docs/arima-multiple-time-series-forecasting-tutorial).
- [The `CREATE MODEL` statement for time series](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-create-time-series).
- [Anomaly detection overview](https://docs.cloud.google.com/bigquery/docs/anomaly-detection-overview) and
  [`ML.DETECT_ANOMALIES`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-detect-anomalies).
- [`AI.FORECAST` and the TimesFM model](https://docs.cloud.google.com/bigquery/docs/timesfm-model).
