# METRICS.md: every metric exactly as computed

All times are UTC. "Events" are rows of `data/events.parquet` (after removing exact duplicates). SQL file in the last column.

## Metric definitions

| Metric | Numerator | Denominator | Filters / notes | SQL |
|---|---|---|---|---|
| **Session** | – | – | One distinct `user_session` value. 12 events with a NULL session are dropped from session metrics. | 03 |
| **Reached view** (session / user) | sessions (users) with ≥1 `view` event | – | The funnel's starting population. | 03 |
| **Reached cart** | sessions (users) with ≥1 `view` AND ≥1 `cart` | – | Nested: cart requires a view. Order of events inside the session is ignored. | 03 |
| **Reached purchase** | sessions (users) with ≥1 `view` AND ≥1 `cart` AND ≥1 `purchase` | – | Nested, so counts can only shrink. | 03 |
| **View → cart %** | reached cart | reached view | Session level excludes events on 2019-11-15. | 03 |
| **Cart → purchase %** | reached purchase | reached cart | Same filter. | 03 |
| **View → purchase %** | reached purchase | reached view | Same filter. | 03 |
| **Cart abandonment %** | reached cart − reached purchase | reached cart | = 100 − cart→purchase %. | 03 |
| **Purchases without cart** | sessions with a purchase and no cart event | sessions with a purchase | Shows how much the nested funnel leaves out. | 03 |
| **Segment funnels** | as above, per segment | as above | Session level. `top_category`: top 10 by number of view events. `price_band` uses the event's product price (<20, 20–50, 50–100, 100–300, 300+; lower bound inclusive; price ≤ 0 excluded). Weekday and hour use the session's first event. A session can appear in several categories or price bands. | 03 |
| **first_seen** | – | – | Timestamp of a user's first event in the data. | 04 |
| **New user** | – | – | `first_seen` ≥ 2019-10-08 00:00. | 04 |
| **Eligible new user** | – | – | New user AND `first_seen` < 2019-11-24 00:00 (full 7-day window fits in the data). | 04 |
| **Activated (7d)** | eligible new users with a purchase ≤ `first_seen` + 7 days | eligible new users | Purchase in the very first session counts. | 04 |
| **Activation rate %** | activated (7d) | eligible new users | Also cut by first-seen Monday-week and by `top_category` of the first viewed product (top 10 by user count; users with no view event excluded). | 04 |
| **Median hours to first purchase** | – | – | Median of (first purchase time − `first_seen`) in hours, among activated users only. | 04 |
| **Early-cart split** | activated users | eligible new users with / without a cart event on their first calendar day | Descriptive only; not causal. | 04 |
| **DAU** | distinct `user_id` with any event that day | – | Any event type counts as active. | 05 |
| **WAU** | distinct `user_id` per Monday-start week | – | Weeks of Sep 30 (Oct 1–6 only) and Nov 25 (Nov 25–30 only) are partial. | 05 |
| **MAU** | distinct `user_id` per calendar month | – | – | 05 |
| **Stickiness %** | average DAU in the month | MAU of the month | Monthly. | 05 |
| **Sessions per active user (weekly)** | distinct sessions in the week | WAU | – | 05 |
| **Events per session** | events | distinct sessions | Overall, weekly, and by session type (browse only / cart no purchase / purchase). | 05 |
| **Days-active distribution** | users with N distinct active days | all users | Whole two-month period. | 05 |
| **Cohort** | – | – | New users grouped by Monday-start week of `first_seen`. Cohort sizes sum to all new users (4,359,106; includes users first seen Nov 24–30). | 06 |
| **Retention week N %** | cohort users with any event in week (cohort week + N) | cohort size | N = 0..7. Week 0 = 100% by construction. Cells for weeks starting after Nov 30 are empty (masked). The Nov 25 week is flagged `is_partial_week` (6 days). | 06 |
| **Weighted average retention** | sum of active users | sum of cohort sizes | Only cells not masked and not partial. | 06 |
| **First-time buyer** | – | – | New user whose first purchase is seen in the data; cohort = Monday-week of that purchase. | 06 |
| **Repurchase week N %** | first-time buyers with a purchase in week (first-purchase week + N) | first-time buyers in the cohort | N = 1..7; masked beyond Nov 30. | 06 |
| **Bought again (any later week) %** | first-time buyers with a purchase in any later week | first-time buyers in the cohort | Older cohorts have had longer to repeat, so compare only cohorts with equal weeks observed. Empty when no later week has started. | 06 |
| **Sample size per arm** | – | – | n = (z₍α/2₎ + z₍power₎)² · [p₁(1−p₁) + p₂(1−p₂)] / (p₂−p₁)², α = 0.05 (z = 1.959964), power = 0.80 (z = 0.841621), p₁ = observed activation rate, p₂ = p₁ × (1 + MDE). Cross-checked with SciPy. | 07 |

## Assumptions

1. **Burn-in (left-censoring).** The data starts on Oct 1, so anyone "first seen" Oct 1–7 may be an existing customer. They are excluded from "new users". Users first seen after Oct 7 may still include some returning customers, so activation and retention are best read as approximate.
2. **Dedup.** Rows identical in every column are removed (130,739 of 109,950,743 rows, 0.12%). Two genuine identical events in the same second would also be collapsed.
3. **7-day window.** Exactly 168 hours from `first_seen`. Users first seen Nov 24–30 are left out of the activation denominator because the window would run past Nov 30.
4. **Missing values.** Missing `category_code` and `brand` become `'unknown'` and are kept as a segment. `top_category` is the text before the first dot.
5. **Nested funnel, order ignored.** A session counts as "reaching cart" if it contains a view and a cart event, regardless of order.
6. **Tracking gap.** Nov 15 has 0 purchase events, so session-level funnel tables exclude that day. The user-level funnel, activation and retention keep it (a user can buy on another day), and a sensitivity check shows activation without Nov 14–17.
7. **Weeks start on Monday**, calendar months are Oct and Nov.

## Limitations

- **Two months of data**: no long-term retention, no seasonality beyond one promo burst, and the first and last weeks are partial.
- **Nov 14–17 promo burst** (~4× normal traffic) and the **Nov 15 purchase outage** distort week-level numbers for the Nov 11 week; cart-event volume also changes level around Oct 28 and Nov 8, which may be tracking changes rather than behaviour.
- **No device, channel, country or order data**: we cannot split by acquisition source or measure revenue or returns, so the A/B test guardrails such as revenue per user are proposed but not baselined here.
- **A session is not a visit by one person on one device** when cookies reset, and user IDs are not guaranteed to be people. A user who clears cookies would look like a new user.
- **Correlation only**: the early-cart finding (49.62% vs 4.12%) shows association; the A/B test is what would show a causal effect.
- 32.97% of purchase sessions have no cart event, so cart-based metrics understate purchasing behaviour.
- `first_view_category` is the category of the earliest view; ties in the same second are broken alphabetically so results are reproducible.
