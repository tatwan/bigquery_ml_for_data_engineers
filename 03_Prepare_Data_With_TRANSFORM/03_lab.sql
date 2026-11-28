-- Lab 03: How to prepare data with TRANSFORM
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part A, Step 1: Read the training columns
SELECT input, min, max, ROUND(mean, 3) AS mean, null_count, category_count
FROM ML.FEATURE_INFO(MODEL my_dataset.duration_v1);


-- ====================================================================================================

-- Part B, Step 1: Fill a missing value
SELECT km, ML.IMPUTER(km, 'mean') OVER () AS km_filled
FROM UNNEST([2.0, 4.0, CAST(NULL AS FLOAT64), 6.0, 8.0]) AS km;


-- Part B, Step 2: Scale to the range 0 to 1
SELECT km, ML.MIN_MAX_SCALER(km) OVER () AS km_scaled
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;


-- Part B, Step 3: Make bands with cut points you choose
SELECT km, ML.BUCKETIZE(km, [3, 6]) AS km_band
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;


-- Part B, Step 4: Make bands with cut points from the data
SELECT km, ML.QUANTILE_BUCKETIZE(km, 2) OVER () AS km_half
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;


-- ====================================================================================================

-- Part C: Find Where the Model Makes Big Errors
SELECT
  start_hour >= 3 AS started_after_3am,
  COUNT(*) AS runs,
  ROUND(AVG(duration_min - predicted_duration_min), 1) AS avg_error_min,
  ROUND(AVG(ABS(duration_min - predicted_duration_min)), 1) AS mae_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
))
GROUP BY started_after_3am
ORDER BY started_after_3am;


-- ====================================================================================================

-- Part D, Step 1: Train `duration_v2`
CREATE OR REPLACE MODEL my_dataset.duration_v2
TRANSFORM (
  pipeline, input_gb, start_hour, duration_min,
  GREATEST(start_hour - 3, 0) AS hours_after_backup,
  ML.QUANTILE_BUCKETIZE(input_gb, 4) OVER () AS size_band
)
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';


-- Part D, Step 2: See the features for tonight's runs
SELECT pipeline, input_gb, start_hour, hours_after_backup, size_band
FROM ML.TRANSFORM(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
))
ORDER BY input_gb;


-- Part D, Step 3: Score version 2
SELECT ROUND(mean_absolute_error, 2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v2, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));


-- ====================================================================================================

-- Part E, Step 1: Run the same function over different rows
SELECT 'all four trips' AS rows_scaled, km, ML.MIN_MAX_SCALER(km) OVER () AS km_scaled
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km
UNION ALL
SELECT 'two short trips', km, ML.MIN_MAX_SCALER(km) OVER ()
FROM UNNEST([2.0, 4.0]) AS km
ORDER BY rows_scaled, km;


-- Part E, Step 2: Compare tonight's bands with the model's bands
SELECT t.pipeline, t.input_gb,
       CONCAT('bin_', CAST(NTILE(4) OVER (ORDER BY t.input_gb) AS STRING)) AS band_from_tonight,
       m.size_band AS band_from_training
FROM my_dataset.tonight_runs AS t
JOIN ML.TRANSFORM(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS m USING (pipeline)
ORDER BY t.input_gb;


-- ====================================================================================================

-- Challenge: one way to do it
CREATE OR REPLACE MODEL my_dataset.duration_trees
OPTIONS (
  model_type = 'BOOSTED_TREE_REGRESSOR',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';

SELECT mean_absolute_error, r2_score
FROM ML.EVALUATE(MODEL my_dataset.duration_trees, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));


-- ====================================================================================================

-- Clean up
DROP MODEL IF EXISTS my_dataset.duration_trees;
