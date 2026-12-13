-- =====================================================================================
-- 05_engagement.sql  -  How often do people come back and how much do they do?
-- =====================================================================================
-- DEFINITIONS
--   active user  = any event (view, cart or purchase) in the period.
--   DAU / WAU / MAU = distinct active users per day / Monday-start week / calendar month.
--   stickiness   = average DAU in a month / MAU of that month (how many monthly users show up on a typical day).
--   All times UTC.

-- WHAT: distinct users per day.   WHY: DAU is the base for stickiness and the daily trend chart.
CREATE OR REPLACE TABLE dau AS
SELECT
    CAST(event_time AS DATE)       AS event_date,
    count(DISTINCT user_id)        AS dau,
    count(DISTINCT user_session)   AS sessions,
    count(*)                       AS events
FROM events
GROUP BY 1;

-- @export: 30_dau
SELECT * FROM dau ORDER BY event_date;

-- WHAT: distinct users per Monday-start week.
-- WHY : WAU smooths out weekday/weekend swings. The first week (Sep 30 - Oct 6) is missing Sep 30 and
--       the last week (Nov 25 - Dec 1) is missing Dec 1, so those two WAUs are marked partial.
-- @export: 31_wau
SELECT
    CAST(date_trunc('week', event_time) AS DATE)   AS week_start,
    count(DISTINCT CAST(event_time AS DATE))       AS days_in_data,
    count(DISTINCT user_id)                        AS wau,
    count(DISTINCT user_session)                   AS sessions,
    count(*)                                       AS events,
    round(1.0 * count(DISTINCT user_session) / count(DISTINCT user_id), 3) AS sessions_per_active_user,
    round(1.0 * count(*) / count(DISTINCT user_session), 2)                AS events_per_session
FROM events
GROUP BY 1
ORDER BY 1;

-- WHAT: MAU per month, average DAU in that month and stickiness = avg DAU / MAU.
-- WHY : stickiness near 100% means the same people come every day, near 0% means a one-off visit.
--       Typical e-commerce is low (people shop occasionally), so read it against the trend, not a benchmark.
-- @export: 32_mau_stickiness
WITH m AS (
    SELECT date_trunc('month', event_time) AS month_start, count(DISTINCT user_id) AS mau
    FROM events GROUP BY 1
),
d AS (
    SELECT date_trunc('month', event_date) AS month_start, avg(dau) AS avg_dau, count(*) AS days
    FROM dau GROUP BY 1
)
SELECT
    CAST(m.month_start AS DATE)               AS month_start,
    d.days,
    m.mau,
    round(d.avg_dau, 0)                       AS avg_dau,
    round(100.0 * d.avg_dau / m.mau, 2)       AS stickiness_pct
FROM m JOIN d USING (month_start)
ORDER BY 1;

-- WHAT: events per session, overall and by event mix (sessions with/without cart or purchase).
-- WHY : depth of a visit. Sessions that reach the cart should be far deeper than browse-only ones.
-- @export: 33_events_per_session
WITH s AS (
    SELECT user_session,
           count(*)                             AS events,
           bool_or(event_type = 'cart')         AS has_cart,
           bool_or(event_type = 'purchase')     AS has_purchase
    FROM events
    WHERE user_session IS NOT NULL
    GROUP BY user_session
)
SELECT
    CASE WHEN has_purchase THEN 'purchase session'
         WHEN has_cart     THEN 'cart, no purchase'
         ELSE                   'browse only' END     AS session_type,
    count(*)                                          AS sessions,
    round(avg(events), 2)                             AS avg_events_per_session,
    median(events)                                    AS median_events_per_session
FROM s
GROUP BY 1
UNION ALL
SELECT 'ALL sessions', count(*), round(avg(events), 2), median(events) FROM s
ORDER BY 1;

-- WHAT: one-row summary of the whole period (users, avg sessions per user).
-- WHY : sessions per user over two months shows how many return visits there are.
-- @export: 34_engagement_summary
SELECT
    count(DISTINCT user_id)                                              AS users,
    count(DISTINCT user_session)                                         AS sessions,
    round(1.0 * count(DISTINCT user_session) / count(DISTINCT user_id), 2) AS sessions_per_user_2months
FROM events;

-- WHAT: how many users came on 1 day only vs several days (days active over the two months).
-- WHY : a simple distribution of loyalty. A big "1 day only" share means most users never return.
-- @export: 35_days_active_distribution
WITH u AS (
    SELECT user_id, count(DISTINCT CAST(event_time AS DATE)) AS days_active
    FROM events GROUP BY user_id
)
SELECT
    CASE WHEN days_active = 1 THEN '1 day'
         WHEN days_active = 2 THEN '2 days'
         WHEN days_active BETWEEN 3 AND 5 THEN '3-5 days'
         WHEN days_active BETWEEN 6 AND 10 THEN '6-10 days'
         ELSE '11+ days' END                          AS days_active_bucket,
    min(days_active)                                  AS sort_key,
    count(*)                                          AS users,
    round(100.0 * count(*) / sum(count(*)) OVER (), 2) AS pct_of_users
FROM u
GROUP BY 1
ORDER BY sort_key;
