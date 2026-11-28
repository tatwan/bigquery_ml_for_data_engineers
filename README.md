![BigQuery ML Data Engineering Labs](images/BigQuery ML Data Engineering Labs.png)

# BigQuery ML for Data Engineers: labs

Hands-on tutorials for data engineers who write SQL every week, on Databricks, Azure SQL, Synapse, Fabric or
Redshift, and want to train, judge and serve machine learning models without leaving SQL. Every lab runs in
BigQuery Studio in the browser. You type no Python, and you install nothing, apart from Power BI Desktop for one
optional part.

Across the labs we work on one table: the run log of a data team's eight nightly pipelines, 180 nights and one row
per run. Each lab asks it a question a data engineer would ask: how long will tonight's runs take, which ones will
miss the 06:00 deadline, and was last Saturday's load complete? The log is made up for these labs, with a few
problems planted on purpose, so every answer can be checked.

## The labs

| Lab | What you do | Project |
|---|---|---|
| [00 Set up BigQuery](00_Set_Up_BigQuery/README.md) | Create a free sandbox project, load the run log and check the load in one query | Run first |
| [01 Train, evaluate and predict](01_Train_Evaluate_And_Predict/README.md) | Train a first model on penguins, then predict tonight's run durations, and see why two extra columns break the model | Sandbox |
| [02 Evaluate honestly](02_Evaluate_Honestly/README.md) | Score a model on nights it never saw, beat a baseline written in plain SQL, and pick a yes/no threshold by what a miss costs | Sandbox |
| [03 Prepare data with TRANSFORM](03_Prepare_Data_With_TRANSFORM/README.md) | See what BigQuery ML prepares by itself, put your own preparation inside the model, and catch a silent training-serving mismatch | Sandbox |
| [04 Serve predictions](04_Serve_Predictions/README.md) | Serve predictions through a view and a table, swap in a new model version without touching the report, and watch inputs and cost | Sandbox, one optional billed step |
| [05 Forecast and flag](05_Forecast_And_Flag/README.md) | Forecast rows loaded per night with a band, and find the night that reported success but loaded a third of its data | Sandbox |
| [Bonus: Gemini in SQL](Bonus_Gemini_In_SQL/README.md) | Turn 30 error messages into typed columns with `AI.GENERATE` | ⚠️ Billed |

Labs 01 to 05 build on each other: the same dataset, and models that later labs reuse. If you open a lab out of
order, its **Before you start** section gives a catch-up script that creates what it needs.

## Setup

You need a Google account. [Lab 00](00_Set_Up_BigQuery/README.md) walks through creating a BigQuery sandbox
project (no credit card), creating the dataset and loading the two CSV files from [`data/`](data/README.md). The
sandbox is enough for everything except `INSERT` in Lab 04 (which has a sandbox route beside it) and the Gemini bonus
lab; those are marked ⚠️ and need a project with billing turned on.

## How to read a lab

Each lab folder has three files:

- `README.md`: what the lab is for, what you will learn, the parts and the checkpoints.
- `GUIDE.md`: the tutorial itself. Each step says why it is there, gives the SQL to paste into BigQuery Studio, and
  tells you what you should see and what to do if it fails.
- A `.sql` file with every statement of the guide in order, if you prefer to copy from one file.

Read the guide's text even when the SQL looks obvious: it explains what each result means and what it does not
prove. Each lab ends with a challenge (with one way to do it, folded away) and links to Google's documentation.

**About the expected values.** Counts, dates and plain-SQL results are exact. Model scores and predictions are
written "about": BigQuery's random split, its approximate quantiles and its forecasting search can move them a
little from run to run.

## Data

[`data/pipeline_runs.csv`](data/pipeline_runs.csv) (1,440 runs) and [`data/tonight_runs.csv`](data/tonight_runs.csv)
(the 8 runs of the next night). Both are made up for these labs; [`data/README.md`](data/README.md) describes every
column. Lab 01 also reads Google's public `bigquery-public-data.ml_datasets.penguins` table.
