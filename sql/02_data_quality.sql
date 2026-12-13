-- =====================================================================================
-- 02_data_quality.sql  -  Is the data trustworthy enough to analyse?
-- =====================================================================================

-- A view is just a saved query. Every later step reads from `events` instead of repeating the path.
CREATE OR REPLACE VIEW events AS
SELECT * FROM read_parquet('data/events.parquet');

-- WHAT: headline size of the data - events, users, sessions, date range.
-- WHY : first sanity check. Sessions exclude the few rows where user_session is NULL.
-- @export: 01_dq_overview
SELECT
    count(*)                       AS total_events,
    count(DISTINCT user_id)        AS total_users,
    count(DISTINCT user_session)   AS total_sessions,
    min(event_time)                AS first_event,
    max(event_time)                AS last_event,
    count(DISTINCT product_id)     AS total_products
FROM events;

-- WHAT: % of missing values per column.
-- WHY : tells us which columns we can trust for segmentation. category_code and brand were
--       turned into 'unknown' in step 1, so 'unknown' is how a missing value shows up here.
-- @export: 02_dq_null_pct
WITH one_row AS (
    SELECT
        count(*)                                              AS n,
        sum((event_time    IS NULL)::INT)                     AS event_time,
        sum((event_type    IS NULL)::INT)                     AS event_type,
        sum((product_id    IS NULL)::INT)                     AS product_id,
        sum((category_id   IS NULL)::INT)                     AS category_id,
        sum((category_code = 'unknown')::INT)                 AS category_code,
        sum((brand         = 'unknown')::INT)                 AS brand,
        sum((price         IS NULL)::INT)                     AS price,
        sum((user_id       IS NULL)::INT)                     AS user_id,
        sum((user_session  IS NULL)::INT)                     AS user_session
    FROM events
)
SELECT 'event_time'    AS column_name, event_time    AS missing_rows, round(100.0 * event_time    / n, 3) AS pct_missing FROM one_row UNION ALL
SELECT 'event_type',    event_type,    round(100.0 * event_type    / n, 3) FROM one_row UNION ALL
SELECT 'product_id',    product_id,    round(100.0 * product_id    / n, 3) FROM one_row UNION ALL
SELECT 'category_id',   category_id,   round(100.0 * category_id   / n, 3) FROM one_row UNION ALL
SELECT 'category_code', category_code, round(100.0 * category_code / n, 3) FROM one_row UNION ALL
SELECT 'brand',         brand,         round(100.0 * brand         / n, 3) FROM one_row UNION ALL
SELECT 'price',         price,         round(100.0 * price         / n, 3) FROM one_row UNION ALL
SELECT 'user_id',       user_id,       round(100.0 * user_id       / n, 3) FROM one_row UNION ALL
SELECT 'user_session',  user_session,  round(100.0 * user_session  / n, 3) FROM one_row;

-- WHAT: other oddities worth knowing about (zero/negative prices, NULL sessions).
-- WHY : zero or negative prices would distort price-band analysis, so we measure how many there are.
-- @export: 03_dq_other_checks
SELECT
    sum((price <= 0)::INT)                            AS rows_price_zero_or_negative,
    round(100.0 * sum((price <= 0)::INT) / count(*), 3) AS pct_price_zero_or_negative,
    sum((user_session IS NULL)::INT)                  AS rows_null_session,
    sum((event_type NOT IN ('view','cart','purchase'))::INT) AS rows_unexpected_event_type
FROM events;

-- WHAT: events, users and sessions by event type.
-- WHY : shows the shape of the funnel before we define it properly. Views should dominate.
-- @export: 04_dq_events_by_type
SELECT
    event_type,
    count(*)                                              AS events,
    round(100.0 * count(*) / sum(count(*)) OVER (), 2)    AS pct_of_events,
    count(DISTINCT user_id)                               AS users,
    count(DISTINCT user_session)                          AS sessions
FROM events
GROUP BY event_type
ORDER BY events DESC;

-- WHAT: events per day split by event type, plus a spike flag.
-- WHY : daily volume exposes outages (very low days) and bursts (bots, sales). A day is a
--       spike if total events > 2 x the median daily total.
--       Saved as a table because the chart and the spike list both use it.
CREATE OR REPLACE TABLE daily_events AS
SELECT
    CAST(event_time AS DATE)                              AS event_date,
    sum((event_type = 'view')::INT)                       AS views,
    sum((event_type = 'cart')::INT)                       AS carts,
    sum((event_type = 'purchase')::INT)                   AS purchases,
    count(*)                                              AS total_events
FROM events
GROUP BY 1;

-- @export: 05_dq_daily_events
SELECT
    d.*,
    m.median_daily_events,
    round(d.total_events / m.median_daily_events, 2)      AS ratio_to_median,
    d.total_events > 2 * m.median_daily_events            AS is_spike
FROM daily_events d
CROSS JOIN (SELECT median(total_events) AS median_daily_events FROM daily_events) m
ORDER BY d.event_date;

-- WHAT: the spike days only (total events > 2 x median).   WHY: required list; empty = no spikes.
-- @export: 06_dq_spike_days
SELECT
    d.event_date,
    d.total_events,
    m.median_daily_events,
    round(d.total_events / m.median_daily_events, 2)      AS ratio_to_median
FROM daily_events d
CROSS JOIN (SELECT median(total_events) AS median_daily_events FROM daily_events) m
WHERE d.total_events > 2 * m.median_daily_events
ORDER BY d.event_date;

-- WHAT: unusually LOW days (< 0.5 x median) - the mirror image of a spike.
-- WHY : a tracking outage looks like a dip, and a dip would wrongly look like a retention drop later.
-- @export: 07_dq_low_days
SELECT
    d.event_date,
    d.total_events,
    round(d.total_events / m.median_daily_events, 2)      AS ratio_to_median
FROM daily_events d
CROSS JOIN (SELECT median(total_events) AS median_daily_events FROM daily_events) m
WHERE d.total_events < 0.5 * m.median_daily_events
ORDER BY d.event_date;

-- WHAT: days where PURCHASE events are far below normal (< 0.5 x the median daily purchases).
-- WHY : total events can look normal while one event type is missing (a purchase-tracking gap).
--       Such a gap would make users look like they never bought, which biases activation/retention.
-- @export: 08_dq_low_purchase_days
SELECT
    d.event_date,
    d.purchases,
    m.median_daily_purchases,
    round(d.purchases / m.median_daily_purchases, 2)      AS ratio_to_median
FROM daily_events d
CROSS JOIN (SELECT median(purchases) AS median_daily_purchases FROM daily_events) m
WHERE d.purchases < 0.5 * m.median_daily_purchases
ORDER BY d.event_date;
