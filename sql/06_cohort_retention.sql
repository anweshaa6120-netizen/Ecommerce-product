-- =====================================================================================
-- 06_cohort_retention.sql  -  Do new users come back, and do first-time buyers buy again?
-- =====================================================================================
-- DEFINITIONS
--   cohort            = new users (first_seen on/after Oct 8, same burn-in rule as step 4) grouped by the
--                       Monday-start week of their first_seen. The first cohort (Oct 8-13) and the last
--                       (Nov 25-30) are partial weeks.
--   retention week N  = % of the cohort with ANY event in week (cohort_week + N), N = 0..7.
--   week 0            = the cohort week itself, so it is 100% by construction (everyone's first event is there).
--   masked cell       = a week that starts after Nov 30 (no data yet). It is left EMPTY, not shown as 0.
--   partial cell      = the week of Nov 25 has only 6 days of data (Nov 25-30), so it is slightly understated.
--   Requires user_activation from step 4.

-- WHAT: the list of new users and their cohort week.
-- WHY : a small table that every query below joins to.
CREATE OR REPLACE TABLE new_users AS
SELECT user_id, first_seen_week AS cohort_week
FROM user_activation
WHERE is_new_user;

-- WHAT: one row per (new user, week offset N) in which the user had any event. Only N = 0..7 are kept.
-- WHY : DISTINCT makes each user count once per week, however many events they had.
--       (e.event_week - cohort_week) is a number of days, divided by 7 to give whole weeks.
CREATE OR REPLACE TABLE user_active_weeks AS
SELECT DISTINCT
    n.user_id,
    n.cohort_week,
    CAST((CAST(date_trunc('week', e.event_time) AS DATE) - n.cohort_week) / 7 AS INT) AS week_n
FROM events e
JOIN new_users n ON n.user_id = e.user_id
WHERE CAST(date_trunc('week', e.event_time) AS DATE) - n.cohort_week BETWEEN 0 AND 7 * 7;

-- WHAT: the activity cohort table: cohort size, users active in week N, retention %.
-- WHY : the core retention view. Every (cohort, N) cell exists; cells beyond Nov 30 get NULL retention (masked).
--       generate_series(0, 7) creates N = 0..7 so that masked cells still appear as rows.
-- @export: 40_cohort_retention
WITH cohort_size AS (
    SELECT cohort_week, count(*) AS cohort_users FROM new_users GROUP BY 1
),
grid AS (
    SELECT c.cohort_week, c.cohort_users, g.n AS week_n,
           c.cohort_week + CAST(7 * g.n AS INT) AS calendar_week_start
    FROM cohort_size c, generate_series(0, 7) AS g(n)
),
active AS (
    SELECT cohort_week, week_n, count(*) AS active_users FROM user_active_weeks GROUP BY 1, 2
)
SELECT
    grid.cohort_week,
    grid.cohort_users,
    grid.week_n,
    grid.calendar_week_start,
    grid.calendar_week_start > DATE '2019-11-30'                          AS is_masked,
    grid.calendar_week_start + 6 > DATE '2019-11-30'
      AND grid.calendar_week_start <= DATE '2019-11-30'                   AS is_partial_week,
    CASE WHEN grid.calendar_week_start <= DATE '2019-11-30' THEN coalesce(a.active_users, 0) END AS active_users,
    CASE WHEN grid.calendar_week_start <= DATE '2019-11-30'
         THEN round(100.0 * coalesce(a.active_users, 0) / grid.cohort_users, 2) END AS retention_pct
FROM grid
LEFT JOIN active a ON a.cohort_week = grid.cohort_week AND a.week_n = grid.week_n
ORDER BY grid.cohort_week, grid.week_n;

-- WHAT: user-weighted average retention for each week N, using only cohorts where week N is fully observed.
-- WHY : one summary line ("typical week-1 retention") for the findings. Partial weeks and masked cells are left out
--       so the average is not dragged down by incomplete data. The first cohort (Oct 8-13) is kept: it is a
--       partial ENTRY week but its follow-up weeks are complete.
-- @export: 41_cohort_retention_avg
SELECT
    week_n,
    count(*)                                                    AS cohorts_used,
    sum(active_users)                                           AS active_users,
    sum(cohort_users)                                           AS cohort_users,
    round(100.0 * sum(active_users) / sum(cohort_users), 2)     AS weighted_retention_pct
FROM read_csv_auto('outputs/tables/40_cohort_retention.csv')
WHERE NOT is_masked AND NOT is_partial_week
GROUP BY week_n
ORDER BY week_n;

-- WHAT: sanity checks required by the brief.
-- WHY : (1) week-0 retention must be 100% for every cohort, (2) cohort sizes must add up to all new users,
--       (3) no retention can exceed 100%.
-- @export: 42_cohort_checks
SELECT
    (SELECT min(retention_pct) = 100 AND max(retention_pct) = 100
       FROM read_csv_auto('outputs/tables/40_cohort_retention.csv') WHERE week_n = 0)    AS week0_is_100_pct,
    (SELECT sum(DISTINCT cohort_users) FROM read_csv_auto('outputs/tables/40_cohort_retention.csv')) AS sum_of_cohort_sizes,
    (SELECT count(*) FROM new_users)                                                      AS total_new_users,
    (SELECT max(retention_pct) <= 100 FROM read_csv_auto('outputs/tables/40_cohort_retention.csv'))  AS no_cell_above_100;

-- WHAT: purchase weeks for first-time buyers.
-- WHY : a first-time buyer = a NEW user whose first purchase we see in the data. Their cohort week is the week
--       of that first purchase. DISTINCT gives one row per (buyer, week with a purchase).
CREATE OR REPLACE TABLE buyer_weeks AS
SELECT DISTINCT
    e.user_id,
    CAST(date_trunc('week', e.event_time) AS DATE)                       AS purchase_week
FROM events e
JOIN new_users n ON n.user_id = e.user_id
WHERE e.event_type = 'purchase';

CREATE OR REPLACE TABLE first_time_buyers AS
SELECT user_id, min(purchase_week) AS first_purchase_week
FROM buyer_weeks
GROUP BY user_id;

-- WHAT: purchase retention - of first-time buyers in week W, % who buy again in week W+N (N = 1..7).
-- WHY : repeat purchase is the real retention signal for a shop. Cells beyond Nov 30 are masked (NULL).
--       Caveat: Nov 15 has no purchase events, so the Nov 11 cohort and Nov 11 follow-up cells are understated.
-- @export: 43_purchase_retention
WITH sizes AS (
    SELECT first_purchase_week, count(*) AS first_time_buyers FROM first_time_buyers GROUP BY 1
),
grid AS (
    SELECT s.first_purchase_week, s.first_time_buyers, g.n AS week_n,
           s.first_purchase_week + CAST(7 * g.n AS INT) AS calendar_week_start
    FROM sizes s, generate_series(1, 7) AS g(n)
),
repeat_buyers AS (
    SELECT f.first_purchase_week,
           CAST((b.purchase_week - f.first_purchase_week) / 7 AS INT) AS week_n,
           count(*) AS buyers_again
    FROM first_time_buyers f
    JOIN buyer_weeks b ON b.user_id = f.user_id AND b.purchase_week > f.first_purchase_week
    GROUP BY 1, 2
)
SELECT
    grid.first_purchase_week,
    grid.first_time_buyers,
    grid.week_n,
    grid.calendar_week_start > DATE '2019-11-30'                                      AS is_masked,
    grid.calendar_week_start + 6 > DATE '2019-11-30'
      AND grid.calendar_week_start <= DATE '2019-11-30'                               AS is_partial_week,
    CASE WHEN grid.calendar_week_start <= DATE '2019-11-30' THEN coalesce(r.buyers_again, 0) END AS buyers_again,
    CASE WHEN grid.calendar_week_start <= DATE '2019-11-30'
         THEN round(100.0 * coalesce(r.buyers_again, 0) / grid.first_time_buyers, 2) END AS repurchase_pct
FROM grid
LEFT JOIN repeat_buyers r ON r.first_purchase_week = grid.first_purchase_week AND r.week_n = grid.week_n
ORDER BY grid.first_purchase_week, grid.week_n;

-- WHAT: % of first-time buyers who buy AGAIN in ANY later week, by first-purchase week.
-- WHY : a single repeat-purchase rate per cohort. Older cohorts had more time to come back, so compare
--       cohorts with the same number of weeks observed (weeks_observed_after).
-- @export: 44_repeat_purchase_any_later_week
SELECT
    f.first_purchase_week,
    count(DISTINCT f.user_id)                                             AS first_time_buyers,
    (DATE '2019-11-30' - f.first_purchase_week) // 7                      AS full_weeks_observed_after,
    count(DISTINCT r.user_id)                                             AS bought_again,
    -- masked (NULL) when no later week has started yet; DISTINCT because the join repeats a buyer once per later week
    CASE WHEN f.first_purchase_week + 7 <= DATE '2019-11-30'
         THEN round(100.0 * count(DISTINCT r.user_id) / count(DISTINCT f.user_id), 2) END AS bought_again_pct
FROM first_time_buyers f
LEFT JOIN buyer_weeks r ON r.user_id = f.user_id AND r.purchase_week > f.first_purchase_week
GROUP BY f.first_purchase_week
ORDER BY f.first_purchase_week;

-- WHAT: check - first-time buyers by cohort add up to the number of new users who ever purchased.
-- WHY : required "users in cohorts sum to total" check, repeated for the purchase cohorts.
-- @export: 45_purchase_cohort_check
SELECT
    (SELECT count(*) FROM first_time_buyers)                                         AS buyers_in_cohorts,
    (SELECT count(*) FROM user_activation WHERE is_new_user AND first_purchase_time IS NOT NULL) AS new_users_who_ever_purchased;
