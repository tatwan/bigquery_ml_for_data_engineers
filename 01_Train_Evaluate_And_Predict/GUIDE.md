# Lab 01: How to train, evaluate and predict with BigQuery ML

## Goal

Train a model that predicts how long each pipeline run will take, read its score and what it learned, and use it to
predict tonight's eight runs, all in SQL. We start with Google's penguin table, where the whole loop fits in three
statements, then do the same on the run log. In the last part, a model with two more columns scores better, and
then cannot predict tonight at all.

## What you will learn

- How to train a model with `CREATE MODEL`, and what each line of the statement does.
- How to tell the label from the features, and which columns of a table can be features.
- How to read `ML.EVALUATE`'s mean absolute error and R² in the label's own units.
- How to read the weights a linear regression learned with `ML.WEIGHTS`.
- How to predict new rows with `ML.PREDICT` and find the predicted column.
- Why a column the run itself writes cannot be a feature, even when it improves the score.

## Before you start

You need [Lab 00](../00_Set_Up_BigQuery/README.md) done: `my_dataset` with `pipeline_runs` and `tonight_runs`. Work
in BigQuery Studio, in your sandbox project. Open a new query tab for each step, paste the SQL, run it, and compare
what you get with **What you should see**. Every statement is also in [`01_lab.sql`](01_lab.sql).

Training a model takes about a minute in this lab; BigQuery shows the job running under the editor.

---

## Part A: Train a First Model on Penguins

Before our own data, we use a table everyone can picture: 344 penguins measured on three islands in Antarctica,
which Google publishes as a public dataset. The question is simple: from a penguin's species, island, sex and three
measurements, how heavy is it? Three statements answer it, and the same three statements carry Labs 01 to 04.

### Step 1: Look at the rows the model will learn from

```sql
SELECT species, island, culmen_length_mm, culmen_depth_mm, flipper_length_mm, sex, body_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
LIMIT 5;
```

**What you should see:** five penguins. One row is one penguin. `culmen` is the ridge of the beak; its length and
depth are in millimetres, and `body_mass_g` is the weight in grams.

![image-20261128125745784](images/image-20261128125745784.png)

Two words carry through every lab:

- The **label** is the column we want the model to predict: here, `body_mass_g`.
- The **features** are the columns the model may use to predict it: here, the other six.

A model learns, from rows where the label is known, a rule that turns features into a label. Then it applies that
rule to rows where the label is not known yet.

Run this too, and keep the result open; Step 4 needs the exact species names:

```sql
SELECT species, COUNT(*) AS penguins, ROUND(AVG(body_mass_g)) AS avg_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
GROUP BY species;
```

**What you should see:** three species: 152 Adelie penguins averaging 3,701 g, 68 Chinstrap penguins averaging
3,733 g and 124 Gentoo penguins averaging 5,076 g. Gentoo penguins are the heavy ones.

![image-20261128125822401](images/image-20261128125822401.png)

### Step 2: Train a linear regression model

```sql
CREATE OR REPLACE MODEL my_dataset.penguins_weight
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['body_mass_g']
) AS
SELECT species, island, culmen_length_mm, culmen_depth_mm, flipper_length_mm, sex, body_mass_g
FROM `bigquery-public-data.ml_datasets.penguins`
WHERE body_mass_g IS NOT NULL;
```

Read it line by line:

| Line | What it does |
|---|---|
| `CREATE OR REPLACE MODEL my_dataset.penguins_weight` | Creates a model object in the dataset, beside the tables, or replaces one with the same name |
| `model_type = 'LINEAR_REG'` | Linear regression: the prediction is a starting number plus one weight times each feature |
| `input_label_cols = ['body_mass_g']` | The label. Every other column the `SELECT` returns becomes a feature |
| `AS SELECT ... WHERE body_mass_g IS NOT NULL` | The training rows: an ordinary query. Two penguins have no weight, so they cannot teach anything |

**What you should see:** no results grid. The **Results** tab says the statement created a new model, and
`penguins_weight` appears under `my_dataset` in the Explorer with a model icon.

**Why linear regression first?** It predicts a number, it trains in seconds, and what it learns is a list of
weights you can read. In this table it learns roughly: start from a fixed number of grams, add some grams for each
millimetre of flipper, add more for a Gentoo or a male. `species`, `island` and `sex` are text, so BigQuery turns
each one into yes/no columns (one per value) before training. You did not write that step; Lab 03 shows what else
BigQuery prepares on its own.

Open the job's **Execution graph** tab to see the four stages BigQuery ran: **Validate** (check the statement and
the columns), **Preprocess** (prepare the columns, such as those yes/no columns), **Train** (learn the weights) and
**Evaluate** (score the model, which Step 3 reads).

![image-20261128125915351](images/image-20261128125915351.png)

### Step 3: Read the model's score

```sql
SELECT *
FROM ML.EVALUATE(MODEL my_dataset.penguins_weight);
```

**What you should see:** one row of metrics. Two of them matter here:

- `mean_absolute_error` about 227: on average, a prediction is off by about 227 grams. Penguins in this table weigh
  between about 2,700 and 6,300 g, so that is a small error.
- `r2_score` about 0.87: the model explains about 87% of how much the weights vary. 0 would mean "no better than
  predicting the average weight for every penguin"; 1 would mean no error at all.

These match the values on Google's own tutorial page for this table.

**Important:** this score is measured on the same penguins the model trained on. With fewer than 500 rows,
BigQuery's default split (`AUTO_SPLIT`) keeps every row for training and `ML.EVALUATE` scores the training rows. A
model always looks better on rows it has seen. Lab 02 scores a model on rows it never saw.

### Step 4: Predict the weight of two penguins

`ML.PREDICT` takes a model and a table or query with the feature columns, and returns the same rows with a
prediction added. Here we describe two penguins ourselves. Copy the species names exactly from Step 1's output if
yours differ.

```sql
SELECT species, sex, flipper_length_mm, ROUND(predicted_body_mass_g) AS predicted_g
FROM ML.PREDICT(MODEL my_dataset.penguins_weight, (
  SELECT 'Gentoo penguin (Pygoscelis papua)' AS species, 'Biscoe' AS island,
         50.0 AS culmen_length_mm, 15.0 AS culmen_depth_mm, 220.0 AS flipper_length_mm, 'MALE' AS sex
  UNION ALL
  SELECT 'Adelie Penguin (Pygoscelis adeliae)', 'Torgersen', 38.0, 18.0, 190.0, 'FEMALE'
));
```

![image-20261128130157200](images/image-20261128130157200.png)

**What you should see:** two rows. The large male Gentoo is predicted at 5,364 g, the small female Adelie at
3,469 g. The new column is called `predicted_body_mass_g`: `ML.PREDICT` always names it `predicted_` plus the
label's name.

**Important:** a category the model never saw does not raise an error. If you type `'Gentoo'` instead of the full
species name, BigQuery gives that value a weight of 0 and still returns a number, a wrong one. Check category values
against the training data.

**Checkpoint A.** You have a model `penguins_weight`, its MAE (about 227 g) and R² (about 0.87), and two predicted
weights. You can say which column is the label and which are the features.

---

## Part B: Read the Run Log as Training Data

Now our own question. Eight pipelines run every night, and tonight's runs are listed in `tonight_runs` with their
start time and input size. We want to know how long each will take, so that we see in advance whether `web_events`
will finish before the 06:00 deadline. The run log holds 180 nights of answers.

### Step 1: Look at one night

```sql
SELECT pipeline, start_hour, input_gb, rows_loaded, retries, duration_min, status
FROM my_dataset.pipeline_runs
WHERE run_date = '2026-11-23'
ORDER BY start_hour;
```

**What you should see:** 8 rows, one per pipeline, the last night in the log. `start_hour` is hours after midnight
(2.84 is about 02:50). Read the web_events row aloud: "web_events started at about 02:50, read 4.687 GB, wrote
20,394,739 rows, was not retried and ran for 157.3 minutes, about two and a half hours."

### Step 2: Sort the columns into "known before the run" and "written by the run"

Our label is `duration_min`. A feature must be something we know when we make the prediction: tonight, before the
runs start.

| Known before the run starts | Written by the run itself |
|---|---|
| `pipeline`, `source_type`, `start_hour`, `input_gb` | `rows_loaded`, `retries`, `duration_min`, `finished_at`, `missed_sla`, `status`, `error_message` |

Now look at `tonight_runs`:

```sql
SELECT * FROM my_dataset.tonight_runs ORDER BY start_hour;
```

**What you should see:** 8 rows with the left-hand columns plus `run_date`, which is 2026-11-24 for every row. Tonight's table cannot
have the right-hand columns: they do not exist until the runs finish.

We use three of the four known columns. Each pipeline always has the same source type, so `pipeline` already
carries what `source_type` would tell the model; the challenge tries `source_type` instead.

**Checkpoint B.** You can name the label (`duration_min`) and the three features we will use (`pipeline`,
`input_gb`, `start_hour`), and say why `rows_loaded` is not one of them.

---

## Part C: Train the Duration Model and Read Its Score

### Step 1: Train `duration_v0`

```sql
CREATE OR REPLACE MODEL my_dataset.duration_v0
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min']
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';
```

The statement has the same shape as the penguin model. Two choices are new:

- **`WHERE status = 'success'`.** A failed run's duration is the time until it failed, not the time the work takes.
  Training on those rows would teach the model that some runs are short for no visible reason.
- **Three features, chosen by name.** The `SELECT` decides the features; nothing else in the table is used.

**What you should see:** `duration_v0` under `my_dataset`. It trained on the 1,410 successful runs.

### Step 2: Read its score

```sql
SELECT ROUND(mean_absolute_error, 2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v0);
```

![image-20261128130325301](images/image-20261128130325301.png)

`ROUND(..., 2)` keeps two decimals, and `AS MAE` and `AS R2` give the columns short names.

**What you should see:** one row, `MAE` about 3.9 and `R2` about 0.98 (we got 3.88 and 0.98). The MAE is in the
label's units, so the model's predictions are off by about 4 minutes on average, for successful runs that take between 1 and
225 minutes.

This time the score is not on the training rows. With 1,410 rows (between 500 and 50,000), `AUTO_SPLIT` put a random
20%, about 280 runs, aside before training and scored the model on them. Because the split is random, your numbers
can differ a little from ours, and they change each time you train.

30 runs have no `input_gb` (Lab 00, check 4), and training still worked. BigQuery filled those empty
values with the column's average, for training and for prediction. Lab 03 looks at what else it does on its own.

**Checkpoint C.** `duration_v0` exists, with an MAE of about 3.9 minutes and an R² of about 0.98.

---

## Part D: Read What the Model Learned

A linear regression learns one weight per feature. Reading them tells you whether the model learned something
sensible.

```sql
SELECT processed_input, ROUND(weight, 1) AS weight
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0);
```

![image-20261128131022026](images/image-20261128131022026.png)

**What you should see:** four rows, one per input the model learned from, plus its starting number. Read them in
minutes:

- `input_gb` 20.4: each extra gigabyte of input adds about 20 minutes.
- `start_hour` 24.4: each hour later a run starts adds about 24 minutes.
- `__INTERCEPT__` −3,534.7: the intercept, the starting number every prediction begins from.
- `pipeline` null: it is text, so it has one weight per pipeline, in a column this query did not select (below).

The weights are in minutes because the label is in minutes. Your values can differ a little from ours, because of the
random split.

The `input_gb` weight is what you would expect from a load job. The `start_hour` weight is less obvious, and it is
real: the warehouse backup starts at 03:00 and shares the warehouse, so late runs are slower. A straight line
spreads that slowdown evenly over every hour, which is not quite how it happens. Lab 03 comes back to it.

An intercept of −3,535 minutes looks wrong for runs that take minutes. It makes sense only together with the
pipeline weights. To see them, select every column:

```sql
SELECT *
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0);
```

![image-20261128131319948](images/image-20261128131319948.png)

**What you should see:** the same four rows, now with `category_weights`, an array with one entry per pipeline.
BigQuery Studio shows the array as eight lines inside the `pipeline` row, each with a `category` (the pipeline's
name) and a `weight`. For the three other rows the array is empty, shown as null.

To read the array as ordinary rows, `UNNEST` it:

```sql
SELECT cw.category AS pipeline, ROUND(cw.weight, 1) AS weight
FROM ML.WEIGHTS(MODEL my_dataset.duration_v0), UNNEST(category_weights) AS cw
WHERE processed_input = 'pipeline'
ORDER BY weight DESC;
```

![image-20261128131144923](images/image-20261128131144923.png)

**What you should see:** 8 rows, every weight between about 3,477 and 3,524: ads_spend highest at 3,524.3, store_scans
lowest at 3,476.6.

### How the intercept and the pipeline weights add up

Every run belongs to exactly one pipeline, so every prediction adds the intercept and one pipeline weight. Only their
sum reaches the prediction: the pipeline's own starting point. For ads_spend that is 3,524.3 − 3,534.7 = −10.4
minutes; for store_scans, 3,476.6 − 3,534.7 = −58.1 minutes.

Check it on tonight's store_scans run, which reads 1.666 GB and starts at 3.63:

−58.1 + 20.4 × 1.666 + 24.4 × 3.63 = −58.1 + 34.0 + 88.6 = **64.5 minutes**

Part E's `ML.PREDICT` gives 64.6 for the same run; the 0.1 is rounding in the weights we copied.

**Why ±3,500?** With an intercept and a yes/no column for every pipeline, the model can move any amount between the
intercept and the eight pipeline weights without changing a single prediction: add 100 to every pipeline weight,
take 100 off the intercept, and every sum stays the same. The training found one of those splits. So read a pipeline
weight only against another pipeline weight: store_scans' starting point is 3,524.3 − 3,476.6 = 47.7 minutes below
ads_spend's. A negative starting point is fine too: it is where a pipeline starts before its size and start time
are added, and store_scans starts late, so its start hour alone adds about 89 minutes.

**Checkpoint D.** You can read the `input_gb` and `start_hour` weights in minutes, and work out one pipeline's
starting point from its weight and the intercept.

**What the weights do not prove:** they describe this log. They say how duration moved with size and start time on
these 180 nights, not that a bigger file causes the delay on every platform.

---

## Part E: Predict Tonight's Runs

### Step 1: Predict a duration for each run

```sql
SELECT pipeline, start_hour, input_gb, ROUND(predicted_duration_min, 1) AS predicted_min
FROM ML.PREDICT(MODEL my_dataset.duration_v0, TABLE my_dataset.tonight_runs)
ORDER BY start_hour;
```

`TABLE my_dataset.tonight_runs` passes the whole table. `ML.PREDICT` finds the three feature columns by name and
ignores the others.

**What you should see:** 8 rows, about these values (minutes; web_events the longest at about 155):

![image-20261128131359460](images/image-20261128131359460.png)

### Step 2: Turn durations into finish times

A duration is only half the answer: the team wants to know when each run will finish, against the 06:00 deadline.

```sql
SELECT pipeline,
       TIME_ADD(TIME '00:00:00',
                INTERVAL CAST(ROUND(start_hour * 60 + predicted_duration_min) AS INT64) MINUTE) AS predicted_finish
FROM ML.PREDICT(MODEL my_dataset.duration_v0, TABLE my_dataset.tonight_runs)
ORDER BY predicted_finish DESC;
```

![image-20261128131418985](images/image-20261128131418985.png)

`start_hour * 60` is the start in minutes after midnight; adding the predicted minutes gives the finish in minutes,
and `TIME_ADD` writes it as a clock time.

**What you should see:** 8 rows, latest first: `web_events` at 05:45, then `store_scans` at 04:42.

**Read it:** web_events is predicted to finish about 15 minutes before the deadline. The model is off by about 4
minutes on average, and some runs by much more, so 15 minutes is a margin, not a guarantee. Deciding how far to trust
it is Lab 02's subject.

**Checkpoint E.** Eight predicted durations, and web_events' predicted finish at about 05:45.

---

## Part F: Add Two More Columns and Watch the Prediction Fail

A natural idea: the more columns the model gets, the better it predicts. `rows_loaded` and `retries` both clearly affect
how long a run takes. Let us add them.

**Predict first:** will the score improve? And will the model still predict tonight?

### Step 1: Train a model with the two extra columns

```sql
CREATE OR REPLACE MODEL my_dataset.duration_leaky
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min']
) AS
SELECT pipeline, input_gb, start_hour, rows_loaded, retries, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';

SELECT mean_absolute_error, r2_score
FROM ML.EVALUATE(MODEL my_dataset.duration_leaky);
```

**What you should see:** a better score: an MAE of about 3.4 minutes (we got 3.41) and an R² of about 0.99, against
`duration_v0`'s 3.9 and 0.98. Retries add minutes,
and now the model can see them.

![image-20261128131502928](images/image-20261128131502928.png)

### Step 2: Predict tonight with it

```sql
SELECT pipeline, predicted_duration_min
FROM ML.PREDICT(MODEL my_dataset.duration_leaky, TABLE my_dataset.tonight_runs);
```

**What you should see:** ❌ an error, not a result: "Invalid table-valued function ML.PREDICT. Column rows_loaded is
not found in the input data to the PREDICT function." The model needs `rows_loaded`, and tonight's table does not
have it.

![image-20261128131523824](images/image-20261128131523824.png)

**Why it fails:** the model learned to use `rows_loaded` and `retries`, so it needs them to predict. Tonight they do
not exist: the run writes them when it finishes. A model that needs the answer's own by-products to predict the
answer is called **leaky**: information from after the moment of prediction leaked into its features. Here the leak caused an error, because the columns are missing. In real tables the leaked column often exists at prediction time with a
wrong value (a status filled in later, a total updated overnight), and then nothing errors: the model just performs
worse in production than in its evaluation.

**Key lesson:** choose features by asking "will I know this value at the moment I predict?", not "does this column
improve the score?".

**Checkpoint F.** `duration_leaky` scores better than `duration_v0` and cannot predict `tonight_runs`. You can say
why in one sentence.

---

## What you can do now

- Train a model with `CREATE MODEL`, naming the model type, the label and the training rows.
- Tell the label from the features, and keep out any column that only exists after the event you predict.
- Read `ML.EVALUATE`'s MAE in the label's units and R² against "predict the average", and say which rows it scored.
- Read a linear model's weights with `ML.WEIGHTS`, in minutes per unit.
- Predict new rows with `ML.PREDICT` and use `predicted_<label>` in ordinary SQL.

## Challenge

Train `duration_by_source`, the same model with `source_type` in place of `pipeline` (three values instead of
eight). Compare its MAE with `duration_v0`'s, and predict tonight's runs with it. Look at `customers_cdc` in
particular.

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
CREATE OR REPLACE MODEL my_dataset.duration_by_source
OPTIONS (model_type = 'LINEAR_REG', input_label_cols = ['duration_min']) AS
SELECT source_type, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success';

SELECT mean_absolute_error, r2_score FROM ML.EVALUATE(MODEL my_dataset.duration_by_source);

SELECT pipeline, source_type, ROUND(predicted_duration_min, 1) AS predicted_min
FROM ML.PREDICT(MODEL my_dataset.duration_by_source, TABLE my_dataset.tonight_runs)
ORDER BY start_hour;
```

The MAE rises to about 6 minutes and R² falls to about 0.94: pipelines of the same source type have different fixed
overheads, and three categories cannot hold eight overheads. `customers_cdc` is predicted at about −1 minute. A
straight line has no notion that a duration cannot be negative; with fewer, coarser features, a small run falls
below zero. Here the cause is coarser features: three source types cannot hold eight overheads.

</details>

## Clean up

Keep `duration_v0`; later labs train their own models from the same tables. The penguin, leaky and challenge models
are not needed again:

```sql
DROP MODEL IF EXISTS my_dataset.penguins_weight;
DROP MODEL IF EXISTS my_dataset.duration_leaky;
DROP MODEL IF EXISTS my_dataset.duration_by_source;
```

## Resources

- [Create a linear regression model](https://docs.cloud.google.com/bigquery/docs/linear-regression-tutorial):
  Google's penguin tutorial, with `ML.EXPLAIN_PREDICT` for explaining single predictions.
- [The `CREATE MODEL` statement for linear and logistic regression](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-create-glm):
  every option, including `DATA_SPLIT_METHOD`.
- [`ML.EVALUATE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-evaluate),
  [`ML.PREDICT`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-predict) and
  [`ML.WEIGHTS`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-weights).
- [Introduction to BigQuery ML](https://docs.cloud.google.com/bigquery/docs/bqml-introduction): every model type,
  for when linear regression is not the right question.
