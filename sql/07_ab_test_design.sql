-- =====================================================================================
-- 07_ab_test_design.sql  -  Sample size and duration for the proposed A/B test
-- =====================================================================================
-- THE TEST (details in findings.md)
--   Idea       : in a new user's FIRST session, prompt them to add a viewed product to the cart.
--   Primary    : 7-day activation rate (same definition as step 4).
--   Unit       : the user (randomised once, at first_seen), 50 / 50 control vs treatment.
--
-- SAMPLE SIZE FORMULA (two-sided test of two proportions)
--   n per arm = (z_alpha/2 + z_power)^2 * ( p1*(1-p1) + p2*(1-p2) ) / (p2 - p1)^2
--   p1 = baseline activation rate, p2 = p1 * (1 + MDE),  MDE = relative lift we want to be able to detect.
--   alpha = 0.05 -> z = 1.959964      power = 0.80 -> z = 0.841621

-- WHAT: required sample size for several candidate MDEs, using the OBSERVED baseline from step 4.
-- WHY : shows the trade-off between how small an effect we can detect and how many users we need.
--       Two baselines are shown: all eligible new users, and excluding the Nov 14-17 promo burst
--       (a more "ordinary-week" baseline). days_at_100pct_traffic = total users needed / average new users per day.
-- @export: 50_ab_sample_size
WITH inputs AS (
    SELECT
        'all eligible new users'                                       AS baseline_name,
        activation_rate_pct / 100.0                                    AS p1
    FROM read_csv_auto('outputs/tables/21_activation_overall.csv')
    UNION ALL
    SELECT
        'excluding first seen Nov 14-17',
        activation_rate_pct / 100.0
    FROM read_csv_auto('outputs/tables/24_activation_sensitivity.csv')
    WHERE population = 'excluding first seen Nov 14-17'
),
traffic AS (
    -- average number of eligible new users arriving per day (Oct 8 .. Nov 23 = 47 days)
    SELECT eligible_new_users / (DATE '2019-11-24' - DATE '2019-10-08') AS new_users_per_day
    FROM read_csv_auto('outputs/tables/21_activation_overall.csv')
),
mdes AS (
    SELECT unnest([0.03, 0.05, 0.10, 0.15]) AS mde_rel
),
calc AS (
    SELECT
        i.baseline_name,
        i.p1,
        m.mde_rel,
        i.p1 * (1 + m.mde_rel)                                         AS p2,
        pow(1.959964 + 0.841621, 2)                                    AS z_sq
    FROM inputs i CROSS JOIN mdes m
)
SELECT
    baseline_name,
    round(100 * p1, 2)                                                 AS baseline_pct,
    round(100 * mde_rel, 0)                                            AS mde_relative_pct,
    round(100 * p2, 3)                                                 AS target_pct,
    round(100 * (p2 - p1), 3)                                          AS absolute_lift_pp,
    CAST(ceil(z_sq * (p1 * (1 - p1) + p2 * (1 - p2)) / pow(p2 - p1, 2)) AS BIGINT)            AS n_per_arm,
    CAST(2 * ceil(z_sq * (p1 * (1 - p1) + p2 * (1 - p2)) / pow(p2 - p1, 2)) AS BIGINT)        AS n_total,
    round(2 * ceil(z_sq * (p1 * (1 - p1) + p2 * (1 - p2)) / pow(p2 - p1, 2)) / t.new_users_per_day, 1) AS days_at_100pct_traffic,
    CAST(round(t.new_users_per_day, 0) AS BIGINT)                      AS avg_new_users_per_day
FROM calc CROSS JOIN traffic t
ORDER BY baseline_name, mde_rel;

-- WHAT: what a fixed 14-day enrolment can detect (smallest relative lift with 80% power at alpha 0.05).
-- WHY : we want whole weeks of data (weekday vs weekend behaviour differs a lot, see step 3), so the test runs
--       at least 14 days of enrolment + 7 days to let the last users activate = 21 days to a final read.
--       Solving the formula for the lift: delta = (z_a + z_b) * sqrt(2 * p * (1 - p) / n)  (normal approximation).
-- @export: 51_ab_duration
WITH x AS (
    SELECT
        activation_rate_pct / 100.0                                    AS p,
        eligible_new_users / (DATE '2019-11-24' - DATE '2019-10-08')   AS users_per_day
    FROM read_csv_auto('outputs/tables/21_activation_overall.csv')
)
SELECT
    CAST(round(users_per_day, 0) AS BIGINT)                            AS avg_new_users_per_day,
    14                                                                 AS enrolment_days,
    CAST(round(14 * users_per_day / 2, 0) AS BIGINT)                   AS users_per_arm_after_14_days,
    round(100 * (1.959964 + 0.841621) * sqrt(2 * p * (1 - p) / (14 * users_per_day / 2)), 3) AS detectable_lift_pp,
    round(100 * (1.959964 + 0.841621) * sqrt(2 * p * (1 - p) / (14 * users_per_day / 2)) / p, 2) AS detectable_lift_relative_pct
FROM x;

-- WHAT: business value of the chosen MDE (5% relative lift): extra activated users per day if shipped to all new users.
-- WHY : justifies the MDE. A lift smaller than this would be too small to matter for the business, so we do not
--       need a bigger (slower) test to chase it.
-- @export: 52_ab_value_of_mde
SELECT
    round(100 * activation_rate_pct / 100.0 * 0.05, 3)                                         AS mde_absolute_pp,
    CAST(round(eligible_new_users / (DATE '2019-11-24' - DATE '2019-10-08'), 0) AS BIGINT)     AS new_users_per_day,
    CAST(round(eligible_new_users / (DATE '2019-11-24' - DATE '2019-10-08')
               * activation_rate_pct / 100.0 * 0.05, 0) AS BIGINT)                             AS extra_activated_users_per_day
FROM read_csv_auto('outputs/tables/21_activation_overall.csv');
