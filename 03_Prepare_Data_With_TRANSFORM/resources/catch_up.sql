-- Catch-up for Lab 03: trains duration_v1 exactly as Lab 02 Part B does.
-- Needs my_dataset.pipeline_runs from Lab 00. Runs in a sandbox.

CREATE OR REPLACE MODEL my_dataset.duration_v1
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';
