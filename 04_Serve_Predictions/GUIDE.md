# Lab 04: How to serve predictions with a view and a table

## Goal

Put tonight's predictions where the team already looks: a view any SQL client or report can read, and a table that
keeps what was predicted each night. Then swap in a better model without changing anything the report reads, and
add the two checks a served model needs: are the inputs still like the training data, and what does it cost? In
BigQuery ML, serving can be a view, with no endpoint to run; Part B shows the view's columns staying the same while
the model behind them changes.

## What you will learn

- How to serve predictions through a view over `ML.PREDICT`, and what the view runs each time it is read.
- How to swap a new model version behind the same view, check that its columns did not change, and roll back.
- How to keep predictions as a table, in a sandbox and in a billed project.
- How to read the view from Power BI, and what Import and DirectQuery each do with it.
- How to watch a model's inputs for drift in plain SQL, and find what each statement processed.

## Before you start

You need `my_dataset.duration_v1` (Lab 02) and `my_dataset.duration_v2` (Lab 03). If either is missing, run
[`resources/catch_up.sql`](resources/catch_up.sql): it trains both, exactly as those labs do. Parts A to C and E run
in a sandbox, apart from one marked step; Part D needs Power BI Desktop on Windows and is optional. The SQL is also in
[`04_lab.sql`](04_lab.sql).

---

## Part A: Serve Predictions Through a View

A report should not call `ML.PREDICT` itself: it would need to know the model's name, its features and its output
column. A view hides that behind a name and three columns.

### Step 1: Create the view

```sql
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT pipeline, start_hour, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1,
                TABLE my_dataset.tonight_runs);
```

We start with `duration_v1` because Lab 02 tested it on held-back nights. The view stores the query, not the
result.

**What you should see:** `v_duration_tonight` under `my_dataset`, with a view icon.

### Step 2: Read the view

```sql
SELECT * FROM my_dataset.v_duration_tonight ORDER BY start_hour;
```

![image-20261128133405225](images/image-20261128133405225.png)

**What you should see:** 8 rows and 3 columns, from customers_cdc at 4.1 minutes to web_events at 150.1.
`duration_v1` trains on fixed rows with `NO_SPLIT`, so your numbers should match these exactly.

**What happens on each read:** BigQuery runs `ML.PREDICT` on whatever `tonight_runs` holds at that moment. When the
nightly job replaces tonight's rows, the next read returns the new night's predictions, with no other step. The
price is that every read runs the model again, which is cheap for 8 rows and worth knowing for 8 million.

### Step 3: Check the view's columns

```sql
SELECT column_name, data_type
FROM my_dataset.INFORMATION_SCHEMA.COLUMNS
WHERE table_name = 'v_duration_tonight'
ORDER BY ordinal_position;
```

![image-20261128133423532](images/image-20261128133423532.png)

**What you should see:** `pipeline` STRING, `start_hour` FLOAT64, `predicted_duration_min` FLOAT64. These three
names and types are the view's contract with every report that reads it. Part B changes the model and keeps them.

**Checkpoint A.** The view returns tonight's 8 predictions in 3 columns.

---

## Part B: Swap in Version 2

Lab 03 showed that `duration_v2` is off by 3.67 minutes on the held-back nights, against `duration_v1`'s 4.22.
That is the evidence to promote it.

### Step 1: Compare the two versions

```sql
SELECT pipeline,
       ROUND(v1.predicted_duration_min, 1) AS v1_min,
       ROUND(v2.predicted_duration_min, 1) AS v2_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1, TABLE my_dataset.tonight_runs) AS v1
JOIN ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS v2
USING (pipeline)
ORDER BY v1.start_hour;
```

`ML.PREDICT` returns a table, so two of them join like any two tables. `duration_v2`'s `TRANSFORM` lists
`duration_min`, and `ML.PREDICT` expects the columns `TRANSFORM` reads, so we pass an empty `duration_min` as Lab 03
did for `ML.TRANSFORM`. The extra column changes nothing: the model does not use the label to predict.

**What you should see:** 8 rows:

![image-20261128133447259](images/image-20261128133447259.png)

Every prediction moves by less than 3 minutes. Most go up; `returns_sftp`, the smallest load, drops from 5.3 to 3.1,
and web_events from 150.1 to 149.8.

### Step 2: Label version 2

```sql
ALTER MODEL my_dataset.duration_v2
SET OPTIONS (
  labels = [('version', '2')],
  description = 'Duration model with hours_after_backup and size_band; held-back MAE about 3.7 minutes'
);
```

Labels and a description are stored on the model object, and `ALTER MODEL` works in a sandbox.

**What you should see:** the statement succeeds. Open `my_dataset` in the Explorer and look at its models: the
**Label** column shows `version: 2` for `duration_v2` and None for the others.

![image-20261128133625981](images/image-20261128133625981.png)

Open `duration_v2` itself. Its **Details** tab shows the label and the description:

![image-20261128133653022](images/image-20261128133653022.png)

Two more lines on this tab are worth reading:

- **Model expiration**, 60 days after the model was created. In a sandbox, models expire like tables and views. If a
  model you need is gone, run the lab's catch-up script.
- **Training Options**: `Data split method` No Split and `L2 regularization` 0.00, the options we set and the
  defaults we did not. This is where a colleague checks how a model was trained without reading your SQL.

### Step 3: Point the view at version 2

```sql
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT pipeline, start_hour, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
));
```

The statement is Part A's with the model name changed, and the empty `duration_min` that `duration_v2` expects. The
view still selects the same three columns.

Now run Part A's Steps 2 and 3 again.

**What you should see:** the same 8 rows and the same 3 columns with the same types, with version 2's values
(`returns_sftp` 3.1 instead of 5.3). A report built on the view keeps working; at its next refresh its numbers
change.

**Rolling back** is the same statement with `duration_v1`. Keep `duration_v1` until version 2 has run for a while:
it is your rollback.

**In production:** teams often register models in Vertex AI's Model Registry (now part of Gemini Enterprise Agent
Platform) with `model_registry = 'VERTEX_AI'`, to keep versions and aliases in one place. That needs billing and
extra permissions; the view swap works the same either way.

**Checkpoint B.** The view reads `duration_v2`; its columns are unchanged; you can say how to roll back.

---

## Part C: Keep Predictions in a Table

A view always shows the current night. It cannot answer "what did we predict for 24 November?" once tonight's rows
are replaced, and every report refresh runs the model again. A table stores one night's predictions once.

### Step 1: Save tonight's predictions

```sql
CREATE OR REPLACE TABLE my_dataset.duration_predictions AS
SELECT DATE '2026-11-24' AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;
```

`scored_for` says which night the predictions are for; `model_version` says which model made them, so the history
stays readable after the next swap.

**What you should see:** `duration_predictions` with 8 rows and 5 columns.

### Step 2: Add the next night's predictions

In a billed project, a nightly job appends with `INSERT`:

```sql
INSERT INTO my_dataset.duration_predictions
SELECT CURRENT_DATE() AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;
```

⚠️ **Billed project only.** The sandbox does not allow `INSERT` (or any statement that changes rows): there the
statement fails, and Part E Step 2 shows the failed job. In a sandbox, rebuild the table with the new rows added:

```sql
CREATE OR REPLACE TABLE my_dataset.duration_predictions AS
SELECT * FROM my_dataset.duration_predictions
UNION ALL
SELECT CURRENT_DATE() AS scored_for, 'duration_v2' AS model_version, *
FROM my_dataset.v_duration_tonight;
```

**What you should see:** 16 rows: 8 for 2026-11-24 and 8 for today's date. Here they are the same 8 predictions,
because `tonight_runs` did not change; in a real pipeline the load job replaces `tonight_runs` first.

A table may read itself in `CREATE OR REPLACE TABLE`: BigQuery reads the old rows before it replaces the table.
The price is that the whole table is rewritten every night, which is fine for a few thousand rows and slow for
millions. That is when you move to a billed project and `INSERT`.

To run the append every night, a billed project uses a **scheduled query**: in BigQuery Studio, open the query and
choose **Schedule**. Scheduled queries run on the BigQuery Data Transfer Service, which the sandbox does not include.
A pipeline tool you already run (Airflow, Dataform, Data Factory, a Databricks job) can run the same statement.

**Checkpoint C.** `duration_predictions` with each night's predictions, labelled by night and model version.

---

## Part D: Read the Predictions in Power BI

This part is optional: it needs Power BI Desktop, which runs on Windows. It shows that the view from Part A is all a
report needs.

1. In Power BI Desktop: **Home > Get data > More**, search for **Google BigQuery**, then **Connect**.
2. Sign in with the Google account of your project.
3. In the Navigator, open your project, then `my_dataset`, tick `v_duration_tonight`, and select **Load**.
4. When asked for the connection mode, choose **Import**.
5. Add a clustered bar chart: `pipeline` on the Y-axis, `predicted_duration_min` on the X-axis, sorted descending.

**What you should see:** web_events the longest bar, at about 150 minutes, then store_scans and inventory_erp.

**Import or DirectQuery?** With **Import**, each refresh runs the view once, and therefore `ML.PREDICT` once, and
stores the 8 rows in the report. With **DirectQuery**, every visual and every filter click sends a query to
BigQuery, so the model runs each time. Import suits a nightly prediction; DirectQuery suits data that must be live.
To report the history, import `duration_predictions` instead.

**If it fails** with "Access Denied ... bigquery.jobs.create", connect again, open **Advanced options** and type your
project ID in **Billing Project ID**.

---

## Part E: Watch the Inputs and the Cost

A served model keeps running when the data changes under it. Nothing errors: the predictions can get worse. We
check two things a data engineer would put on a dashboard beside the predictions.

### Step 1: Check one pipeline's input for drift

```sql
SELECT DATE_TRUNC(run_date, WEEK) AS week_starting,
       COUNT(*) AS runs,
       ROUND(AVG(input_gb), 3) AS avg_input_gb,
       ROUND(AVG(rows_loaded)) AS avg_rows
FROM my_dataset.pipeline_runs
WHERE pipeline = 'ads_spend' AND status = 'success' AND run_date >= '2026-09-27'
GROUP BY week_starting
ORDER BY week_starting;
```

![image-20261128133951175](images/image-20261128133951175.png)

`DATE_TRUNC(run_date, WEEK)` gives each night the Sunday that starts its week, so the rows group by week.

**What you should see:** 9 weeks. Up to the week starting 18 October, `avg_input_gb` stays between 0.079 and 0.103,
and `avg_rows` between 132,104 and 168,384. From the week starting 25 October, both are about twice as high:
0.15 to 0.18 GB and 256,123 to 302,879 rows in the four full weeks. The last row, the week starting 22 November, has
only 2 nights (0.199 GB and 319,668 rows), so read it with care.

**Read it:** ads_spend now loads twice the data, because a new ad account was added on 25 October. Nothing
failed. A change like this is called **drift**: the data the model serves moves away from the data it trained on.

Drift is a reason to check, not proof the model got worse. `input_gb` is a feature, so the model already predicts
longer runs for larger inputs, and 0.17 GB is well inside the sizes it trained on (up to 5.765 GB). To check, run
Lab 03 Part C's error query for ads_spend alone, before and after 25 October. If the error grew, retrain on recent
nights and swap the new version in as in Part B.

**In production:** BigQuery ML has `ML.VALIDATE_DATA_SKEW` and `ML.VALIDATE_DATA_DRIFT`, which compare feature
statistics between training and serving data, or between two windows of data, and flag the features that moved. The
plain-SQL check above is the same idea for one pipeline you already suspect.

### Step 2: See what each statement processed

```sql
SELECT creation_time, statement_type,
       LEFT(REGEXP_REPLACE(query, r'\s+', ' '), 70) AS query_start,
       total_bytes_processed, total_bytes_billed
FROM `region-us`.INFORMATION_SCHEMA.JOBS_BY_USER
WHERE creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
  AND query LIKE '%my_dataset%'
ORDER BY creation_time DESC
LIMIT 20;
```

![image-20261128134021585](images/image-20261128134021585.png)

`INFORMATION_SCHEMA.JOBS_BY_USER` lists your own jobs in a region; `region-us` matches `my_dataset`'s location.

**What you should see:** one row per statement you ran today, newest first, with its type and bytes. Read three
kinds of row:

- **A `SELECT`**, such as Step 1's query: 67,050 bytes processed and 10,485,760 billed. On-demand billing counts at
  least 10 MB (10,485,760 bytes) for each table a query reads, so a small query is billed as 10 MB.
- **The `CREATE_TABLE_AS_SELECT`** from Part C: 1,355 bytes processed and 31,457,280 billed, three times the
  minimum, most likely one for each object it read (the predictions table and, through the view, `tonight_runs` and
  the model).
- **A row with empty `statement_type` and bytes**: a statement that failed, such as the `INSERT` if you tried it in
  the sandbox. A failed statement processes nothing and is not billed.

Every number is small, because the whole run log is about 170 KB as a CSV file.

**Read it with the price list:** BigQuery bills on-demand queries by bytes processed, and `CREATE MODEL` for the
built-in models costs much more per byte than a query or a prediction. On Google's pricing page (US multi-region,
read November 2026), training was $312.50 per TiB and `ML.PREDICT` $6.25 per TiB: 50 times more per byte. Retraining
every night is the cost to watch; predicting every night is usually small. In the sandbox, both stay inside the free
limits for data this size.

**Checkpoint E.** The week the ads_spend input doubled, and the statement types that processed the most bytes today.

---

## What you can do now

- Serve a model through a view over `ML.PREDICT`, and say what runs on each read.
- Swap a new version behind the same view, check its columns with `INFORMATION_SCHEMA.COLUMNS`, and roll back.
- Keep predictions as a table, labelled by night and model, with `INSERT` or, in a sandbox, a rebuild.
- Read the view from Power BI, and choose Import or DirectQuery for it.
- Check a pipeline's inputs for drift and find what each statement processed.

## Challenge

Add the SLA model from Lab 02 to the same view: one more column, `warn_missed_sla`, that says whether `sla_v1`
warns about each of tonight's runs at 0.3, or the threshold you chose in Lab 02. Keep the three existing columns as
they are, so a report built on the view still works.

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
CREATE OR REPLACE VIEW my_dataset.v_duration_tonight AS
SELECT d.pipeline, d.start_hour, d.predicted_duration_min,
       s.predicted_missed_sla AS warn_missed_sla
FROM ML.PREDICT(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS d
JOIN ML.PREDICT(MODEL my_dataset.sla_v1, TABLE my_dataset.tonight_runs,
                STRUCT(0.3 AS threshold)) AS s
USING (pipeline);

SELECT * FROM my_dataset.v_duration_tonight ORDER BY start_hour;
```

Adding a column at the end keeps the existing three intact, so reports keep working (a report that imports every
column picks up the new one at its next refresh). Renaming or removing a column would break them. If `sla_v1` is
missing, train it with Lab 02 Part D Step 3.

</details>

## Clean up

The view, the table and the models can stay. They are small, and in a sandbox tables and views expire 60 days after
they are created.

## Resources

- [`ML.PREDICT`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-predict): inputs, outputs and the `threshold` option.
- [Scheduling queries](https://docs.cloud.google.com/bigquery/docs/scheduling-queries).
- [Manage models with Model Registry](https://docs.cloud.google.com/bigquery/docs/managing-models-vertex).
- [`ML.VALIDATE_DATA_DRIFT`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-validate-data-drift)
  and [model monitoring](https://docs.cloud.google.com/bigquery/docs/model-monitoring-overview).
- [Connect Power BI to BigQuery](https://learn.microsoft.com/en-us/power-query/connectors/google-bigquery).
- [BigQuery pricing](https://cloud.google.com/bigquery/pricing), including BigQuery ML.
