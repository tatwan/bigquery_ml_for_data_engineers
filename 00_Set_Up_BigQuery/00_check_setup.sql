-- Lab 00: create the dataset, then (after loading the two CSV files) check the setup.
-- Run each statement on its own in BigQuery Studio. The guide is README.md in this folder.

-- Step 2: the dataset, in the US multi-region.
CREATE SCHEMA IF NOT EXISTS my_dataset OPTIONS (location = 'US');

-- Steps 4 and 5 load the files in the console (Create table > Upload, Auto detect ticked).
-- Only if check 5 fails: load again with Auto detect off, these schemas in "Edit as text", Header rows to skip: 1.
--   pipeline_runs: run_date:DATE,pipeline:STRING,source_type:STRING,started_at:TIMESTAMP,start_hour:FLOAT,rows_loaded:INTEGER,input_gb:FLOAT,retries:INTEGER,duration_min:FLOAT,finished_at:TIMESTAMP,missed_sla:BOOLEAN,status:STRING,error_message:STRING
--   tonight_runs:  run_date:DATE,pipeline:STRING,source_type:STRING,start_hour:FLOAT,input_gb:FLOAT

-- Step 6: seven checks; every row should show the green tick.
SELECT check_name, IF(passed, '✅', '❌') AS result, found
FROM (
  SELECT 1 AS n, 'pipeline_runs has 1,440 rows' AS check_name,
         COUNT(*) = 1440 AS passed, CAST(COUNT(*) AS STRING) AS found
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 2, '8 pipelines over 180 nights',
         COUNT(DISTINCT pipeline) = 8 AND COUNT(DISTINCT run_date) = 180,
         FORMAT('%d pipelines, %d nights', COUNT(DISTINCT pipeline), COUNT(DISTINCT run_date))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 3, 'nights from 2026-05-28 to 2026-11-23',
         MIN(run_date) = '2026-05-28' AND MAX(run_date) = '2026-11-23',
         FORMAT('%t to %t', MIN(run_date), MAX(run_date))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 4, '30 failed runs, 90 missed the SLA, 30 have no input_gb',
         COUNTIF(status = 'failed') = 30 AND COUNTIF(missed_sla) = 90 AND COUNTIF(input_gb IS NULL) = 30,
         FORMAT('%d failed, %d missed, %d no size',
                COUNTIF(status = 'failed'), COUNTIF(missed_sla), COUNTIF(input_gb IS NULL))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 5, 'run_date is a DATE and started_at a TIMESTAMP',
         LOGICAL_AND((column_name = 'run_date' AND data_type = 'DATE')
                  OR (column_name = 'started_at' AND data_type = 'TIMESTAMP')),
         STRING_AGG(column_name || ' ' || data_type, ', ')
  FROM my_dataset.INFORMATION_SCHEMA.COLUMNS
  WHERE table_name = 'pipeline_runs' AND column_name IN ('run_date', 'started_at')
  UNION ALL
  SELECT 6, 'tonight_runs has 8 rows', COUNT(*) = 8, CAST(COUNT(*) AS STRING)
  FROM my_dataset.tonight_runs
  UNION ALL
  SELECT 7, 'the public penguins table is readable', COUNT(*) = 344, CAST(COUNT(*) AS STRING)
  FROM `bigquery-public-data.ml_datasets.penguins`
)
ORDER BY n;
