-- Lab 02: How to evaluate a model honestly
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part A, Step 1: Count the four outcomes
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, TRUE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, TRUE),
    (6, FALSE, FALSE), (7, FALSE, TRUE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) AS caught,
  COUNTIF(rained AND NOT forecast_rain) AS missed,
  COUNTIF(NOT rained AND forecast_rain) AS false_alarm,
  COUNTIF(NOT rained AND NOT forecast_rain) AS quiet
FROM forecasts;


-- Part A, Step 2: Turn the counts into precision, recall and accuracy
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, TRUE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, TRUE),
    (6, FALSE, FALSE), (7, FALSE, TRUE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) / COUNTIF(forecast_rain) AS precision,
  COUNTIF(rained AND forecast_rain) / COUNTIF(rained) AS recall,
  COUNTIF(rained = forecast_rain) / COUNT(*) AS accuracy
FROM forecasts;


-- Part A, Step 3: Score a forecaster who never says rain
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, FALSE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, FALSE),
    (6, FALSE, FALSE), (7, FALSE, FALSE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) / COUNTIF(rained) AS recall,
  COUNTIF(rained = forecast_rain) / COUNT(*) AS accuracy
FROM forecasts;


-- ====================================================================================================

-- Part B, Step 1: Split the nights by date
SELECT
  run_date >= '2026-10-19' AS held_back,
  COUNT(DISTINCT run_date) AS nights,
  COUNTIF(status = 'success') AS successful_runs
FROM my_dataset.pipeline_runs
GROUP BY held_back;


-- Part B, Step 2: Train on the earlier nights
CREATE OR REPLACE MODEL my_dataset.duration_v1
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';


-- Part B, Step 3: Score on the held-back nights
SELECT ROUND(mean_absolute_error,2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v1, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));


-- ====================================================================================================

-- Part C: Compare With a Simple Baseline
SELECT ROUND(AVG(ABS(r.duration_min - h.avg_min)),2) AS baseline_mae
FROM my_dataset.pipeline_runs AS r
JOIN (
  SELECT pipeline, AVG(duration_min) AS avg_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date < '2026-10-19'
  GROUP BY pipeline
) AS h USING (pipeline)
WHERE r.status = 'success' AND r.run_date >= '2026-10-19';


-- ====================================================================================================

-- Part D, Step 1: Count how often a run is late
SELECT
  run_date >= '2026-10-19' AS held_back,
  COUNT(*) AS runs,
  COUNTIF(missed_sla) AS missed_sla,
  ROUND(COUNTIF(missed_sla) / COUNT(*), 3) AS share_missed
FROM my_dataset.pipeline_runs
GROUP BY held_back;


-- Part D, Step 2: Score a rule that always says "on time"
SELECT ROUND(COUNTIF(NOT missed_sla) / COUNT(*), 3) AS accuracy_if_always_on_time
FROM my_dataset.pipeline_runs
WHERE run_date >= '2026-10-19';


-- Part D, Step 3: Train the SLA model
CREATE OR REPLACE MODEL my_dataset.sla_v1
OPTIONS (
  model_type = 'LOGISTIC_REG',
  input_label_cols = ['missed_sla'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, missed_sla
FROM my_dataset.pipeline_runs
WHERE run_date < '2026-10-19';


-- Part D, Step 5: Score it on the held-back nights
SELECT precision, recall, accuracy, roc_auc
FROM ML.EVALUATE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
));


-- ====================================================================================================

-- Part E, Step 1: Score the same model at 0.3
SELECT precision, recall, accuracy
FROM ML.EVALUATE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
), STRUCT(0.3 AS threshold));


-- Part E, Step 2: Count the four outcomes at both thresholds
SELECT t AS threshold,
       COUNTIF(missed_sla AND predicted_missed_sla) AS caught,
       COUNTIF(missed_sla AND NOT predicted_missed_sla) AS missed,
       COUNTIF(NOT missed_sla AND predicted_missed_sla) AS false_alarm,
       COUNTIF(NOT missed_sla AND NOT predicted_missed_sla) AS quiet
FROM (
  SELECT 0.5 AS t, missed_sla, predicted_missed_sla
  FROM ML.PREDICT(MODEL my_dataset.sla_v1,
    (SELECT pipeline, input_gb, start_hour, missed_sla
     FROM my_dataset.pipeline_runs WHERE run_date >= '2026-10-19'),
    STRUCT(0.5 AS threshold))
  UNION ALL
  SELECT 0.3, missed_sla, predicted_missed_sla
  FROM ML.PREDICT(MODEL my_dataset.sla_v1,
    (SELECT pipeline, input_gb, start_hour, missed_sla
     FROM my_dataset.pipeline_runs WHERE run_date >= '2026-10-19'),
    STRUCT(0.3 AS threshold))
)
GROUP BY t
ORDER BY t DESC;


-- ====================================================================================================

-- Challenge: one way to do it
SELECT *
FROM ML.CONFUSION_MATRIX(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
), STRUCT(0.3 AS threshold));

SELECT threshold, true_positives, false_negatives, false_positives
FROM ML.ROC_CURVE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
))
WHERE false_negatives = 0
ORDER BY threshold DESC
LIMIT 1;
