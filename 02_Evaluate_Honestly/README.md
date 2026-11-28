# Lab 02: How to evaluate a model honestly

**BigQuery sandbox | No API key needed | Practises: evaluating on held-back data, a baseline, precision and recall at a threshold**

## Goal

Judge a model the way you will use it: on nights it never saw, against a simple rule you could write in plain SQL,
and with the metric that matches the decision. In Part D, a rule that always answers "on time" is 94% accurate and
has never caught a single late run, and our model, at its default setting, warns about only 5 of the 16 late runs.

## What you will learn

- How to count a yes/no model's four outcomes (caught, missed, false alarm, quiet) and turn them into precision and
  recall.
- How to hold back the latest nights by date, and why a random split is not enough when you predict the future.
- How to write a baseline in plain SQL and read a model's MAE against it.
- Why accuracy misleads when the event you care about is rare.
- How to choose a yes/no threshold from what a miss and a false alarm cost.

## Coming from

You can train a model and read its MAE (Lab 01). But that score came from a random fifth of the same nights the
model trained on, with nothing to compare it with. This lab makes the score one you can defend.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`02_lab.sql`](02_lab.sql).

**Part A: Learn the Yes/No Metrics on a Small Example.** Ten days of weather written into the query: the four
outcomes, precision, recall and accuracy computed by hand, and a forecaster who never says rain. Parts D and E use
the same words on pipeline runs.
**Part B: Test on Nights the Model Never Saw.** `duration_v1` trained before 19 October and scored on the last 36
nights.
**Part C: Compare With a Simple Baseline.** Each pipeline's average duration as a prediction, beside the model.
**Part D: Train a Yes/No Model.** The SLA model, its Evaluation tab, and the 94% accuracy of a rule that never warns.
**Part E: Choose a Threshold.** The same model at 0.5 and 0.3, the four counts at each, and a decision.
**Challenge.** `ML.CONFUSION_MATRIX` and `ML.ROC_CURVE` on the same nights.

## Checkpoints

| After | You should see |
|---|---|
| Part A | 2 caught, 1 missed, 1 false alarm, 6 quiet; precision and recall two thirds; accuracy 0.8; the lazy forecaster's accuracy 0.7 with recall 0 |
| Part B | `duration_v1` on the 285 held-back runs: MAE 4.22 minutes, R² 0.98 |
| Part C | The pipeline-average baseline: MAE 8.93 minutes |
| Part D | "Always on time" accuracy 0.944; `sla_v1` at 0.5: precision 1.0, recall 0.31 (5 of 16 late runs) |
| Part E | At 0.5: 5 caught, 11 missed, 0 false alarms; at 0.3: 7, 9, 1. A threshold chosen, with the reason |

## Before you start

[Lab 00](../00_Set_Up_BigQuery/README.md) done. This lab trains its own models, so Lab 01 is helpful but not
required. Nothing needs billing.

## Resources

- [`ML.EVALUATE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-evaluate) and its `threshold` option.
- [Create a logistic regression model](https://docs.cloud.google.com/bigquery/docs/logistic-regression-prediction): Google's tutorial.
- [Accuracy, precision and recall](https://developers.google.com/machine-learning/crash-course/classification/accuracy-precision-recall): Google's Machine Learning Crash Course.
