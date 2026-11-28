-- Bonus lab: How to classify error messages with Gemini in SQL
-- Every statement of GUIDE.md, in order. Run one statement at a time and compare the result with the
-- guide's "What you should see". The dataset is my_dataset, in the project selected in BigQuery Studio.

-- ====================================================================================================

-- Part B: Ask Gemini About One Error Message First
SELECT error_message,
       AI.GENERATE(
         CONCAT('In one sentence, what most likely caused this data pipeline error? ', error_message)
       ) AS answer
FROM my_dataset.pipeline_runs
WHERE status = 'failed'
ORDER BY run_date
LIMIT 1;


-- ====================================================================================================

-- Part C: Get Typed Columns Back With output_schema
SELECT error_message,
       AI.GENERATE(
         CONCAT('Classify this pipeline error: ', error_message),
         output_schema => 'cause STRING, retry_helps BOOL, first_step STRING'
       ).* EXCEPT (full_response, status)
FROM my_dataset.pipeline_runs
WHERE status = 'failed';

SELECT cause, COUNT(*) AS runs
FROM (
  SELECT AI.GENERATE(
           CONCAT('Classify this pipeline error: ', error_message),
           output_schema => 'cause STRING, retry_helps BOOL, first_step STRING'
         ).cause AS cause
  FROM my_dataset.pipeline_runs
  WHERE status = 'failed'
)
GROUP BY cause
ORDER BY runs DESC;


-- ====================================================================================================

-- Part D: Describe the Allowed Values and Count by Cause
SELECT cause, COUNT(*) AS runs
FROM (
  SELECT AI.GENERATE(
           CONCAT('This error came from a nightly data pipeline. Classify it. Error: ', error_message),
           output_schema => """
             cause STRING OPTIONS(description = 'one of: timeout, rate limit, expired credentials, schema change, out of memory, duplicate key, empty file, other'),
             retry_helps BOOL OPTIONS(description = 'true if running the same job again is likely to succeed'),
             first_step STRING OPTIONS(description = 'the first thing the on-call engineer should check, in under 12 words')
           """
         ).cause AS cause
  FROM my_dataset.pipeline_runs
  WHERE status = 'failed'
)
GROUP BY cause
ORDER BY runs DESC;


-- ====================================================================================================

-- Part E, Step 1: Store the classification once
CREATE OR REPLACE TABLE my_dataset.failed_run_causes AS
SELECT run_date, pipeline, error_message,
       ai.cause, ai.retry_helps, ai.first_step, ai.status AS ai_status, ai.full_response
FROM (
  SELECT run_date, pipeline, error_message,
         AI.GENERATE(
           CONCAT('This error came from a nightly data pipeline. Classify it. Error: ', error_message),
           output_schema => """
             cause STRING OPTIONS(description = 'one of: timeout, rate limit, expired credentials, schema change, out of memory, duplicate key, empty file, other'),
             retry_helps BOOL OPTIONS(description = 'true if running the same job again is likely to succeed'),
             first_step STRING OPTIONS(description = 'the first thing the on-call engineer should check, in under 12 words')
           """) AS ai
  FROM my_dataset.pipeline_runs
  WHERE status = 'failed'
);

SELECT COUNT(*) AS rows_saved, COUNTIF(ai_status != '') AS calls_failed
FROM my_dataset.failed_run_causes;


-- Part E, Step 2: Estimate the cost
SELECT
  SUM(CAST(JSON_VALUE(full_response, '$.usage_metadata.prompt_token_count') AS INT64)) AS input_tokens,
  SUM(CAST(JSON_VALUE(full_response, '$.usage_metadata.candidates_token_count') AS INT64)) AS output_tokens
FROM my_dataset.failed_run_causes;


-- ====================================================================================================

-- Challenge: one way to do it
SELECT pipeline, COUNT(*) AS failures, COUNTIF(retry_helps) AS retry_would_help
FROM my_dataset.failed_run_causes
GROUP BY pipeline
ORDER BY failures DESC;

SELECT error_message, cause, retry_helps, first_step
FROM my_dataset.failed_run_causes
WHERE cause = 'empty file';
