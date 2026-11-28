# Lab 00: How to set up BigQuery for these labs

**BigQuery sandbox (free, no card) | Practises: finding your way in BigQuery | Run first**

## Goal

Create a BigQuery project, a dataset called `my_dataset`, and the two tables every later lab reads, then prove all
of it with one query. When every line of that query shows ✅, you are ready for Lab 01.

## What you will learn

- How to open BigQuery Studio in a sandbox project, and what the sandbox lets you do for free.
- How BigQuery names things (`project.dataset.table`) and how that maps to the platform you use.
- How to load a CSV file into a table, and check the types BigQuery chose.
- How to check a load with one query before you build anything on it.

## BigQuery's names, mapped to yours

Every table in BigQuery has a three-part name: `project.dataset.table`.

| BigQuery | Databricks (Unity Catalog) | Azure SQL, Synapse, Redshift | What it is |
|---|---|---|---|
| project | catalog | database (Redshift: database; Synapse: workspace or database) | Who pays, and the top of the name |
| dataset | schema | schema | A folder of tables, views and models, in one location |
| table | table | table | Rows and columns |

A dataset can also hold **models**. From Lab 01 on, every model we train sits in `my_dataset` beside the tables.
When a query names only `my_dataset.pipeline_runs`, BigQuery uses the project selected in BigQuery Studio.

## Step 1: Open BigQuery in a sandbox project

The [BigQuery sandbox](https://docs.cloud.google.com/bigquery/docs/sandbox) is BigQuery without a billing account.
You need only a Google account.

1. Open [console.cloud.google.com/bigquery](https://console.cloud.google.com/bigquery) and sign in.
2. If you have no project yet, BigQuery asks you to create one. Give it a name (for example `bqml-labs`) and create
   it. If you already have projects, use the project picker at the top of the page and choose **New project**.
3. Select the new project in the project picker. A **Sandbox** label at the top of BigQuery Studio tells you the
   project has no billing account.
4. Copy the **project ID** (not the name) from the project picker. Some tools ask for it later.

**What the sandbox gives you,** per Google's sandbox page (read November 2026): 10 GiB of storage for the project's
lifetime (deleting data does not give it back), 1 TiB of queries a month, and tables and views that expire 60 days
after they are created. It does not allow `INSERT`, `UPDATE`, `DELETE` or `MERGE`, streaming, or scheduled queries.
The labs work inside these limits; the few steps that need billing are marked ⚠️.

## Step 2: Create the dataset

In BigQuery Studio, open a new query tab (the **+** next to the open tabs, or **SQL query**), paste this and select
**Run**:

```sql
CREATE SCHEMA IF NOT EXISTS my_dataset OPTIONS (location = 'US');
```

`CREATE SCHEMA` makes a dataset; BigQuery's SQL calls a dataset a schema, as Databricks and SQL Server do.
`location = 'US'` puts it in the US multi-region, where Google's public datasets used in Lab 01 also live. A query
can join tables only within one location.

**What you should see:** "This statement created a new dataset named ...my_dataset". In the **Explorer** pane on the
left, your project now shows `my_dataset` (refresh the pane if it does not).

## Step 3: Download the two CSV files

From this repository's [`data/`](../data/README.md) folder, download
[`pipeline_runs.csv`](../data/pipeline_runs.csv) and [`tonight_runs.csv`](../data/tonight_runs.csv) to your
computer. On GitHub, open each file and use the **Download raw file** button.

## Step 4: Load the run log into `pipeline_runs`

1. In the Explorer, select the three dots next to `my_dataset`, then **Create table**.
2. **Source:** Create table from **Upload**; select `pipeline_runs.csv`; file format **CSV**.
3. **Destination:** your project, dataset `my_dataset`, table name `pipeline_runs`.
4. **Schema:** tick **Auto detect**.
5. Select **Create table**.

![image-20261128125414958](images/image-20261128125414958.png)

**What auto-detect does:** BigQuery reads a sample of the file and chooses a type for each column. It sees that the
first line is all text and the lines below it are not, so it uses that line for the column names. On this file it
chooses DATE for `run_date`, TIMESTAMP for `started_at` and `finished_at`, BOOLEAN for `missed_sla`, INTEGER or FLOAT
for the numbers and STRING for the text. Check 5 in Step 6 confirms the two types the later labs depend on most.

**What you should see:** a load job that succeeds, and `pipeline_runs` under `my_dataset`. Open it: the **Schema**
tab lists 13 columns, and the **Details** tab says 1,440 rows.

## Step 5: Load tonight's runs into `tonight_runs`

The same steps with `tonight_runs.csv` and table name `tonight_runs`, with **Auto detect** ticked.

**What you should see:** `tonight_runs` with 8 rows and 5 columns. It has no `duration_min` column: that is the
value the labs predict.

## Step 6: Check everything in one query

Paste this query (it is also in [`00_check_setup.sql`](00_check_setup.sql)) and run it. Each row is one check.

```sql
SELECT check_name, IF(passed, '✅', '❌') AS result, found
FROM (
  SELECT 1 AS n, 'pipeline_runs has 1,440 rows' AS check_name,
         COUNT(*) = 1440 AS passed, CAST(COUNT(*) AS STRING) AS found
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 2, '8 pipelines over 180 nights',
         COUNT(DISTINCT pipeline) = 8 AND COUNT(DISTINCT run_date) = 180,
         FORMAT('%d pipelines, %d nights', COUNT(DISTINCT pipeline), COUNT(DISTINCT run_date))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 3, 'nights from 2026-05-28 to 2026-11-23',
         MIN(run_date) = '2026-05-28' AND MAX(run_date) = '2026-11-23',
         FORMAT('%t to %t', MIN(run_date), MAX(run_date))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 4, '30 failed runs, 90 missed the SLA, 30 have no input_gb',
         COUNTIF(status = 'failed') = 30 AND COUNTIF(missed_sla) = 90 AND COUNTIF(input_gb IS NULL) = 30,
         FORMAT('%d failed, %d missed, %d no size',
                COUNTIF(status = 'failed'), COUNTIF(missed_sla), COUNTIF(input_gb IS NULL))
  FROM my_dataset.pipeline_runs
  UNION ALL
  SELECT 5, 'run_date is a DATE and started_at a TIMESTAMP',
         LOGICAL_AND((column_name = 'run_date' AND data_type = 'DATE')
                  OR (column_name = 'started_at' AND data_type = 'TIMESTAMP')),
         STRING_AGG(column_name || ' ' || data_type, ', ')
  FROM my_dataset.INFORMATION_SCHEMA.COLUMNS
  WHERE table_name = 'pipeline_runs' AND column_name IN ('run_date', 'started_at')
  UNION ALL
  SELECT 6, 'tonight_runs has 8 rows', COUNT(*) = 8, CAST(COUNT(*) AS STRING)
  FROM my_dataset.tonight_runs
  UNION ALL
  SELECT 7, 'the public penguins table is readable', COUNT(*) = 344, CAST(COUNT(*) AS STRING)
  FROM `bigquery-public-data.ml_datasets.penguins`
)
ORDER BY n;
```

**What you should see:** seven rows, each with ✅:

![image-20261128125625328](images/image-20261128125625328.png)

A ✅ on check 1 to 6 means the tables match the files exactly; check 7 means your project can read Google's public
datasets. None of them checks a model yet: that starts in Lab 01.

## A billed project, for the steps marked ⚠️

Labs 00 to 05 run in the sandbox. Two things need billing: `INSERT` in Lab 04 (the sandbox route is given beside
it) and the Gemini bonus lab. Each is marked, and each lab can be finished without it. To run them:

1. Create a second project with a billing account (new Google Cloud accounts usually get free trial credit; check
   the current offer on Google's page).
2. Turn on the **BigQuery API**, and for the bonus lab the **Vertex AI API** (`aiplatform.googleapis.com`). Google
   now groups Vertex AI under Gemini Enterprise Agent Platform; the API keeps its name.
3. Repeat Steps 2 to 6 in that project.

The labs' queries name only `my_dataset`, never a project, so the same SQL runs in whichever project is selected.

## Troubleshooting

| What you see | Likely cause | What to do |
|---|---|---|
| `Not found: Dataset ...:my_dataset` | Another project is selected | Choose your project in the project picker, then run again |
| Check 1 or 4 shows other counts | A file was loaded twice (Append) or the wrong file went into a table | Load the file again with **Overwrite table** under Advanced options |
| Check 5 shows another type, such as `STRING` | Auto-detect chose a different type | Load the file again with a typed schema (below) and **Overwrite table** |
| Check 7 fails with "Access Denied" | Your organisation blocks public datasets | Use a personal Google account for the labs, or ask your administrator |
| `Cannot read and write in different locations` | `my_dataset` was created outside `US` | Delete the dataset and run Step 2 again |
| A table you loaded weeks ago is gone | Sandbox tables expire after 60 days | Load the two files again (Steps 4 and 5) |

If auto-detect ever chooses a wrong type, type the schema in yourself. In **Create table**, leave **Auto detect**
off, turn on **Edit as text** under Schema and paste the line for the table. Then open **Advanced options** and set
**Header rows to skip** to `1`, because without auto-detect BigQuery would load the header line as a row.

For `pipeline_runs`:

```text
run_date:DATE,pipeline:STRING,source_type:STRING,started_at:TIMESTAMP,start_hour:FLOAT,rows_loaded:INTEGER,input_gb:FLOAT,retries:INTEGER,duration_min:FLOAT,finished_at:TIMESTAMP,missed_sla:BOOLEAN,status:STRING,error_message:STRING
```

For `tonight_runs`:

```text
run_date:DATE,pipeline:STRING,source_type:STRING,start_hour:FLOAT,input_gb:FLOAT
```

## Resources

- [Use the BigQuery sandbox](https://docs.cloud.google.com/bigquery/docs/sandbox): what is free and what is not.
- [Load CSV data from local files](https://docs.cloud.google.com/bigquery/docs/loading-data-local): every upload option.
- [Datasets](https://docs.cloud.google.com/bigquery/docs/datasets-intro) and
  [dataset locations](https://docs.cloud.google.com/bigquery/docs/locations).
