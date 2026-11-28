# Lab 01: How to train, evaluate and predict with BigQuery ML

**BigQuery sandbox | No API key needed | Practises: model, label and feature; reading `CREATE MODEL`, `ML.EVALUATE` and `ML.PREDICT`**

## Goal

Train a model that predicts how long each pipeline run will take, read its score and what it learned, and use it to
predict tonight's eight runs, all in SQL. In the last part, a model with two more columns scores better, and then
cannot predict tonight at all, because those columns are written by the run itself.

## What you will learn

- How to train a model with `CREATE MODEL`, and what each line of the statement does.
- How to tell the label from the features, and which columns of a table can be features.
- How to read `ML.EVALUATE`'s mean absolute error and R² in the label's own units.
- How to read the weights a linear regression learned with `ML.WEIGHTS`.
- How to predict new rows with `ML.PREDICT` and find the predicted column.
- Why a column the run itself writes cannot be a feature, even when it improves the score.

## Coming from

You write SQL every week and have loaded the run log in Lab 00. You have not trained a model before; this lab is
the first one.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`01_lab.sql`](01_lab.sql).

**Part A: Train a First Model on Penguins.** Google's public penguin table, a linear regression that predicts a
penguin's weight, its score and two predictions.
**Part B: Read the Run Log as Training Data.** One night of runs, and the columns sorted into "known before the
run" and "written by the run".
**Part C: Train the Duration Model and Read Its Score.** `duration_v0` on the successful runs, and what an MAE
of about 3.9 minutes means.
**Part D: Read What the Model Learned.** The weights in minutes per gigabyte and per hour of start time, and how the
intercept and the pipeline weights add up.
**Part E: Predict Tonight's Runs.** Durations and finish times for tonight, against the 06:00 deadline.
**Part F: Add Two More Columns and Watch the Prediction Fail.** A better-scoring model that cannot predict tonight.
**Challenge.** The same model with `source_type` instead of `pipeline`, and a prediction that cannot be true.

## Checkpoints

| After | You should see |
|---|---|
| Part A | `penguins_weight`: MAE about 227 g, R² about 0.87; a male Gentoo predicted at 5,364 g |
| Part B | The label and the three features named; `rows_loaded` ruled out, with the reason |
| Part C | `duration_v0`: MAE about 3.9 minutes, R² about 0.98 |
| Part D | `input_gb` about 20 and `start_hour` about 24 minutes per unit; the intercept and a pipeline weight added into that pipeline's starting point |
| Part E | Tonight's 8 predictions; web_events finishing at about 05:45 |
| Part F | `duration_leaky` scores about 3.4 minutes, and `ML.PREDICT` on `tonight_runs` fails: `rows_loaded` is not found |

## Before you start

[Lab 00](../00_Set_Up_BigQuery/README.md) done, in a sandbox or billed project. Nothing in this lab needs billing.

## Resources

- [Create a linear regression model](https://docs.cloud.google.com/bigquery/docs/linear-regression-tutorial): Google's penguin tutorial.
- [The `CREATE MODEL` statement for linear and logistic regression](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-create-glm).
- [Introduction to BigQuery ML](https://docs.cloud.google.com/bigquery/docs/bqml-introduction): every model type.
