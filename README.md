# E-commerce product analytics: funnel, activation, engagement and retention

A product-analytics case study on two months of real shopping-site events, built entirely in **SQL (DuckDB)** with Python used only to run the SQL, export CSVs and draw charts.

## Problem

An online store wants more purchases. Where do users drop off, do new users become buyers, and do they come back? The project answers with product metrics (conversion, activation, engagement, retention), ends with three recommendations and one A/B test with a sample-size calculation.

## Data

REES46 "eCommerce behavior data from multi category store", Oct and Nov 2019: **109,950,743 rows** (109,820,004 after removing exact duplicates), **5,316,649 users**, 23,016,650 sessions. Columns: `event_time` (UTC), `event_type` (view / cart / purchase), `product_id`, `category_id`, `category_code`, `brand`, `price`, `user_id`, `user_session`. The raw CSVs (14.7 GB) are not in the repo.

## Method

| Step | File | What it does |
|---|---|---|
| 1 | `sql/01_load.sql` | CSV → one Parquet file, dedup, clean types, label missing categories, derive `top_category` |
| 2 | `sql/02_data_quality.sql` | Row/user/session counts, null %, daily events, spike days, purchase-tracking gaps |
| 3 | `sql/03_funnel.sql` | Session- and user-level view→cart→purchase funnel; cuts by category, price band, weekday, hour; worst segments |
| 4 | `sql/04_activation.sql` | 7-day activation of new users (Oct 1–7 burn-in, last 7 days excluded), by week and first category |
| 5 | `sql/05_engagement.sql` | DAU / WAU / MAU, stickiness, sessions per user, events per session |
| 6 | `sql/06_cohort_retention.sql` | Weekly cohorts, retention weeks 0–7, repeat-purchase retention, sanity checks |
| 7 | `sql/07_ab_test_design.sql` | Sample size and duration for the proposed A/B test |
| 8 | `build_dashboard.py` | Power BI-ready CSVs and a single-file HTML dashboard |

Every query has a comment saying **what** it computes and **why**. Exact definitions are in [METRICS.md](METRICS.md); the data checks are in [outputs/01_data_quality.md](outputs/01_data_quality.md).

## Key findings (full write-up: [findings.md](findings.md))

1. **The product page is the biggest leak.** Only 9.23% of viewing sessions add to cart; 54.36% of cart sessions never buy; 4.21% of viewing sessions purchase. Apparel (2.84%), furniture (2.90%) and accessories (2.95%) convert far below electronics (11.83%).
2. **New users decide in the first visit.** 7.83% activate within 7 days, with a median of 11.5 minutes to the first purchase. Users who add to cart on day one activate at 49.62% vs 4.12%.
3. **Few come back.** 22.92% of new users return the following week, 50.80% of users are active on a single day, stickiness is 6.91% (Oct) and 7.78% (Nov).

**Proposed A/B test:** a first-session "add to cart" prompt for new users; primary metric 7-day activation; 75,597 users per arm for a 5% relative lift at alpha 0.05 and power 0.80.

**Data issues found and handled:** Nov 15 has zero purchase events (tracking gap) and Nov 14–17 is a ~4× promo burst; both are documented and tested in sensitivity checks.

## How to run

```bash
python3.12 -m venv .venv && .venv/bin/pip install duckdb pandas matplotlib plotly scipy
# put 2019-Oct.csv and 2019-Nov.csv in a folder, then:
RAW_DIR=/path/to/csv/folder .venv/bin/python run.py     # all steps (about 15 minutes on an 8 GB MacBook)
.venv/bin/python run.py 3 4                             # only some steps (step 1 must have run once)
.venv/bin/python check_findings.py                      # re-checks every number in findings.md against outputs/tables
```

`run.py` sets DuckDB to 5 GB of memory and spills to disk (`data/.duckdb_tmp`), tuned for an 8 GB machine; override with `DUCK_MEM` and `DUCK_THREADS`. Outputs: `outputs/tables/*.csv`, `outputs/charts/*.png`, `dashboard/` (Power BI CSVs and `dashboard.html`, which opens offline in any browser).

```
ecom-product-analytics/
  sql/01_load.sql … 07_ab_test_design.sql     one file per step
  run.py  charts.py  build_dashboard.py  check_findings.py
  outputs/tables  outputs/charts  outputs/01_data_quality.md
  dashboard/   findings.md  METRICS.md  README.md
  data/        (parquet only, git-ignored)
```

## How this maps to an AI product

The funnel is the same shape as a typical AI-product growth funnel:

| This project | AI product |
|---|---|
| view product | land on the app / sign up |
| add to cart | **first credit used** (first real prompt, first generation) |
| purchase | **paid conversion** |
| 7-day activation | "used the product meaningfully in the first week" |
| weekly cohort retention | weekly active users coming back to prompt again |
| first-session add-to-cart prompt (A/B test) | first-session guided prompt or template that gets a new user to their first successful output |

The same questions apply: where is the biggest drop-off, how fast do users reach their first value moment (11.5 minutes here), and does an early value moment predict conversion and retention?
