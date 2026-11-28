# The data

Two CSV files, made up for these labs by a script with a fixed seed, so every value in the guides is the same for
everyone. Free to use and change.

## `pipeline_runs.csv`: the run log

A data team runs eight pipelines every night into its warehouse. Each run writes one row to this log.

- **One row** is one run of one pipeline on one night.
- **1,440 rows:** 8 pipelines × 180 nights, from 2026-05-28 to 2026-11-23.
- Loaded in Lab 00 as `my_dataset.pipeline_runs`.

| Column | Type | What it holds | Known before the run starts? |
|---|---|---|---|
| `run_date` | DATE | The night the run belongs to | Yes |
| `pipeline` | STRING | One of eight: `orders_to_lake`, `customers_cdc`, `payments_api`, `web_events`, `inventory_erp`, `ads_spend`, `returns_sftp`, `store_scans` | Yes |
| `source_type` | STRING | `database`, `api` or `files` | Yes |
| `started_at` | TIMESTAMP | When the run started (UTC) | Yes, at the start |
| `start_hour` | FLOAT | The same time as hours after midnight: 1.5 is 01:30 | Yes, at the start |
| `rows_loaded` | INTEGER | Rows the run wrote | No, written by the run |
| `input_gb` | FLOAT | Size of the input, reported by the transfer tool; empty on 30 runs | Yes, when it is reported |
| `retries` | INTEGER | How many times the run was retried | No, written by the run |
| `duration_min` | FLOAT | How long the run took, in minutes | No, written by the run |
| `finished_at` | TIMESTAMP | When the run finished | No, written by the run |
| `missed_sla` | BOOLEAN | TRUE when the run finished after 06:00 or failed | No, written by the run |
| `status` | STRING | `success` or `failed` (30 runs failed) | No, written by the run |
| `error_message` | STRING | The error text of a failed run; empty otherwise | No, written by the run |

The last column of the table matters from Lab 01 on: a model that predicts a run before it starts can only use the
columns marked "Yes".

## `tonight_runs.csv`: the next night

The 8 runs of 2026-11-24, with only what is known before they start: `run_date`, `pipeline`, `source_type`,
`start_hour` and `input_gb`. Loaded as `my_dataset.tonight_runs`. The labs predict these runs.

## What was planted, so the labs can find it

- A run's duration grows with its input size, plus a fixed overhead per pipeline.
- The warehouse backup starts at 03:00 every night and shares the warehouse, so a run that starts after 03:00 takes
  longer for every hour it starts later.
- On 2026-11-15, `web_events` loaded about 30% of its usual rows and still reported `success`.
- From 2026-10-25, `ads_spend` loads about twice as many rows (a new ad account).
- 30 runs failed, with real-looking error messages; 30 runs have no `input_gb`.
