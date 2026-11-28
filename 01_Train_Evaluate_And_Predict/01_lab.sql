-- Lab 01: How to train, evaluate and predict with BigQuery ML
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part A, Step 1: Look at the rows the model will learn from
SELECT species, island, culmen_length_mm, culmen_depth_mm, flipper_length_mm, sex, body_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
LIMIT 5;

SELECT species, COUNT(*) AS penguins, ROUND(AVG(body_mass_g)) AS avg_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
GROUP BY species;


-- Part A, Step 2: Train a linear regression model
CREATE OR REPLACE MODEL my_dataset.penguins_weight
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['body_mass_g']
) AS
SELECT species, island, culmen_length_mm, culmen_depth_mm, flipper_length_mm, sex, body_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
WHERE body_mass_g IS NOT NULL;


-- Part A, Step 3: Read the model's score
SELECT *
FROM ML.EVALUATE(MODEL my_dataset.penguins_weight);


-- Part A, Step 4: Predict the weight of two penguins
SELECT species, sex, flipper_length_mm, ROUND(predicted_body_mass_g) AS predicted_g
FROM ML.PREDICT(MODEL my_dataset.penguins_weight, (
  SELECT 'Gentoo penguin (Pygoscelis papua)' AS species, 'Biscoe' AS island,
         50.0 AS culmen_length_mm, 15.0 AS culmen_depth_mm, 220.0 AS flipper_length_mm, 'MALE' AS sex
  UNION ALL
  SELECT 'Adelie Penguin (Pygoscelis adeliae)', 'Torgersen', 38.0, 18.0, 190.0, 'FEMALE'
));


-- ====================================================================================================

-- Part B, Step 1: Look at one night
SELECT pipeline, start_hour, input_gb, rows_loaded, retries, duration_min, status
FROM my_dataset.pipeline_runs
WHERE run_date = '2026-11-23'
ORDER BY start_hour;


-- Part B, Step 2: Sort the columns into "known before the run" and "written by the run"
SELECT * FROM my_dataset.tonight_runs ORDER BY start_hour;


-- ====================================================================================================

-- Part C, Step 1: Train `duration_v0`
CREATE OR REPLACE MODEL my_dataset.duration_v0
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min']
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';


-- Part C, Step 2: Read its score
SELECT ROUND(mean_absolute_error, 2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v0);


-- ====================================================================================================

-- Part D: Read What the Model Learned
SELECT processed_input, ROUND(weight, 1) AS weight
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0);

SELECT *
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0);

SELECT cw.category AS pipeline, ROUND(cw.weight, 1) AS weight
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0), UNNEST(category_weights) AS cw
WHERE processed_input = 'pipeline'
ORDER BY weight DESC;


-- ====================================================================================================

-- Part E, Step 1: Predict a duration for each run
SELECT pipeline, start_hour, input_gb, ROUND(predicted_duration_min, 1) AS predicted_min
FROM ML.PREDICT(MODEL my_dataset.duration_v0, TABLE my_dataset.tonight_runs)
ORDER BY start_hour;


-- Part E, Step 2: Turn durations into finish times
SELECT pipeline,
       TIME_ADD(TIME '00:00:00',
                INTERVAL CAST(ROUND(start_hour * 60 + predicted_duration_min) AS INT64) MINUTE) AS predicted_finish
FROM ML.PREDICT(MODEL my_dataset.duration_v0, TABLE my_dataset.tonight_runs)
ORDER BY predicted_finish DESC;


-- ====================================================================================================

-- Part F, Step 1: Train a model with the two extra columns
CREATE OR REPLACE MODEL my_dataset.duration_leaky
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min']
) AS
SELECT pipeline, input_gb, start_hour, rows_loaded, retries, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';

SELECT mean_absolute_error, r2_score
FROM ML.EVALUATE(MODEL my_dataset.duration_leaky);


-- Part F, Step 2: Predict tonight with it
SELECT pipeline, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_leaky, TABLE my_dataset.tonight_runs);


-- ====================================================================================================

-- Challenge: one way to do it
CREATE OR REPLACE MODEL my_dataset.duration_by_source
OPTIONS (model_type = 'LINEAR_REG', input_label_cols = ['duration_min']) AS
SELECT source_type, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';

SELECT mean_absolute_error, r2_score FROM ML.EVALUATE(MODEL my_dataset.duration_by_source);

SELECT pipeline, source_type, ROUND(predicted_duration_min, 1) AS predicted_min
FROM ML.PREDICT(MODEL my_dataset.duration_by_source, TABLE my_dataset.tonight_runs)
ORDER BY start_hour;


-- ====================================================================================================

-- Clean up
DROP MODEL IF EXISTS my_dataset.penguins_weight;
DROP MODEL IF EXISTS my_dataset.duration_leaky;
DROP MODEL IF EXISTS my_dataset.duration_by_source;
