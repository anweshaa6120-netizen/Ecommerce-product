# Findings: what is holding back purchases (Oct–Nov 2019)

**Data:** 109,820,004 events from 5,316,649 users and 23,016,650 sessions in one online store (mostly electronics and appliances).

## Three findings

**1. Most visits never reach the cart.** Only 9.23% of sessions that view a product add anything to the cart, and 54.36% of the sessions that do add leave without buying. End to end, 4.21% of viewing sessions end in a purchase.
*So what: the product page is the biggest leak, not checkout.* The gap is widest in apparel (2.84% add to cart), furniture (2.90%) and accessories (2.95%), against 11.83% for electronics. Items under $20 are the worst on abandonment: 68.87%.

**2. New users decide in their first visit.** 7.83% of new users buy within 7 days, and the median buyer does it 0.19 hours (11.5 minutes) after arriving. Users who add to cart on day one activate at 49.62%, versus 4.12% for those who don't.
*So what: the first session is the moment to win, so onboarding effort should go there.* (This is a pattern, not proof that carting causes buying; the A/B test below checks it.)

**3. Few users come back.** 22.92% of new users are active again the following week, 50.80% of all users visit on a single day only, and stickiness (average daily users ÷ monthly users) is 6.91% in October and 7.78% in November. Buyers do return: 37.33% of first-time buyers in the week of Oct 7 bought again within seven weeks.
*So what: growth relies on new arrivals; there is no strong habit loop to build on.*

## Recommendations

1. **Fix the product page where it is weakest:** apparel, furniture, accessories and items under $20 (clearer price/delivery information, easier add to cart).
2. **Get new users to the cart in their first session** (the A/B test below).
3. **Win back abandoned carts:** with 54.36% abandonment, a same-day and next-day reminder is the cheapest recovery lever.

## Proposed A/B test: first-session add-to-cart prompt

- **Hypothesis:** showing a new user a one-tap "add to cart" prompt on the product they are viewing (after their second product view) raises 7-day activation.
- **Primary metric:** 7-day activation rate (baseline 7.83%).
- **Guardrails:** cart-to-purchase conversion must not fall (carts should not just be low-intent); revenue per new user; pages viewed per session; page load time.
- **Randomisation:** by user, 50/50, assigned at first visit, new users only; the same user always sees the same version.
- **Sample size:** to detect a 5% relative lift (7.83% to 8.22%, +0.39 points) at alpha 0.05 and power 0.80, we need 75,597 users per arm (151,194 in total). At 83,396 new users a day that is about 1.8 days of traffic.
- **Why 5%:** it is the smallest lift worth shipping (about 326 extra activated users a day) and a light prompt is unlikely to deliver more than that.
- **Duration:** 14 days of sign-ups to cover two full weeks (weekends behave differently), plus 7 days for activation to mature: 21 days. After 14 days each arm has 583,774 users, enough to detect a 0.139-point lift (1.78% relative).

## Read with care

- "New" users are those first seen from Oct 8 (Oct 1–7 is a burn-in, since earlier customers cannot be told apart). Users first seen Nov 24–30 are excluded from activation because they had less than 7 days.
- Nov 15 has no purchase events (a tracking gap), and Nov 14–17 is a promotion burst. Without those days, activation is 7.24%. The session funnel leaves Nov 15 out.
- 32.97% of purchase sessions have no cart event in the same session, so the strict view-cart-purchase funnel understates purchases.
