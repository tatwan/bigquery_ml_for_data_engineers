# Lab 03: How to prepare data with TRANSFORM

**BigQuery sandbox | No API key needed | Practises: what BigQuery ML prepares automatically, `TRANSFORM` and the preprocessing functions, pipeline or model**

## Goal

Find out what BigQuery ML already prepares for you, write the rest of the preparation inside the model with
`TRANSFORM`, and see why that is safer than preparing the same columns in your pipeline. In Part E, size bands computed in the pipeline over tonight's eight runs put two pipelines in the wrong band,
and nothing errors.

## What you will learn

- What BigQuery ML prepares on its own (empty values, text columns, scaling), and how to see it with
  `ML.FEATURE_INFO`.
- How BigQuery ML's preprocessing functions work, on numbers you can check by eye.
- How to find where a model's errors pile up, with `ML.PREDICT` and a `GROUP BY`.
- How to write preparation in `TRANSFORM`, see its output with `ML.TRANSFORM`, and measure what it gains.
- What training-serving skew is, why it raises no error, and which preparation belongs in the pipeline and which in
  the model.

## Coming from

You can train a model and score it honestly on held-back nights (Lab 02). Its features were raw columns. As a data
engineer you prepare columns every day; this lab shows which of that work to keep in the pipeline and which to give
the model.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`03_lab.sql`](03_lab.sql).

**Part A: See What BigQuery ML Prepares for You.** `ML.FEATURE_INFO` on `duration_v1`, and what happened to the 27
runs with no input size.
**Part B: Try the Preprocessing Functions on Small Numbers.** `ML.IMPUTER`, `ML.MIN_MAX_SCALER`, `ML.BUCKETIZE` and
`ML.QUANTILE_BUCKETIZE` on a few trip distances, before Parts D and E use them on the run log.
**Part C: Find Where the Model Makes Big Errors.** The model's errors before and after the 03:00 warehouse backup.
**Part D: Add Features With TRANSFORM.** `duration_v2` with two designed features, its features for tonight seen
through `ML.TRANSFORM`, and its score.
**Part E: See What Goes Wrong When the Pipeline Prepares Features.** The same bands computed over tonight's runs,
beside the model's.
**Challenge.** A boosted tree model on the raw columns: does it find the bend by itself?

## Checkpoints

| After | You should see |
|---|---|
| Part A | `input_gb`: 27 empty values in training, filled with the mean 0.831 |
| Part B | The empty trip filled with 5.0; 4 km scaled to 0.333; fixed bands `bin_1`, `bin_2`, `bin_3`, `bin_3`; quantile bands with 2 alone in `bin_1` and 4, 6, 8 in `bin_2` |
| Part C | MAE 5.3 minutes for runs after 03:00, 4.0 before |
| Part D | `duration_v2`: tonight's `hours_after_backup` and `size_band`; held-back MAE 3.67 against 4.22 |
| Part E | `orders_to_lake` and `inventory_erp` in `bin_3` tonight, `bin_4` in the model |

## Before you start

`my_dataset.duration_v1` from Lab 02, or run [`resources/catch_up.sql`](resources/catch_up.sql). Nothing needs
billing; the challenge's boosted trees are slow in a sandbox.

## Resources

- [Feature preprocessing overview](https://docs.cloud.google.com/bigquery/docs/preprocess-overview).
- [The `TRANSFORM` clause](https://docs.cloud.google.com/bigquery/docs/bigqueryml-transform).
- [Create a boosted tree classification model](https://docs.cloud.google.com/bigquery/docs/boosted-tree-classifier-tutorial).
