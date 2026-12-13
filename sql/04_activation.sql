-- =====================================================================================
-- 04_activation.sql  -  Do NEW users make a purchase within 7 days of arriving?
-- =====================================================================================
-- DEFINITIONS
--   first_seen        = time of a user's first event in the data.
--   BURN-IN           = Oct 1-7. We only see data from Oct 1, so anyone "first seen" in that week
--                       may really be an existing customer (left-censoring). They are NOT "new users".
--   new user          = first_seen on or after 2019-10-08.
--   activated         = at least one purchase within 7 days (168 hours) of first_seen.
--   eligible          = new user whose full 7-day window fits inside the data, i.e.
--                       first_seen before 2019-11-24 (users first seen Nov 24-30 are EXCLUDED from the
--                       denominator: they have not had 7 days to activate, so they would look falsely bad).

-- WHAT: one row per user with first_seen, first purchase time and the category of the first product viewed.
-- WHY : this helper table feeds activation (step 4) and cohort retention (step 6).
--       arg_min(x, time) returns the value of x at the earliest time. FILTER limits it to view events.
--       (event_time, top_category) as the sort key makes ties (two views in the same second) resolve the same way every run.
CREATE OR REPLACE TABLE user_first_seen AS
SELECT
    user_id,
    min(event_time)                                                         AS first_seen,
    CAST(min(event_time) AS DATE)                                           AS first_seen_date,
    CAST(date_trunc('week', min(event_time)) AS DATE)                       AS first_seen_week,   -- Monday start
    min(event_time) FILTER (WHERE event_type = 'purchase')                  AS first_purchase_time,
    arg_min(top_category, (event_time, top_category)) FILTER (WHERE event_type = 'view')    AS first_view_category
FROM events
GROUP BY user_id;

-- WHAT: flags + hours to first purchase, for every user.
-- WHY : keeps the rules (burn-in, eligibility, 7-day window) in ONE place so every query below agrees.
CREATE OR REPLACE TABLE user_activation AS
SELECT
    *,
    first_seen >= TIMESTAMP '2019-10-08 00:00:00'                           AS is_new_user,
    first_seen <  TIMESTAMP '2019-11-24 00:00:00'                           AS has_full_7d_window,
    first_purchase_time IS NOT NULL
      AND first_purchase_time <= first_seen + INTERVAL 7 DAY                AS activated_7d,
    CASE WHEN first_purchase_time IS NOT NULL
         THEN date_diff('second', first_seen, first_purchase_time) / 3600.0 END AS hours_to_first_purchase
FROM user_first_seen;

-- WHAT: how the user base splits into burn-in / new-eligible / new-too-late.
-- WHY : transparency - shows exactly who is in and out of the activation denominator, and sums to all users.
-- @export: 20_user_population
SELECT
    CASE WHEN NOT is_new_user        THEN '1 burn-in (first seen Oct 1-7): excluded'
         WHEN NOT has_full_7d_window THEN '3 first seen Nov 24-30 (no full 7 days): excluded'
         ELSE                             '2 eligible new users (Oct 8 - Nov 23)' END AS group_name,
    count(*)                                                                  AS users,
    round(100.0 * count(*) / sum(count(*)) OVER (), 2)                        AS pct_of_all_users
FROM user_activation
GROUP BY 1
ORDER BY 1;

-- WHAT: OVERALL activation rate of eligible new users and the median time to first purchase.
-- WHY : the headline activation metric. Median (not mean) hours, because a few slow buyers would skew a mean.
--       Hours are measured only among activated users (purchase inside the 7-day window).
-- @export: 21_activation_overall
SELECT
    count(*)                                                                  AS eligible_new_users,
    sum(activated_7d::INT)                                                    AS activated_users,
    round(100.0 * sum(activated_7d::INT) / count(*), 2)                       AS activation_rate_pct,
    round(median(hours_to_first_purchase) FILTER (WHERE activated_7d), 2)     AS median_hours_to_first_purchase,
    round(60 * median(hours_to_first_purchase) FILTER (WHERE activated_7d), 1) AS median_minutes_to_first_purchase,
    round(quantile_cont(hours_to_first_purchase, 0.25) FILTER (WHERE activated_7d), 2) AS p25_hours,
    round(quantile_cont(hours_to_first_purchase, 0.75) FILTER (WHERE activated_7d), 2) AS p75_hours
FROM user_activation
WHERE is_new_user AND has_full_7d_window;

-- WHAT: activation rate by first-seen week (Monday-start weeks).
-- WHY : shows whether newer cohorts activate better or worse. The first and last weeks are partial
--       (Oct 8-13 and Nov 18-23) because of the burn-in and the 7-day-window cut-offs - see days_included.
-- @export: 22_activation_by_week
SELECT
    first_seen_week                                                           AS week_start,
    count(DISTINCT first_seen_date)                                           AS days_included,
    count(*)                                                                  AS eligible_new_users,
    sum(activated_7d::INT)                                                    AS activated_users,
    round(100.0 * sum(activated_7d::INT) / count(*), 2)                       AS activation_rate_pct,
    round(median(hours_to_first_purchase) FILTER (WHERE activated_7d), 2)     AS median_hours_to_first_purchase
FROM user_activation
WHERE is_new_user AND has_full_7d_window
GROUP BY first_seen_week
ORDER BY first_seen_week;

-- WHAT: activation rate by the top_category of the FIRST product the user viewed (top 10 by number of new users).
-- WHY : tells us which entry points bring buyers and which bring browsers. Users with no view event are left out.
-- @export: 23_activation_by_first_category
WITH base AS (
    SELECT first_view_category, activated_7d
    FROM user_activation
    WHERE is_new_user AND has_full_7d_window AND first_view_category IS NOT NULL
),
top10 AS (
    SELECT first_view_category FROM base GROUP BY 1 ORDER BY count(*) DESC LIMIT 10
)
SELECT
    first_view_category,
    count(*)                                                                  AS eligible_new_users,
    sum(activated_7d::INT)                                                    AS activated_users,
    round(100.0 * sum(activated_7d::INT) / count(*), 2)                       AS activation_rate_pct
FROM base
WHERE first_view_category IN (SELECT first_view_category FROM top10)
GROUP BY first_view_category
ORDER BY eligible_new_users DESC;

-- WHAT: sensitivity check - activation rate if we drop users first seen Nov 14-17.
-- WHY : Nov 15 has no purchase events (tracking outage) and Nov 14-17 is a promo burst. If the rate barely
--       moves, the headline number is robust to that data problem.
-- @export: 24_activation_sensitivity
SELECT
    'all eligible new users'                                                  AS population,
    count(*)                                                                  AS users,
    round(100.0 * sum(activated_7d::INT) / count(*), 2)                       AS activation_rate_pct
FROM user_activation WHERE is_new_user AND has_full_7d_window
UNION ALL
SELECT
    'excluding first seen Nov 14-17',
    count(*),
    round(100.0 * sum(activated_7d::INT) / count(*), 2)
FROM user_activation
WHERE is_new_user AND has_full_7d_window
  AND first_seen_date NOT BETWEEN DATE '2019-11-14' AND DATE '2019-11-17'
UNION ALL
SELECT
    'only first seen Nov 14-17',
    count(*),
    round(100.0 * sum(activated_7d::INT) / count(*), 2)
FROM user_activation
WHERE is_new_user AND has_full_7d_window
  AND first_seen_date BETWEEN DATE '2019-11-14' AND DATE '2019-11-17';

-- WHAT: activation for users whose first session already contained a view AND a cart vs. a view only.
-- WHY : feeds the A/B-test idea: do users who get to the cart early activate far more? (Descriptive, not causal.)
-- @export: 25_activation_by_early_cart
WITH first_day AS (
    SELECT e.user_id,
           bool_or(e.event_type = 'cart') AS carted_on_first_day
    FROM events e
    JOIN user_activation u ON u.user_id = e.user_id
    WHERE u.is_new_user AND u.has_full_7d_window
      AND CAST(e.event_time AS DATE) = u.first_seen_date
    GROUP BY e.user_id
)
SELECT
    CASE WHEN f.carted_on_first_day THEN 'added to cart on first day' ELSE 'no cart on first day' END AS segment,
    count(*)                                                                  AS users,
    round(100.0 * sum(u.activated_7d::INT) / count(*), 2)                     AS activation_rate_pct
FROM first_day f
JOIN user_activation u USING (user_id)
GROUP BY 1
ORDER BY 1;
