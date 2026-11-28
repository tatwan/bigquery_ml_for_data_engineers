-- Lab 05: How to forecast a series and flag a night that does not fit
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part A, Step 1: Look at two weeks of loads
SELECT run_date, FORMAT_DATE('%A', run_date) AS weekday, rows_loaded, status
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND run_date BETWEEN '2026-10-26' AND '2026-11-08'
ORDER BY run_date;


-- Part A, Step 2: Find the weekly pattern
SELECT FORMAT_DATE('%A', run_date) AS weekday,
       COUNT(*) AS nights,
       ROUND(AVG(rows_loaded)) AS avg_rows
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND status = 'success' AND run_date <= '2026-11-08'
GROUP BY weekday
ORDER BY avg_rows DESC;


-- ====================================================================================================

-- Part B, Step 1: Train the model
CREATE OR REPLACE MODEL my_dataset.web_events_rows
OPTIONS (
  model_type = 'ARIMA_PLUS',
  time_series_timestamp_col = 'run_date',
  time_series_data_col = 'rows_loaded'
) AS
SELECT run_date, rows_loaded
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND status = 'success' AND run_date <= '2026-11-08';


-- Part B, Step 2: Read the chosen model
SELECT non_seasonal_p, non_seasonal_d, non_seasonal_q, has_drift,
       seasonal_periods, has_holiday_effect, has_spikes_and_dips, has_step_changes
FROM ML.ARIMA_EVALUATE(MODEL my_dataset.web_events_rows,
                       STRUCT(FALSE AS show_all_candidate_models));


-- ====================================================================================================

-- Part C, Step 1: Forecast and compare with the real loads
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


-- ====================================================================================================

-- Part D, Step 1: Check the status column
SELECT status, COUNT(*) AS nights
FROM my_dataset.pipeline_runs
WHERE pipeline = 'web_events' AND run_date BETWEEN '2026-11-09' AND '2026-11-23'
GROUP BY status;


-- Part D, Step 2: Check against the band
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


-- ====================================================================================================

-- Part E, Step 1: Detect anomalies with the same model
SELECT run_date, rows_loaded, is_anomaly, ROUND(anomaly_probability, 3) AS anomaly_probability
FROM ML.DETECT_ANOMALIES(MODEL my_dataset.web_events_rows,
  STRUCT(0.95 AS anomaly_prob_threshold),
  (SELECT run_date, rows_loaded
   FROM my_dataset.pipeline_runs
   WHERE pipeline = 'web_events' AND status = 'success' AND run_date > '2026-11-08'))
ORDER BY run_date;


-- Part E, Step 2: Forecast without training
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


-- ====================================================================================================

-- Challenge: one way to do it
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


-- ====================================================================================================

-- Clean up
DROP MODEL IF EXISTS my_dataset.rows_per_pipeline;
