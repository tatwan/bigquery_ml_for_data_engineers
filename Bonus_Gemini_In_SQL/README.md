# Bonus lab: How to classify error messages with Gemini in SQL

**⚠️ Billed project | Vertex AI API on | Practises: calling Gemini over a column and getting typed columns back**

## Goal

Turn the run log's 30 error messages into columns you can count: a cause, whether a retry helps, and the first thing
to check, with one `AI.GENERATE` call per row inside an ordinary `SELECT`. In Part C, when
Gemini chooses the wording, the same cause comes back under different names and splits into several groups, until the schema lists the allowed values.

## What you will learn

- How to call Gemini from SQL with `AI.GENERATE`, on one row before many.
- How to get typed columns back with `output_schema`, and what the `status` column tells you.
- Why free-text answers do not group, and how field descriptions keep the categories fixed.
- Why a model call's result belongs in a table, not a view, and how to estimate what a run costs.

## Coming from

You have trained models on the run log's numbers and dates. Its `error_message` column is free text, and no model
in Labs 01 to 05 could read it. A large language model can, from the same SQL.

## What you will do

Open [GUIDE.md](GUIDE.md) and work through it in BigQuery Studio. The SQL is also in [`bonus_lab.sql`](bonus_lab.sql).

**Part A: Set Up a Billed Project for Gemini.** Billing, the Vertex AI API and the role your account needs.
**Part B: Ask Gemini About One Error Message First.** One call, and the three fields it returns.
**Part C: Get Typed Columns Back With output_schema.** Thirty rows with a cause, a BOOL and a first step, and a
count by cause that does not group.
**Part D: Describe the Allowed Values and Count by Cause.** Field descriptions, and seven causes that add up to 30.
**Part E: Keep the Result as a Table, and Estimate What It Costs.** One stored classification, and the token counts
behind the bill.
**Challenge.** Where a retry would help, by pipeline, and one answer checked by hand.

## Checkpoints

| After | You should see |
|---|---|
| Part B | One row with `result`, `full_response` and an empty `status` |
| Part C | 30 rows with typed columns; more cause groups than real causes |
| Part D | About seven causes: timeout 6, rate limit 6, empty file 5, expired credentials 5, out of memory 4, schema change 3, duplicate key 1 (a count can move by one or two) |
| Part E | `failed_run_causes` with 30 rows and no failed calls; token counts in the low thousands |

## Before you start

A billed project with `my_dataset.pipeline_runs` (Lab 00, "A billed project"). The whole lab costs well under one
US cent at November 2026 prices.

## Resources

- [Generative AI overview in BigQuery](https://docs.cloud.google.com/bigquery/docs/generative-ai-overview).
- [`AI.GENERATE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-ai-generate).
- [Vertex AI generative AI pricing](https://cloud.google.com/vertex-ai/generative-ai/pricing).
