# Lab 04: How to serve predictions with a view and a table

**BigQuery sandbox, one optional billed step | Power BI Desktop optional | Practises: deploying with SQL only, reading predictions in Power BI, versions, monitoring, cost**

## Goal

Put tonight's predictions where the team already looks: a view any SQL client or report can read, and a table that
keeps what was predicted each night. Then replace the model behind the view with a better version without changing
anything the report reads, and check the inputs and the cost. In Part B, the view's columns
stay exactly the same while the model behind them changes.

## What you will learn

- How to serve predictions through a view over `ML.PREDICT`, and what the view runs each time it is read.
- How to swap a new model version behind the same view, check that its columns did not change, and roll back.
- How to keep predictions as a table, in a sandbox and in a billed project.
- How to read the view from Power BI, and what Import and DirectQuery each do with it.
- How to watch a model's inputs for drift in plain SQL, and find what each statement processed.

## Coming from

You have two tested models, `duration_v1` and the better `duration_v2` (Labs 02 and 03), and you can predict with
`ML.PREDICT` in a query. A report cannot run your query. This lab turns the predictions into objects other tools
read.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`04_lab.sql`](04_lab.sql).

**Part A: Serve Predictions Through a View.** `v_duration_tonight` over `duration_v1`, read like a table, and its
three columns checked.
**Part B: Swap in Version 2.** Both versions side by side, a label on the new one, the swap and the rollback.
**Part C: Keep Predictions in a Table.** Tonight saved with its date and model version, and the next night appended
in a billed project or rebuilt in a sandbox.
**Part D: Read the Predictions in Power BI.** Optional: the view imported into Power BI Desktop and one bar chart.
**Part E: Watch the Inputs and the Cost.** The week ads_spend's input doubled, and the bytes each statement
processed and was billed.
**Challenge.** One more column in the same view, from the SLA model.

## Checkpoints

| After | You should see |
|---|---|
| Part A | 8 rows in 3 columns: `pipeline` STRING, `start_hour` FLOAT64, `predicted_duration_min` FLOAT64 |
| Part B | The same 3 columns after the swap; `returns_sftp` 3.1 minutes instead of 5.3; the `version: 2` label on `duration_v2` |
| Part C | `duration_predictions` with 8 rows, then 16 after the append |
| Part E | ads_spend's input about twice as large from the week starting 25 October; today's statements, with a small `SELECT` billed as 10 MB |

## Before you start

`duration_v1` and `duration_v2` from Labs 02 and 03, or run [`resources/catch_up.sql`](resources/catch_up.sql). The
`INSERT` in Part C needs a billed project; the sandbox route is given beside it. Part D needs Power BI Desktop
(Windows).

## Resources

- [`ML.PREDICT`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-predict).
- [Scheduling queries](https://docs.cloud.google.com/bigquery/docs/scheduling-queries).
- [Connect Power BI to BigQuery](https://learn.microsoft.com/en-us/power-query/connectors/google-bigquery).
- [BigQuery pricing](https://cloud.google.com/bigquery/pricing).
