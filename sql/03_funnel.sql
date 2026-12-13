-- =====================================================================================
-- 03_funnel.sql  -  view -> cart -> purchase conversion and where people drop off
-- =====================================================================================
-- FUNNEL DEFINITION (used everywhere in this file)
--   We count DISTINCT sessions (or users) that reached each step, not raw events.
--   Steps are NESTED so the funnel can only shrink:
--       reached_view     = had a view
--       reached_cart     = had a view AND a cart
--       reached_purchase = had a view AND a cart AND a purchase
--   Order inside a session is ignored (kept simple). Purchases with no cart in the same
--   session are counted separately (has_purchase_any) so we can see how many are left out.
--   DATA FIX: 2019-11-15 has zero purchase events (tracking outage), which would make every
--   session that day look like an abandoned cart. Session-level tables therefore EXCLUDE events
--   on that day. The user-level funnel keeps all days (a user can still buy on another day).

-- WHAT: one row per session with flags for which event types it contained.
-- WHY : every session-level funnel number below is a simple SUM over these flags.
--       Sessions with a NULL id (12 rows) are dropped.
--       start_time = first event of the session, used for weekday/hour cuts.
CREATE OR REPLACE TABLE session_base AS
SELECT
    user_session,
    min(user_id)                                    AS user_id,
    min(event_time)                                 AS start_time,
    bool_or(event_type = 'view')                    AS has_view,
    bool_or(event_type = 'cart')                    AS has_cart,
    bool_or(event_type = 'purchase')                AS has_purchase_any,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')              AS reached_cart,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')
      AND bool_or(event_type = 'purchase')          AS reached_purchase
FROM events
WHERE user_session IS NOT NULL
  AND CAST(event_time AS DATE) <> DATE '2019-11-15'   -- purchase-tracking outage day (see 01_data_quality.md)
GROUP BY user_session;

-- WHAT: the same flags per (session, top_category).
-- WHY : lets us ask "of sessions that looked at category X, how many carted / bought in X?"
--       view_events is kept to rank categories by number of views.
CREATE OR REPLACE TABLE session_category AS
SELECT
    user_session,
    top_category,
    sum((event_type = 'view')::INT)                 AS view_events,
    bool_or(event_type = 'view')                    AS has_view,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')              AS reached_cart,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')
      AND bool_or(event_type = 'purchase')          AS reached_purchase
FROM events
WHERE user_session IS NOT NULL
  AND CAST(event_time AS DATE) <> DATE '2019-11-15'   -- purchase-tracking outage day (see 01_data_quality.md)
GROUP BY user_session, top_category;

-- WHAT: the same flags per (session, price band of the product in the event).
-- WHY : shows whether cheap vs expensive products convert differently.
--       Rows with price <= 0 are excluded (bad data, see data-quality report).
--       Bands: <20, 20-50, 50-100, 100-300, 300+ (lower bound inclusive).
CREATE OR REPLACE TABLE session_band AS
SELECT
    user_session,
    CASE WHEN price < 20  THEN '1: <20'
         WHEN price < 50  THEN '2: 20-50'
         WHEN price < 100 THEN '3: 50-100'
         WHEN price < 300 THEN '4: 100-300'
         ELSE                  '5: 300+' END       AS price_band,
    bool_or(event_type = 'view')                    AS has_view,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')              AS reached_cart,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')
      AND bool_or(event_type = 'purchase')          AS reached_purchase
FROM events
WHERE user_session IS NOT NULL
  AND CAST(event_time AS DATE) <> DATE '2019-11-15'   -- purchase-tracking outage day (see 01_data_quality.md) AND price > 0
GROUP BY user_session, price_band;

-- WHAT: one row per user with the same flags (a user "reached" a step if ANY of their sessions did).
-- WHY : the user-level funnel answers "what share of PEOPLE buy", the session-level one answers
--       "what share of VISITS convert". Both are needed.
CREATE OR REPLACE TABLE user_base AS
SELECT
    user_id,
    bool_or(event_type = 'view')                    AS has_view,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')              AS reached_cart,
    bool_or(event_type = 'view')
      AND bool_or(event_type = 'cart')
      AND bool_or(event_type = 'purchase')          AS reached_purchase,
    bool_or(event_type = 'purchase')                AS has_purchase_any
FROM events
GROUP BY user_id;

-- WHAT: overall funnel at SESSION level and USER level, with step conversion and drop-off.
-- WHY : the headline funnel. step_conversion = this step / previous step. drop_off = 1 - step_conversion.
--       Cart abandonment = share of cart sessions (users) that never purchased = 1 - cart_to_purchase.
-- @export: 10_funnel_overall
WITH counts AS (
    SELECT 'session' AS level,
           sum(has_view::INT)         AS n_view,
           sum(reached_cart::INT)     AS n_cart,
           sum(reached_purchase::INT) AS n_purchase,
           sum(has_purchase_any::INT) AS n_purchase_any_no_cart_needed
    FROM session_base
    UNION ALL
    SELECT 'user',
           sum(has_view::INT), sum(reached_cart::INT), sum(reached_purchase::INT), sum(has_purchase_any::INT)
    FROM user_base
)
SELECT
    level,
    n_view                                                     AS viewed,
    n_cart                                                     AS carted,
    n_purchase                                                 AS purchased,
    round(100.0 * n_cart     / n_view, 2)                      AS view_to_cart_pct,
    round(100.0 * n_purchase / n_cart, 2)                      AS cart_to_purchase_pct,
    round(100.0 * n_purchase / n_view, 2)                      AS view_to_purchase_pct,
    round(100.0 - 100.0 * n_cart / n_view, 2)                  AS dropoff_view_to_cart_pct,
    round(100.0 - 100.0 * n_purchase / n_cart, 2)              AS cart_abandonment_pct,
    n_purchase_any_no_cart_needed                              AS any_purchase_ignoring_cart_rule,
    round(100.0 * n_purchase_any_no_cart_needed / n_view, 2)   AS any_purchase_pct_of_viewers
FROM counts;

-- WHAT: sanity check - counts must shrink at every step.
-- WHY : required check. If any column is FALSE the funnel definition is broken.
-- @export: 11_funnel_check
SELECT level, viewed > carted AND carted > purchased AS monotonic_decreasing
FROM read_csv_auto('outputs/tables/10_funnel_overall.csv');

-- WHAT: the funnel for every segment, stacked into one long table (dimension, segment, counts, rates).
-- WHY : one tidy table is easy to chart and to load into Power BI.
--       Segments are measured at SESSION level. top_category = top 10 categories by view events.
--       weekday/hour come from the session's first event (UTC).
CREATE OR REPLACE TABLE funnel_segments AS
WITH top10 AS (
    SELECT top_category
    FROM session_category
    GROUP BY top_category
    ORDER BY sum(view_events) DESC
    LIMIT 10
),
all_segments AS (
    SELECT 'top_category' AS dimension, c.top_category AS segment, c.top_category AS sort_key,
           c.has_view, c.reached_cart, c.reached_purchase
    FROM session_category c
    WHERE c.top_category IN (SELECT top_category FROM top10)
    UNION ALL
    SELECT 'price_band', price_band, price_band, has_view, reached_cart, reached_purchase
    FROM session_band
    UNION ALL
    SELECT 'weekday',
           strftime(start_time, '%a'),
           CAST(isodow(start_time) AS VARCHAR),            -- 1 = Monday, so rows sort Mon..Sun
           has_view, reached_cart, reached_purchase
    FROM session_base
    UNION ALL
    SELECT 'hour_utc',
           lpad(CAST(hour(start_time) AS VARCHAR), 2, '0'),
           lpad(CAST(hour(start_time) AS VARCHAR), 2, '0'),
           has_view, reached_cart, reached_purchase
    FROM session_base
)
SELECT
    dimension, segment, sort_key,
    sum(has_view::INT)                                        AS sessions_viewed,
    sum(reached_cart::INT)                                    AS sessions_carted,
    sum(reached_purchase::INT)                                AS sessions_purchased,
    round(100.0 * sum(reached_cart::INT)     / sum(has_view::INT), 2)         AS view_to_cart_pct,
    round(100.0 * sum(reached_purchase::INT) / nullif(sum(reached_cart::INT), 0), 2) AS cart_to_purchase_pct,
    round(100.0 * sum(reached_purchase::INT) / sum(has_view::INT), 2)         AS view_to_purchase_pct,
    round(100.0 - 100.0 * sum(reached_purchase::INT) / nullif(sum(reached_cart::INT), 0), 2) AS cart_abandonment_pct
FROM all_segments
GROUP BY dimension, segment, sort_key;

-- @export: 12_funnel_by_segment
SELECT * EXCLUDE (sort_key)
FROM funnel_segments
ORDER BY dimension, sort_key;

-- WHAT: the weakest segment in each dimension at each step (segments with >= 10,000 viewing sessions).
-- WHY : answers "where is the problem?". The volume floor stops tiny segments winning by chance.
--       Lowest view_to_cart = people browse but don't add to cart. Lowest cart_to_purchase = highest abandonment.
-- @export: 13_worst_segments
WITH ranked AS (
    SELECT *,
           row_number() OVER (PARTITION BY dimension ORDER BY view_to_cart_pct ASC, segment)      AS rank_v2c,
           row_number() OVER (PARTITION BY dimension ORDER BY cart_to_purchase_pct ASC, segment)  AS rank_c2p
    FROM funnel_segments
    WHERE sessions_viewed >= 10000
)
SELECT dimension, segment, sessions_viewed, view_to_cart_pct, cart_to_purchase_pct,
       CASE WHEN rank_v2c = 1 THEN 'lowest view_to_cart' ELSE 'lowest cart_to_purchase' END AS why_flagged
FROM ranked
WHERE rank_v2c = 1 OR rank_c2p = 1
ORDER BY dimension, why_flagged;

-- WHAT: how many purchase sessions have NO cart event in the same session.
-- WHY : the strict funnel leaves these out. Knowing the size tells us how much we understate purchases
--       (typical cause: item added to cart in an earlier session, or "buy now").
-- @export: 14_purchases_without_cart
SELECT
    sum(has_purchase_any::INT)                                           AS purchase_sessions_any,
    sum((has_purchase_any AND NOT has_cart)::INT)                        AS purchase_sessions_without_cart,
    round(100.0 * sum((has_purchase_any AND NOT has_cart)::INT) / sum(has_purchase_any::INT), 2) AS pct_without_cart
FROM session_base;
