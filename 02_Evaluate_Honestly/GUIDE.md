# Lab 02: How to evaluate a model honestly

## Goal

Judge a model the way you will use it: on nights it never saw, against a simple rule you could write in plain SQL,
and with the metric that matches the decision. We start with ten rain forecasts you can count on your fingers, then
score the duration model on the run log's last 36 nights, and then build a yes/no model: will a run miss the 06:00
deadline? In Part D, a rule that always answers "on time" is 94% accurate and has never caught a single late run,
and our model, at its default setting, warns about only 5 of the 16 late runs.

## What you will learn

- How to count a yes/no model's four outcomes (caught, missed, false alarm, quiet) and turn them into precision,
  recall and accuracy.
- How to hold back the latest nights by date, and why a random split is not enough when you predict the future.
- How to write a baseline in plain SQL and read a model's MAE against it.
- Why accuracy misleads when the event you care about is rare.
- How to choose a yes/no threshold from what a miss and a false alarm cost.

## Before you start

You need `my_dataset.pipeline_runs` from [Lab 00](../00_Set_Up_BigQuery/README.md). Nothing from Lab 01 is needed:
this lab trains its own models. Everything runs in a sandbox. The SQL is also in [`02_lab.sql`](02_lab.sql).

---

## Part A: Learn the Yes/No Metrics on a Small Example

**Why this part comes first.** Parts B and C judge a model that predicts a number (minutes), with one score: MAE.
Parts D and E judge a model that answers yes or no (will this run miss the deadline?), and that needs different
scores: precision, recall and accuracy. On 288 pipeline runs these numbers are hard to check by eye. So we learn them
here on ten days of weather, where you can count every answer on your fingers, and then reuse the same words and the
same SQL on the pipeline runs.

**Where you will use this:** Part D (scoring the yes/no model) and Part E (choosing when it should warn).

### Step 1: Count the four outcomes

A yes/no forecast can be right in two ways and wrong in two ways. Over ten days, it rained on days 2, 5 and 9, and
the forecast said rain on days 2, 5 and 7.

```sql
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, TRUE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, TRUE),
    (6, FALSE, FALSE), (7, FALSE, TRUE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) AS caught,
  COUNTIF(rained AND NOT forecast_rain) AS missed,
  COUNTIF(NOT rained AND forecast_rain) AS false_alarm,
  COUNTIF(NOT rained AND NOT forecast_rain) AS quiet
FROM forecasts;
```

`UNNEST([STRUCT(...), ...])` turns a list written in the query into a table of ten rows, so we need no upload.

**What you should see:** `caught` 2 (days 2 and 5), `missed` 1 (day 9), `false_alarm` 1 (day 7), `quiet` 6.

| Outcome | It rained? | Forecast said rain? | Days |
|---|---|---|---|
| **caught** | yes | yes | 2, 5 |
| **missed** | yes | no | 9 |
| **false alarm** | no | yes | 7 |
| **quiet** | no | no | 1, 3, 4, 6, 8, 10 |

### Step 2: Turn the counts into precision, recall and accuracy

```sql
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, TRUE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, TRUE),
    (6, FALSE, FALSE), (7, FALSE, TRUE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) / COUNTIF(forecast_rain) AS precision,
  COUNTIF(rained AND forecast_rain) / COUNTIF(rained) AS recall,
  COUNTIF(rained = forecast_rain) / COUNT(*) AS accuracy
FROM forecasts;
```

**What you should see:** `precision` and `recall` both 0.666... (two thirds; BigQuery prints more digits), `accuracy` 0.8.

Each metric answers a different question:

| Metric | The question it answers | Formula | Here |
|---|---|---|---|
| **Precision** | When the forecast says rain, how often does it rain? | caught ÷ (caught + false alarms) | 2 ÷ 3 = 0.67 |
| **Recall** | Of the days it rained, how many did the forecast warn about? | caught ÷ (caught + missed) | 2 ÷ 3 = 0.67 |
| **Accuracy** | How many days did the forecast get right, rain or not? | (caught + quiet) ÷ all days | 8 ÷ 10 = 0.8 |

### Step 3: Score a forecaster who never says rain

**Predict first:** a lazy forecaster says "no rain" every day. What is their accuracy? Their recall?

```sql
WITH forecasts AS (
  SELECT * FROM UNNEST([
    STRUCT(1 AS day, FALSE AS rained, FALSE AS forecast_rain),
    (2, TRUE, FALSE), (3, FALSE, FALSE), (4, FALSE, FALSE), (5, TRUE, FALSE),
    (6, FALSE, FALSE), (7, FALSE, FALSE), (8, FALSE, FALSE), (9, TRUE, FALSE), (10, FALSE, FALSE)
  ])
)
SELECT
  COUNTIF(rained AND forecast_rain) / COUNTIF(rained) AS recall,
  COUNTIF(rained = forecast_rain) / COUNT(*) AS accuracy
FROM forecasts;
```

The same ten days, with `forecast_rain` FALSE on every day. We leave precision out: the lazy forecaster never says
rain, so precision would divide by zero.

**What you should see:** `recall` 0, `accuracy` 0.7.

**Key lesson:** the lazy forecaster is right on the 7 dry days, so its accuracy (0.7) is close to the real
forecast's (0.8), yet it never warned about a single rainy day. When the event you care about is rare, accuracy
looks good for doing nothing. Recall shows the problem at once. Part D finds the same thing in the run log.

**Checkpoint A.** You can name the four outcomes, compute precision, recall and accuracy from them, and say why the
lazy forecaster's accuracy is misleading.

---

## Part B: Test on Nights the Model Never Saw

In Lab 01, BigQuery scored `duration_v0` on a random 20% of the runs. Those runs came from the same nights as the
training runs: a Tuesday's web_events run could be in the test rows while the same Tuesday's other seven runs were in
training. Runs on the same night share that night's conditions (the backup, the day's volumes), so the model had
already seen part of each test night. Tonight's runs are different: they happen after every night the model learned
from. An honest test
copies that: train on the earlier nights, test on the latest ones.

### Step 1: Split the nights by date

```sql
SELECT
  run_date >= '2026-10-19' AS held_back,
  COUNT(DISTINCT run_date) AS nights,
  COUNTIF(status = 'success') AS successful_runs
FROM my_dataset.pipeline_runs
GROUP BY held_back;
```

![image-20261128131759153](images/image-20261128131759153.png)

**What you should see:** two rows. `false`: 144 nights and 1,125 successful runs, for training. `true`: the last 36
nights (19 October to 23 November) and 285 successful runs, held back for the test. The cut leaves about a fifth of
the nights for testing, close to `AUTO_SPLIT`'s 20%, but chosen by date.

### Step 2: Train on the earlier nights

```sql
CREATE OR REPLACE MODEL my_dataset.duration_v1
OPTIONS (
  model_type = 'LINEAR_REG',
  input_label_cols = ['duration_min'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, duration_min
FROM my_dataset.pipeline_runs
WHERE status = 'success' AND run_date < '2026-10-19';
```

Two changes from `duration_v0`:

- `WHERE ... run_date < '2026-10-19'` keeps the last 36 nights out of training.
- `data_split_method = 'NO_SPLIT'` tells BigQuery not to set aside its own random 20%: we already set our test rows
  aside ourselves, and we want every earlier night in training.

BigQuery has a `SEQ` split method that holds back the latest rows for you, but it needs a TIMESTAMP or number
column, not a DATE; a `WHERE` on the date does the same job and is SQL you already read.

**What you should see:** `duration_v1` under `my_dataset`.

### Step 3: Score on the held-back nights

```sql
SELECT ROUND(mean_absolute_error,2) as MAE, ROUND(r2_score, 2) as R2
FROM ML.EVALUATE(MODEL my_dataset.duration_v1, (
  SELECT pipeline, input_gb, start_hour, duration_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date >= '2026-10-19'
));
```

![image-20261128131926923](images/image-20261128131926923.png)

The second argument of `ML.EVALUATE` is the test rows. Given rows, `ML.EVALUATE` predicts each one and compares the
prediction with its `duration_min`.

**What you should see:** `MAE` 4.22 and `R2` 0.98, from the 285 runs. The model never saw any of them.
`duration_v1` trains with `NO_SPLIT` on fixed rows, so your values should match ours.

**What this does not prove:** that the model will stay this good. It is good on the five weeks after its training
data. Data changes (Lab 04 finds one pipeline whose input doubled), so the test is repeated as new nights arrive.

**Checkpoint B.** `duration_v1` exists, trained on the 1,125 runs before 19 October, with a held-back MAE of 4.22
minutes on 285 runs it never saw.

---

## Part C: Compare With a Simple Baseline

"Off by 4.22 minutes" sounds good, but good compared with what? A **baseline** is the simplest prediction you could
make without a model. If the model cannot beat it, the model is not worth running. The averages come from the
training nights only: if they included the held-back nights, the baseline would already have seen the answers it is
scored on. Here, the obvious baseline: guess
each pipeline's average duration from the training nights.

```sql
SELECT ROUND(AVG(ABS(r.duration_min - h.avg_min)),2) AS baseline_mae
FROM my_dataset.pipeline_runs AS r
JOIN (
  SELECT pipeline, AVG(duration_min) AS avg_min
  FROM my_dataset.pipeline_runs
  WHERE status = 'success' AND run_date < '2026-10-19'
  GROUP BY pipeline
) AS h USING (pipeline)
WHERE r.status = 'success' AND r.run_date >= '2026-10-19';
```

![image-20261128132104607](images/image-20261128132104607.png)

The subquery `h` holds one average per pipeline, from the training nights only. The outer query compares each
held-back run with its pipeline's average and averages the absolute differences: the same mean absolute error that
`ML.EVALUATE` reports, computed by hand.

**What you should see:** 8.93 minutes (8.926 before rounding). This query has no model in it, so the value is the
same for everyone.

**Lesson to Remember**

| Prediction on the 285 held-back runs | MAE (minutes) |
|---|---:|
| Each pipeline's average duration (plain SQL) | 8.93 |
| `duration_v1` (pipeline, input size, start hour) | 4.22 |

Notice that the model halves the baseline's error. That is the evidence the model is worth keeping: its MAE beside
the plain-SQL answer, on runs neither of them saw.

**Checkpoint C.** You have `duration_v1`'s held-back MAE (4.22) and the baseline's (8.93), and can say why the
baseline averages only the training nights.

---

## Part D: Train a Yes/No Model

The duration model predicts a number. The team's real question is often a yes/no one: will this run miss the 06:00
deadline? For a yes/no label, BigQuery ML trains a **logistic regression**: instead of a number of minutes, it
returns the probability that the answer is yes, between 0 and 1. We score it with the metrics from Part A.

### Step 1: Count how often a run is late

```sql
SELECT
  run_date >= '2026-10-19' AS held_back,
  COUNT(*) AS runs,
  COUNTIF(missed_sla) AS missed_sla,
  ROUND(COUNTIF(missed_sla) / COUNT(*), 3) AS share_missed
FROM my_dataset.pipeline_runs
GROUP BY held_back;
```

![image-20261128132123885](images/image-20261128132123885.png)

**What you should see:** training nights 1,152 runs with 74 missed (6.4%); held-back nights 288 runs with 16 missed
(5.6%). About 1 run in 16 misses the deadline. (This counts every run, failed ones included: a failed run misses
the deadline too.)

### Step 2: Score a rule that always says "on time"

This is the lazy forecaster from Part A Step 3, on pipeline runs.

```sql
SELECT ROUND(COUNTIF(NOT missed_sla) / COUNT(*), 3) AS accuracy_if_always_on_time
FROM my_dataset.pipeline_runs
WHERE run_date >= '2026-10-19';
```

![image-20261128132144423](images/image-20261128132144423.png)

**What you should see:** 0.944. A rule that answers "on time" for every run is right 94.4% of the time and catches
none of the 16 late runs. Any model we train has to beat this on recall, not only on accuracy.

### Step 3: Train the SLA model

```sql
CREATE OR REPLACE MODEL my_dataset.sla_v1
OPTIONS (
  model_type = 'LOGISTIC_REG',
  input_label_cols = ['missed_sla'],
  data_split_method = 'NO_SPLIT'
) AS
SELECT pipeline, input_gb, start_hour, missed_sla
FROM my_dataset.pipeline_runs
WHERE run_date < '2026-10-19';
```

The same three features and the same cut date as `duration_v1`; the label is now the BOOLEAN `missed_sla`, so
BigQuery treats it as a yes/no question.

### Step 4: Look at the model's Evaluation tab

Open `sla_v1` in the Explorer and select the **Evaluation** tab. For a yes/no model, BigQuery shows the Part A
metrics and three charts:

![image-20261128132358436](images/image-20261128132358436.png)

- **Aggregate metrics** at the default threshold of 0.5: precision, recall, accuracy, and two we have not met yet,
  F1 score (one number that balances precision and recall) and ROC AUC.
- **Score threshold:** a slider. Move it and the precision, recall and accuracy below it change. Part E does the
  same in SQL.
- **Precision-recall by threshold:** as the threshold rises, precision rises and recall falls. Every threshold is a
  trade between the two.

**Important:** with `NO_SPLIT`, this tab scores the **training** rows, the 1,152 runs the model learned from. That
is why its numbers (recall 0.36, ROC AUC 0.84) are not the ones we report. Step 5 scores the held-back nights.

### Step 5: Score it on the held-back nights

```sql
SELECT precision, recall, accuracy, roc_auc
FROM ML.EVALUATE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
));
```

![image-20261128132436585](images/image-20261128132436585.png)

**What you should see:** `precision` 1.0, `recall` 0.3125, `accuracy` about 0.962, `roc_auc` about 0.967.

Read them against Step 2:

- **Accuracy** rose from 0.944 to 0.962, which sounds like progress.
- **Recall** 0.3125 is 5 of the 16 late runs. The model warns about 5; the other 11 come with no warning.
- **Precision** 1.0: every warning it gave was a real late run.
- **ROC AUC** 0.967 (0.5 is guessing, 1 is perfect) scores the probabilities at every threshold at once. It says
  the model ranks late runs above on-time runs well; the 0.5 threshold is what keeps most of them from becoming
  warnings.

**Key lesson:** when the event is rare, accuracy is mostly a measure of how rare it is. Read precision and recall,
which count only the event you care about.

**Checkpoint D.** The "always on time" accuracy (0.944), and `sla_v1`'s precision (1.0) and recall (0.31) at 0.5,
with one sentence on why the higher accuracy alone says little.

---

## Part E: Choose a Threshold

The model returns a probability. To turn it into "warn" or "do not warn", BigQuery compares it with a **threshold**:
0.5 unless you say otherwise. A lower threshold warns about more runs: it catches more late runs and raises more false
alarms. Which threshold is right depends on what each mistake costs, not on the model.

### Step 1: Score the same model at 0.3

```sql
SELECT precision, recall, accuracy
FROM ML.EVALUATE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
), STRUCT(0.3 AS threshold));
```

![image-20261128132516582](images/image-20261128132516582.png)

`STRUCT(0.3 AS threshold)` is the option `ML.EVALUATE`, `ML.PREDICT` and `ML.CONFUSION_MATRIX` all accept for a
yes/no model.

**What you should see:** `precision` 0.875, `recall` 0.4375, `accuracy` about 0.965. Accuracy barely moved. Recall
went up and precision went down.

### Step 2: Count the four outcomes at both thresholds

```sql
SELECT t AS threshold,
       COUNTIF(missed_sla AND predicted_missed_sla) AS caught,
       COUNTIF(missed_sla AND NOT predicted_missed_sla) AS missed,
       COUNTIF(NOT missed_sla AND predicted_missed_sla) AS false_alarm,
       COUNTIF(NOT missed_sla AND NOT predicted_missed_sla) AS quiet
FROM (
  SELECT 0.5 AS t, missed_sla, predicted_missed_sla
  FROM ML.PREDICT(MODEL my_dataset.sla_v1,
    (SELECT pipeline, input_gb, start_hour, missed_sla
     FROM my_dataset.pipeline_runs WHERE run_date >= '2026-10-19'),
    STRUCT(0.5 AS threshold))
  UNION ALL
  SELECT 0.3, missed_sla, predicted_missed_sla
  FROM ML.PREDICT(MODEL my_dataset.sla_v1,
    (SELECT pipeline, input_gb, start_hour, missed_sla
     FROM my_dataset.pipeline_runs WHERE run_date >= '2026-10-19'),
    STRUCT(0.3 AS threshold))
)
GROUP BY t
ORDER BY t DESC;
```

`ML.PREDICT` passes `missed_sla` through from the input and adds `predicted_missed_sla`, a BOOLEAN: the warning at
that threshold. The outer query counts the four outcomes exactly as Part A Step 1 did for rain.

**What you should see:**

![image-20261128132537380](images/image-20261128132537380.png)

At 0.5: 5 caught, 11 missed, 0 false alarms, 272 quiet. At 0.3: 7 caught, 9 missed, 1 false alarm, 271 quiet. Both
rows add up to the same 16 late runs and 288 runs. Check Step 1 against them: precision 7 ÷ (7 + 1) = 0.875, recall
7 ÷ 16 = 0.4375.

### Step 3: Decide

Moving from 0.5 to 0.3 catches **2 more late runs for 1 false alarm**. Put a cost on each:

- A **missed** late run: the 06:00 dashboard shows yesterday's numbers to the people who read it first, and nobody
  was warned.
- A **false alarm**: an engineer looks at a run at 02:00 that turns out to be fine.

Here 0.3 is the easy choice: two warnings that matter for one check that turns out fine. But 0.3 still misses 9 of
the 16 late runs. Lowering the threshold further catches more and costs more false alarms; the challenge finds the
threshold that catches all 16 and counts the price. Where to stop is a business decision: how many checks the team
will do to avoid one missed deadline. The model is the same at every threshold; the threshold is a number you write
into the query.

**Checkpoint E.** The four counts at 0.5 and 0.3, and one sentence that says which threshold you would choose for
this team and why.

---

## What you can do now

- Count a yes/no model's four outcomes and compute precision, recall and accuracy from them.
- Hold back the latest nights with a `WHERE` on the date and `NO_SPLIT`, and score a model on them with
  `ML.EVALUATE`.
- Write a plain-SQL baseline and show a model's MAE beside it.
- Spot an accuracy that only reflects how rare the event is.
- Score and predict at a threshold you choose with `STRUCT(... AS threshold)`, and defend the choice by cost.

## Challenge

`ML.CONFUSION_MATRIX` counts the four outcomes for you. Run it on the held-back nights at 0.3 and check that its
numbers match your Part E table (7, 9, 1, 271). Then find the threshold where the model catches all 16 late runs, and count the false
alarms it costs.

<details>
<summary><b>One way to do it</b> (open after you have tried)</summary>

```sql
SELECT *
FROM ML.CONFUSION_MATRIX(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
), STRUCT(0.3 AS threshold));
```

The first column, `expected_label`, is the true answer; the next two columns are the predicted answers, one per
label. In the `true` row, the `true` column is caught and the `false` column missed; in the `false` row, the `true`
column is false alarms and the `false` column quiet runs.

For the second question, `ML.ROC_CURVE` lists many thresholds at once, with the counts at each:

```sql
SELECT threshold, true_positives, false_negatives, false_positives
FROM ML.ROC_CURVE(MODEL my_dataset.sla_v1, (
  SELECT pipeline, input_gb, start_hour, missed_sla
  FROM my_dataset.pipeline_runs
  WHERE run_date >= '2026-10-19'
))
WHERE false_negatives = 0
ORDER BY threshold DESC
LIMIT 1;
```

In the four-outcome words, `true_positives` is caught, `false_negatives` missed and `false_positives` false alarms.
The row is the highest threshold with no missed run (`false_negatives` 0); `false_positives` is the price in false
alarms. The value depends on BigQuery's fit, so we do not give it here: compare it with the 1 false alarm at 0.3.

</details>

## Clean up

Keep `duration_v1` and `sla_v1`: Labs 03 and 04 use `duration_v1`.

## Resources

- [`ML.EVALUATE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-evaluate):
  the metrics for each model type, and the `threshold` option.
- [`ML.CONFUSION_MATRIX`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-confusion)
  and [`ML.ROC_CURVE`](https://docs.cloud.google.com/bigquery/docs/reference/standard-sql/bigqueryml-syntax-roc).
- [Create a logistic regression model](https://docs.cloud.google.com/bigquery/docs/logistic-regression-prediction):
  Google's tutorial on census data, predicting income brackets.
- [Classification: accuracy, precision and recall](https://developers.google.com/machine-learning/crash-course/classification/accuracy-precision-recall):
  the same ideas, with more examples.
