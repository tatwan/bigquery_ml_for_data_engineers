# Lab 03: How to prepare data with TRANSFORM

## Goal

Find out what BigQuery ML already prepares for you, write the rest of the preparation inside the model with
`TRANSFORM`, and see why that is safer than preparing the same columns in your pipeline. We try the preprocessing
functions on a few numbers first, then add two prepared features to the duration model and measure what they gain.
In Part E, size bands computed in the pipeline over tonight's eight runs put two pipelines
in the wrong band. Nothing errors, and the predictions quietly change.

## What you will learn

- What BigQuery ML prepares on its own (empty values, text columns, scaling), and how to see it with
  `ML.FEATURE_INFO`.
- How BigQuery ML's preprocessing functions work, on numbers you can check by eye.
- How to find where a model's errors pile up, with `ML.PREDICT` and a `GROUP BY`.
- How to write preparation in `TRANSFORM`, see its output with `ML.TRANSFORM`, and measure what it gains.
- What training-serving skew is, why it raises no error, and which preparation belongs in the pipeline and which in
  the model.

## Before you start

You need `my_dataset.duration_v1` from [Lab 02](../02_Evaluate_Honestly/README.md) Part B. If you have not done Lab
02, run [`resources/catch_up.sql`](resources/catch_up.sql) first: it trains `duration_v1` exactly as Lab 02 does.
Everything runs in a sandbox. The SQL is also in [`03_lab.sql`](03_lab.sql).

---

## Part A: See What BigQuery ML Prepares for You

`duration_v1` trained on three columns, and one of them, `input_gb`, is empty on some rows. Training still worked.
Before we prepare anything ourselves, we look at what BigQuery did without being asked.

### Step 1: Read the training columns

```sql
SELECT input, min, max, ROUND(mean, 3) AS mean, null_count, category_count
FROM ML.FEATURE_INFO(MODEL my_dataset.duration_v1);
```

`ML.FEATURE_INFO` describes each feature over the training rows.

**What you should see:** three rows, one per feature:

![image-20261128132711414](images/image-20261128132711414.png)

27 of the 1,125 training runs have no `input_gb`. Numeric columns get a min, max and mean; the text column
`pipeline` gets a count of its categories instead.

### Step 2: Know what BigQuery did with them

Google's documentation on automatic preprocessing lists what happens to each kind of column. For the three columns
of `duration_v1`:

| Column | What BigQuery ML did on its own | When it is applied |
|---|---|---|
| `input_gb` (number, 27 empty) | Filled each empty value with the training mean, 0.831; then scaled the column so its mean is 0 and its spread 1 | In training, and again in every `ML.EVALUATE` and `ML.PREDICT`, with the training mean |
| `start_hour` (number) | Scaled the same way | Same |
| `pipeline` (text) | One yes/no column per value: eight columns. A value it never saw in training gets weight 0 | Same |

**Why scale?** `input_gb` in gigabytes and `start_hour` in hours would otherwise get weights of very different sizes. Scaling gives them comparable sizes while training; `ML.WEIGHTS` still reports the weights in the
original units, as Lab 01 read them.

These steps are safe because BigQuery stores what they learned (the mean, the spread, the list of categories) with
the model. The rest of this lab is about preparation BigQuery cannot guess: features you design yourself.

**Checkpoint A.** You can say what happened to the 27 empty `input_gb` values, and which number replaced them.

---

## Part B: Try the Preprocessing Functions on Small Numbers

BigQuery ML has functions for the preparation you design yourself. Each can run in an ordinary query, outside any
model, which makes them easy to try. We use a few trip distances in kilometres, one of them missing.

**Why this part comes before the run log.** Part D puts `ML.QUANTILE_BUCKETIZE` inside the model, and Part E shows
what goes wrong when the same kind of function runs in the pipeline. Both depend on how these functions read their
rows. On four or five numbers you can check every output by eye.

### Step 1: Fill a missing value

```sql
SELECT km, ML.IMPUTER(km, 'mean') OVER () AS km_filled
FROM UNNEST([2.0, 4.0, CAST(NULL AS FLOAT64), 6.0, 8.0]) AS km;
```

![image-20261128132743236](images/image-20261128132743236.png)

**What you should see:** the empty row becomes 5.0, the mean of 2, 4, 6 and 8; the other rows are unchanged.

`OVER ()` is the key part. It makes `ML.IMPUTER` an analytic function: it first reads **every row of the query** to
compute the mean, then fills each row. Keep that in mind: Part E depends on it.

### Step 2: Scale to the range 0 to 1

```sql
SELECT km, ML.MIN_MAX_SCALER(km) OVER () AS km_scaled
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;
```

![image-20261128132758948](images/image-20261128132758948.png)

**What you should see:** 2 becomes 0, 4 becomes 0.333, 6 becomes 0.667 and 8 becomes 1. The smallest value in the
rows becomes 0 and the largest 1: (km − 2) ÷ (8 − 2).

### Step 3: Make bands with cut points you choose

```sql
SELECT km, ML.BUCKETIZE(km, [3, 6]) AS km_band
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;
```

![image-20261128132819861](images/image-20261128132819861.png)

**What you should see:** `bin_1` for 2, `bin_2` for 4, `bin_3` for 6 and 8. The cut points 3 and 6 make three
bands; a value equal to a cut point (6) goes into the band that starts there.

### Step 4: Make bands with cut points from the data

`ML.BUCKETIZE` takes cut points you write. Its sibling `ML.QUANTILE_BUCKETIZE` chooses the cut points from the
data, so that each band holds about the same number of rows. That is the one we use on the run log. Try it with two
bands:

```sql
SELECT km, ML.QUANTILE_BUCKETIZE(km, 2) OVER () AS km_half
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km;
```

![image-20261128132833873](images/image-20261128132833873.png)

**What you should see:** not two and two. 2 is in `bin_1`; 4, 6 and 8 are all in `bin_2`.

**Why 4 lands in the upper band:** to split the rows in two, BigQuery picks the middle value as the cut point, and it
picks a value from the data: 4. A value equal to a cut point goes into the band that starts there, the same rule as
in Step 3, so 4 joins the upper band. On thousands of rows one value hardly matters; on four it moves a quarter of
them. Like `ML.IMPUTER`, `ML.QUANTILE_BUCKETIZE` needs `OVER ()`: it reads every row to choose the cut.

**Checkpoint B.** You can say what `OVER ()` makes `ML.IMPUTER`, `ML.MIN_MAX_SCALER` and `ML.QUANTILE_BUCKETIZE`
read before they return a value, and why `ML.BUCKETIZE` does not need it.

---

## Part C: Find Where the Model Makes Big Errors

A feature is worth designing when it fixes an error you can see. We look at `duration_v1`'s errors on the held-back
nights, split by whether a run started before or after 03:00, the time the warehouse backup starts.

```sql
SELECT
  start_hour >= 3 AS started_after_3am,
  COUNT(*) AS runs,
  ROUND(AVG(duration_min - predicted_duration_min), 1) AS avg_error_min,
  ROUND(AVG(ABS(duration_min - predicted_duration_min)), 1) AS mae_min
FROM ML.PREDICT(MODEL my_dataset.duration_v1, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
))
GROUP BY started_after_3am
ORDER BY started_after_3am;
```

![image-20261128132850167](images/image-20261128132850167.png)

`ML.PREDICT` keeps `duration_min` beside `predicted_duration_min`, so the difference is the error of each run, in
minutes. A positive `avg_error_min` means the runs took longer than predicted.

**What you should see:** two rows. 229 runs started before 03:00, with an average error of 1.3 minutes and an MAE
of 4.0; 56 runs started after 03:00, with 2.6 and 5.3.

**Read it:** the runs that start after 03:00 have larger errors, and they are mostly under-predicted. A linear
regression learns one weight for `start_hour`, the same for every hour. But the backup slows only the runs after
03:00, by about the same amount for each extra hour. The real pattern bends at 03:00, and one straight line cannot
bend. Both groups lean positive, and the after-03:00 group about twice as much.

---

## Part D: Add Features With TRANSFORM

We give the model two designed features:

- **`hours_after_backup`**: how many hours after 03:00 the run starts, and 0 before 03:00. `GREATEST(start_hour - 3,
  0)` writes it in one expression. With it, the model can learn a second weight that applies only after 03:00.
- **`size_band`**: `input_gb` in four bands, with cut points learned from the training rows by
  `ML.QUANTILE_BUCKETIZE`. Each of the four size bands can then get its own fixed cost.

### Step 1: Train `duration_v2`

```sql
CREATE OR REPLACE MODEL my_dataset.duration_v2
TRANSFORM (
  pipeline, input_gb, start_hour, duration_min,
  GREATEST(start_hour - 3, 0) AS hours_after_backup,
  ML.QUANTILE_BUCKETIZE(input_gb, 4) OVER () AS size_band
)
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';
```

**The yellow warning.** The model trains, and the job's **Job information** tab shows a yellow warning: "The input
data has NULL values in one or more columns: input_gb, size_band."

![image-20261128132949076](images/image-20261128132949076.png)

It is a warning, not an error, and here it is expected:

- `input_gb` is empty on 27 of the training runs (Part A, Step 1).
- `ML.QUANTILE_BUCKETIZE` cannot put an empty value in a band, so `size_band` is empty on the same 27 runs.
- BigQuery fills both on its own: an empty number with the training mean (0.831 for `input_gb`), and an empty
  category as a category of its own, so those 27 runs share one extra band.

The warning's advice, to replace the empty values yourself, matters only when empty means something specific in
your data. If an empty size meant "nothing to load", for example, 0 would be the right fill, not the average. Here
it means "the transfer tool did not report a size", so the average is a fair guess.

Read the statement in three blocks:

1. **The `SELECT` at the bottom** returns the same raw columns as `duration_v1`, from the same training nights.
2. **`TRANSFORM (...)`** turns those columns into what the model trains on. The four plain names pass the raw columns
   through; the two expressions add the designed features. Only what `TRANSFORM` lists reaches the model.
3. **`OPTIONS`** is unchanged from `duration_v1`.

BigQuery stores the `TRANSFORM` with the model, including what `ML.QUANTILE_BUCKETIZE` learned: the three cut points
of the four bands, computed over the 1,125 training runs. Every later `ML.EVALUATE` and `ML.PREDICT` applies the
same expressions with the same cut points. You pass only the raw columns.

**What you should see:** `duration_v2` under `my_dataset`.

### Step 2: See the features for tonight's runs

```sql
SELECT pipeline, input_gb, start_hour, hours_after_backup, size_band
FROM ML.TRANSFORM(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
))
ORDER BY input_gb;
```

`ML.TRANSFORM` runs only the `TRANSFORM` clause and returns its output. `TRANSFORM` lists `duration_min`, which
tonight's runs do not have yet, so we pass an empty one.

**What you should see:** 8 rows:

![image-20261128133039931](images/image-20261128133039931.png)

- `hours_after_backup` is 0 for the six runs that start before 03:00. store_scans starts at 3.63, so it gets 0.63;
  BigQuery shows 0.6299999..., because 3.63 − 3 cannot be stored exactly as a binary floating-point number. It is
  the same value.
- `size_band` comes from the training cut points, about 0.04, 0.42 and 1.0 GB: two small runs in `bin_1`, two in
  `bin_2`, and the four runs above 1 GB in `bin_4`. None of tonight's runs falls in `bin_3`.

### Step 3: Score version 2

```sql
SELECT ROUND(mean_absolute_error, 2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v2, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));
```

![image-20261128133223371](images/image-20261128133223371.png)

**What you should see:** `MAE` 3.67 and `R2` 0.99, against `duration_v1`'s 4.22 and 0.98 on the same 285 runs.

Run the Part C query again with `duration_v2` in place of `duration_v1`. **What you should see:** the after-03:00
group's MAE falls from about 5.3 to about 4.7, and the earlier group's from about 4.0 to about 3.4.

**Checkpoint D.** `duration_v2` exists; `ML.TRANSFORM` shows `hours_after_backup` and `size_band` for tonight; its
held-back MAE is 3.67.

---

## Part E: See What Goes Wrong When the Pipeline Prepares Features

The usual data engineering instinct is to compute `size_band` in the pipeline: a column in the feature table, filled
by the same job that loads tonight's runs. We test that idea on numbers first, then on tonight's runs.

### Step 1: Run the same function over different rows

First on numbers you can check. The same value, 4, scaled over two different sets of rows:

```sql
SELECT 'all four trips' AS rows_scaled, km, ML.MIN_MAX_SCALER(km) OVER () AS km_scaled
FROM UNNEST([2.0, 4.0, 6.0, 8.0]) AS km
UNION ALL
SELECT 'two short trips', km, ML.MIN_MAX_SCALER(km) OVER ()
FROM UNNEST([2.0, 4.0]) AS km
ORDER BY rows_scaled, km;
```

![image-20261128133243134](images/image-20261128133243134.png)

**What you should see:** 4 is scaled to 0.333 over all four trips, and to 1.0 over the two short trips. An analytic
function computes its statistic from the rows it is given, so the same input gets a different output when the rows
change.

### Step 2: Compare tonight's bands with the model's bands

A pipeline that computes quartile bands each night computes them over that night's rows. `NTILE(4)` does exactly
that: it sorts the rows and splits them into four equal groups. We use `NTILE` here because it is what a pipeline
job usually writes, and because `ML.QUANTILE_BUCKETIZE` over 8 rows would make the same mistake: either way the
cut points come from tonight's rows. We put its bands beside the ones `duration_v2` uses:

```sql
SELECT t.pipeline, t.input_gb,
       CONCAT('bin_', CAST(NTILE(4) OVER (ORDER BY t.input_gb) AS STRING)) AS band_from_tonight,
       m.size_band AS band_from_training
FROM my_dataset.tonight_runs AS t
JOIN ML.TRANSFORM(MODEL my_dataset.duration_v2, (
  SELECT *, CAST(NULL AS FLOAT64) AS duration_min FROM my_dataset.tonight_runs
)) AS m USING (pipeline)
ORDER BY t.input_gb;
```

![image-20261128133312687](images/image-20261128133312687.png)

**What you should see:** 8 rows. Six agree. `orders_to_lake` and `inventory_erp` are `bin_3` tonight and `bin_4` in
the model: two runs per band is all eight rows allow, whatever their sizes.

**Why this matters:** the model learned what `bin_4` means from training rows above about 1.0 GB. If the pipeline
sends `bin_3` for a 1.3 GB load, the model applies `bin_3`'s weight to it. Nothing fails: the query runs, a number
comes back, and it is a little wrong for two pipelines, every night, in a way no error reports. This is called
**training-serving skew**: the features at prediction time are computed differently from the features at training
time.

`TRANSFORM` prevents it because the cut points are stored with the model. The pipeline sends raw `input_gb`; the
model bands it with the training cut points.

**Lesson to Remember**

| Preparation | Where it belongs | Why |
|---|---|---|
| Per-row clean-ups: casts, trimming, unit conversions, joins, a fixed rule such as `GREATEST(start_hour - 3, 0)` | The pipeline, or `TRANSFORM` | The result does not depend on which other rows are present |
| Anything that learns a statistic from the rows: a mean to fill gaps, a min and max, quantile bands, a list of categories | `TRANSFORM` | The statistic must come from the training rows and be reused at prediction |

**Checkpoint E.** The two pipelines whose band differs, and one sentence on why the model's band is the right one.

---

## What you can do now

- Read `ML.FEATURE_INFO` and say what BigQuery ML filled, scaled and encoded on its own.
- Use `ML.IMPUTER`, `ML.MIN_MAX_SCALER`, `ML.BUCKETIZE` and `ML.QUANTILE_BUCKETIZE` in a query, and say what
  `OVER ()` reads.
- Find where a model's errors pile up with `ML.PREDICT` and a `GROUP BY`.
- Write designed features in `TRANSFORM`, check them with `ML.TRANSFORM`, and measure their gain on held-back nights.
- Spot training-serving skew, and put statistic-learning preparation in the model instead of the pipeline.

## Challenge

A boosted tree model splits a column wherever the data bends, so it might find the 03:00 bend without
`hours_after_backup`. Train `duration_trees`, a `BOOSTED_TREE_REGRESSOR` on the same raw columns and training nights
as `duration_v1` (no `TRANSFORM`), and score it on the held-back nights. Does it beat `duration_v1`'s 4.2, and
`duration_v2`'s 3.7?

⚠️ Boosted trees train much more slowly than linear regression, often 5 to 15 minutes in a sandbox. Start the
statement and read on while it runs.

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
CREATE OR REPLACE MODEL my_dataset.duration_trees
OPTIONS (
  model_type = 'BOOSTED_TREE_REGRESSOR',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';

SELECT mean_absolute_error, r2_score
FROM ML.EVALUATE(MODEL my_dataset.duration_trees, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));
```

We do not give a number here, because a tree's result depends on its settings and on BigQuery's run. Read yours
this way: below 4.2, the trees found something the straight line missed; near 3.7, about as much as our two designed features. Trees do not extend a trend beyond the training range, though. The largest input in the training nights is
5.765 GB; web_events read 6.793 GB on 21 November, and a tree predicts that run as if it were the largest it has
seen. A designed
feature in a linear model is often the simpler, more readable choice when you know where the bend is.

</details>

## Clean up

Keep `duration_v1` and `duration_v2`: Lab 04 serves them. `duration_trees` is not needed again:

```sql
DROP MODEL IF EXISTS my_dataset.duration_trees;
```

## Resources

- [Feature preprocessing overview](https://docs.cloud.google.com/bigquery/docs/preprocess-overview), with
  [automatic preprocessing](https://docs.cloud.google.com/bigquery/docs/auto-preprocessing) and
  [manual preprocessing](https://docs.cloud.google.com/bigquery/docs/manual-preprocessing).
- [The `TRANSFORM` clause](https://docs.cloud.google.com/bigquery/docs/bigqueryml-transform) and
  [`ML.TRANSFORM`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-transform).
- [`ML.FEATURE_INFO`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-feature).
- [Create a boosted tree classification model](https://docs.cloud.google.com/bigquery/docs/boosted-tree-classifier-tutorial):
  Google's tutorial for the tree models.
