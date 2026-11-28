-- Lab 04: How to serve predictions with a view and a table
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part A, Step 1: Create the view
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT pipeline, start_hour, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1,
                TABLE my_dataset.tonight_runs);


-- Part A, Step 2: Read the view
SELECT * FROM my_dataset.v_duration_tonight ORDER BY start_hour;


-- Part A, Step 3: Check the view's columns
SELECT column_name, data_type
FROM my_dataset.INFORMATION_SCHEMA.COLUMNS
WHERE table_name = 'v_duration_tonight'
ORDER BY ordinal_position;


-- ====================================================================================================

-- Part B, Step 1: Compare the two versions
SELECT pipeline,
       ROUND(v1.predicted_duration_min, 1) AS v1_min,
       ROUND(v2.predicted_duration_min, 1) AS v2_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1, TABLE my_dataset.tonight_runs) AS v1
JOIN ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS v2
USING (pipeline)
ORDER BY v1.start_hour;


-- Part B, Step 2: Label version 2
ALTER MODEL my_dataset.duration_v2
SET OPTIONS (
  labels = [('version', '2')],
  description = 'Duration model with hours_after_backup and size_band; held-back MAE about 3.7 minutes'
);


-- Part B, Step 3: Point the view at version 2
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT pipeline, start_hour, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
));


-- ====================================================================================================

-- Part C, Step 1: Save tonight's predictions
CREATE OR REPLACE TABLE my_dataset.duration_predictions AS
SELECT DATE '2026-11-24' AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;


-- Part C, Step 2: Add the next night's predictions
INSERT INTO my_dataset.duration_predictions
SELECT CURRENT_DATE() AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;

CREATE OR REPLACE TABLE my_dataset.duration_predictions AS
SELECT * FROM my_dataset.duration_predictions
UNION ALL
SELECT CURRENT_DATE() AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;


-- ====================================================================================================

-- Part E, Step 1: Check one pipeline's input for drift
SELECT DATE_TRUNC(run_date, WEEK) AS week_starting,
       COUNT(*) AS runs,
       ROUND(AVG(input_gb), 3) AS avg_input_gb,
       ROUND(AVG(rows_loaded)) AS avg_rows
FROM my_dataset.pipeline_runs
WHERE pipeline = 'ads_spend' AND status = 'success' AND run_date >= '2026-09-27'
GROUP BY week_starting
ORDER BY week_starting;


-- Part E, Step 2: See what each statement processed
SELECT creation_time, statement_type,
       LEFT(REGEXP_REPLACE(query, r'\s+', ' '), 70) AS query_start,
       total_bytes_processed, total_bytes_billed
FROM `region-us`.INFORMATION_SCHEMA.JOBS_BY_USER
WHERE creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
  AND query LIKE '%my_dataset%'
ORDER BY creation_time DESC
LIMIT 20;


-- ====================================================================================================

-- Challenge: one way to do it
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT d.pipeline, d.start_hour, d.predicted_duration_min,
       s.predicted_missed_sla AS warn_missed_sla
FROM ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS d
JOIN ML.PREDICT(MODEL my_dataset.sla_v1, TABLE my_dataset.tonight_runs,
                STRUCT(0.3 AS threshold)) AS s
USING (pipeline);

SELECT * FROM my_dataset.v_duration_tonight ORDER BY start_hour;
