-- Catch-up for Lab 04: trains duration_v1 (Lab 02 Part B), duration_v2 (Lab 03 Part D)
-- and sla_v1 (Lab 02 Part D, used by the challenge), exactly as those labs do.
-- Needs my_dataset.pipeline_runs from Lab 00. Runs in a sandbox; run the statements one at a time or as one script.

CREATE OR REPLACE MODEL my_dataset.duration_v1
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';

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

CREATE OR REPLACE MODEL my_dataset.sla_v1
OPTIONS (
  model_type = 'LOGISTIC_REG',
  input_label_cols = ['missed_sla'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, missed_sla
FROM my_dataset.pipeline_runs
WHERE run_date < '2026-10-19';
