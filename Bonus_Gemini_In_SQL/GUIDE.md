# Bonus lab: How to classify error messages with Gemini in SQL

## Goal

Turn the run log's 30 error messages into columns you can count: a cause, whether a retry helps, and the first thing
to check. One `AI.GENERATE` call per row sends the message to Gemini and returns typed columns, inside an ordinary
`SELECT`. In Part C, when Gemini chooses the wording, the same cause comes back under different names and splits into several groups, until the schema lists the allowed values.

⚠️ **This lab needs a billed project.** Every Gemini call is billed. For the 30 short messages here, the whole lab
costs well under one US cent at the prices we read in November 2026; Part E shows how to estimate it.

## What you will learn

- How to call Gemini from SQL with `AI.GENERATE`, on one row before many.
- How to get typed columns back with `output_schema`, and what the `status` column tells you.
- Why free-text answers do not group, and how field descriptions keep the categories fixed.
- Why a model call's result belongs in a table, not a view, and how to estimate what a run costs.

## Before you start

You need a billed project with `my_dataset.pipeline_runs` loaded (Lab 00, "A billed project"). No model from Labs 01
to 05 is needed. The SQL is also in [`bonus_lab.sql`](bonus_lab.sql).

---

## Part A: Set Up a Billed Project for Gemini

`AI.GENERATE` sends each prompt to a Gemini model hosted by Google's AI platform. Three things must be in place:

1. **Billing** on the project.
2. **The Vertex AI API** (`aiplatform.googleapis.com`) turned on: in the console, **APIs & Services > Library**,
   search "Vertex AI API", **Enable**. Google now presents Vertex AI as part of Gemini Enterprise Agent Platform; the
   API keeps its name.
3. **Permission** for your account to call it: the **Vertex AI User** role (`roles/aiplatform.user`) on the
   project. As the project's owner you usually have it already.

With no connection named in the query, `AI.GENERATE` calls Gemini with your own Google credentials. Teams that run it
in scheduled jobs create a BigQuery **connection** with its own service account instead, and pass `connection_id`.

**Checkpoint A.** The billed project is selected in BigQuery Studio and `my_dataset.pipeline_runs` is in its
Explorer.

---

## Part B: Ask Gemini About One Error Message First

Before 30 rows, one. We read what comes back before we ask for anything structured.

```sql
SELECT error_message,
       AI.GENERATE(
         CONCAT('In one sentence, what most likely caused this data pipeline error? ', error_message)
       ) AS answer
FROM my_dataset.pipeline_runs
WHERE status = 'failed'
ORDER BY run_date
LIMIT 1;
```

The first argument is the prompt, built with `CONCAT` from fixed text and the row's message.

**What you should see:** one row. `error_message` is the first failure in the log, store_scans on 30 May: `File
scans_wh2_20260530.csv is empty (0 bytes)`. `answer` is a record with three fields:

| Field | What it holds |
|---|---|
| `result` | Gemini's answer as text: one sentence on why the file might be empty |
| `full_response` | The whole response as JSON: the text, token counts, safety ratings |
| `status` | Empty when the call worked; an error message when it did not |

The wording of `result` is Gemini's, so it differs from run to run. That is fine for reading one message,
and a problem when you want to count 30 of them.

**If it fails:**

| Error | What to do |
|---|---|
| Mentions billing or the sandbox | Select the billed project |
| "API has not been used" or "is disabled" | Enable the Vertex AI API (Part A), wait a minute, run again |
| "Permission denied" on `aiplatform` | Ask the project owner for the Vertex AI User role |

---

## Part C: Get Typed Columns Back With output_schema

```sql
SELECT error_message,
       AI.GENERATE(
         CONCAT('Classify this pipeline error: ', error_message),
         output_schema => 'cause STRING, retry_helps BOOL, first_step STRING'
       ).* EXCEPT (full_response, status)
FROM my_dataset.pipeline_runs
WHERE status = 'failed';
```

`output_schema` asks Gemini for three named fields with types, written like the column list of a `CREATE TABLE`.
`.*` expands the returned record into columns, and `EXCEPT (full_response, status)` leaves out the two fields we do
not need to read here.

**What you should see:** 30 rows with `error_message`, `cause`, `retry_helps` (a real BOOL you can filter on) and
`first_step`.

Now count them by cause. Run the same call inside a `GROUP BY`:

```sql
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
```

**What you should see:** more groups than there are real causes. The six HTTP 429 messages may come back as "rate
limit", "Rate limiting" and "API rate limit exceeded", each in its own group: `output_schema` fixes each field's type,
and Gemini still chooses the words.

---

## Part D: Describe the Allowed Values and Count by Cause

Each field in `output_schema` can carry a description that tells Gemini what to put there. We list the allowed
causes in it.

```sql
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
```

The triple quotes `"""` let the schema run over several lines.

**What you should see:** about seven groups, using the listed names. From the messages themselves, the counts should
be: timeout 6 (4 ERP read timeouts and 2 database statement timeouts), rate limit 6, empty file 5, expired
credentials 5, out of memory 4, schema change 3, duplicate key 1. Gemini may put a message one group over, so a count
can move by one or two.

**Read it:** a description does not force a value the way a database constraint does; it makes the listed values
very likely. Check the result before you rely on it: after Part E saves the table, `WHERE cause NOT IN ('timeout',
'rate limit', 'expired credentials', 'schema change', 'out of memory', 'duplicate key', 'empty file', 'other')`
shows any answer outside the list.

**Checkpoint D.** Counts by cause that use the listed names and add up to 30.

---

## Part E: Keep the Result as a Table, and Estimate What It Costs

### Step 1: Store the classification once

```sql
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
```

The inner query keeps the whole returned record as one column, `ai`; the outer query picks its fields with
`ai.cause` and the rest, and renames `ai.status` to `ai_status`, because the run log already has a `status`. We
keep `full_response` too: it holds the token counts Step 2 reads, so the cost estimate needs no new calls.

**What you should see:** `rows_saved` 30 and `calls_failed` 0. A non-empty `ai_status` marks a row where the call
failed (a quota or a timeout); run the statement for those rows again rather than trusting an empty cause.

**Why a table and not a view?** A view would call Gemini 30 times every time a report reads it, and bill every call.
The table calls Gemini once. For new failures, append only the new rows each night.

### Step 2: Estimate the cost

```sql
SELECT
  SUM(CAST(JSON_VALUE(full_response, '$.usage_metadata.prompt_token_count') AS INT64)) AS input_tokens,
  SUM(CAST(JSON_VALUE(full_response, '$.usage_metadata.candidates_token_count') AS INT64)) AS output_tokens
FROM my_dataset.failed_run_causes;
```

`full_response` holds the token counts Gemini reported for each of the 30 calls Step 1 made; `JSON_VALUE` reads one
field from it. This query reads the stored table and calls nothing.

**What you should see:** input and output tokens in the low thousands. Multiply by the per-token prices on Google's
pricing page for the model your project used: at the US prices we read in November 2026 for the default Flash-Lite
model ($0.33 per million input tokens and $2.75 per million output tokens), that is a fraction of a cent. The same
query over 30 million rows is a budget decision: estimate on a sample first.

**If the token fields are empty,** open one `full_response` value and look for the usage section; Google can rename
these fields.

---

## What you can do now

- Call Gemini over a column with `AI.GENERATE`, starting from one row.
- Get typed columns back with `output_schema`, and check `status` for failed calls.
- Keep the categories fixed with field descriptions, and check for values outside the list.
- Store a model call's result in a table, and estimate its cost from the token counts.

## Challenge

`retry_helps` is a decision an on-call engineer would act on. For each pipeline, count how many of its failures
Gemini says a retry would fix, from `failed_run_causes`. Then check one answer against the error message yourself:
does a retry really help an empty file?

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
SELECT pipeline, COUNT(*) AS failures, COUNTIF(retry_helps) AS retry_would_help
FROM my_dataset.failed_run_causes
GROUP BY pipeline
ORDER BY failures DESC;

SELECT error_message, cause, retry_helps, first_step
FROM my_dataset.failed_run_causes
WHERE cause = 'empty file';
```

For an empty file, a retry helps only if the file is complete by the time the job runs again; if the source wrote an
empty file, the retry reads the same empty file. Gemini's answer is a reasonable guess from one line of text, not
knowledge of your source system: use `retry_helps` to sort the queue, and keep the decision with the engineer.

</details>

## Resources

- [Generative AI overview in BigQuery](https://docs.cloud.google.com/bigquery/docs/generative-ai-overview): every
  `AI.` function.
- [`AI.GENERATE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-ai-generate):
  arguments, `output_schema` and connections.
- [Vertex AI generative AI pricing](https://cloud.google.com/vertex-ai/generative-ai/pricing).
