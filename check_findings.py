"""
check_findings.py - cross-checks every number in findings.md against the CSVs in outputs/tables.

For each claim we: (1) look the value up in a table, (2) format it the way findings.md writes it,
(3) confirm that text appears in findings.md. Afterwards any number in findings.md that was NOT matched
by a claim is listed, so nothing invented can slip through.
Run:  python check_findings.py      (after python run.py)
"""
import re
import pandas as pd

T = "outputs/tables/"
txt = open("findings.md").read()


def t(name):
    return pd.read_csv(T + name)


def row(name, **where):
    df = t(name)
    for k, v in where.items():
        df = df[df[k].astype(str) == str(v)]
    assert len(df) == 1, f"{name} {where} -> {len(df)} rows"
    return df.iloc[0]


pct = lambda v: f"{v:.2f}%"
n0 = lambda v: f"{int(round(v)):,}"

claims = []   # (description, table, shown-in-findings text)
def claim(desc, table, shown):
    claims.append((desc, table, shown))

dq = row("01_dq_overview.csv")
claim("total events", "01_dq_overview", n0(dq.total_events))
claim("total users", "01_dq_overview", n0(dq.total_users))
claim("total sessions", "01_dq_overview", n0(dq.total_sessions))

fs = row("10_funnel_overall.csv", level="session")
claim("session view->cart %", "10_funnel_overall", pct(fs.view_to_cart_pct))
claim("session cart abandonment %", "10_funnel_overall", pct(fs.cart_abandonment_pct))
claim("session view->purchase %", "10_funnel_overall", pct(fs.view_to_purchase_pct))

for cat in ["apparel", "furniture", "accessories", "electronics"]:
    claim(f"view->cart % {cat}", "12_funnel_by_segment", pct(row("12_funnel_by_segment.csv", dimension="top_category", segment=cat).view_to_cart_pct))
claim("abandonment % price <20", "12_funnel_by_segment", pct(row("12_funnel_by_segment.csv", dimension="price_band", segment="1: <20").cart_abandonment_pct))

ao = row("21_activation_overall.csv")
claim("activation %", "21_activation_overall", pct(ao.activation_rate_pct))
claim("median hours to 1st purchase", "21_activation_overall", f"{ao.median_hours_to_first_purchase:.2f} hours")
claim("median minutes to 1st purchase", "21_activation_overall", f"{ao.median_minutes_to_first_purchase:.1f} minutes")
claim("activation, cart on day 1", "25_activation_by_early_cart", pct(row("25_activation_by_early_cart.csv", segment="added to cart on first day").activation_rate_pct))
claim("activation, no cart on day 1", "25_activation_by_early_cart", pct(row("25_activation_by_early_cart.csv", segment="no cart on first day").activation_rate_pct))
claim("activation excl. Nov 14-17", "24_activation_sensitivity", pct(row("24_activation_sensitivity.csv", population="excluding first seen Nov 14-17").activation_rate_pct))

claim("week-1 retention (weighted)", "41_cohort_retention_avg", pct(row("41_cohort_retention_avg.csv", week_n=1).weighted_retention_pct))
claim("% users active 1 day only", "35_days_active_distribution", pct(row("35_days_active_distribution.csv", days_active_bucket="1 day").pct_of_users))
m = t("32_mau_stickiness.csv")
claim("stickiness Oct", "32_mau_stickiness", pct(m.iloc[0].stickiness_pct))
claim("stickiness Nov", "32_mau_stickiness", pct(m.iloc[1].stickiness_pct))
claim("repeat buyers, week of Oct 7", "44_repeat_purchase_any_later_week", pct(row("44_repeat_purchase_any_later_week.csv", first_purchase_week="2019-10-07").bought_again_pct))

pw = row("14_purchases_without_cart.csv")
claim("% purchase sessions with no cart", "14_purchases_without_cart", pct(pw.pct_without_cart))

ab = row("50_ab_sample_size.csv", baseline_name="all eligible new users", mde_relative_pct="5.0")
claim("baseline %", "50_ab_sample_size", f"{ab.baseline_pct:.2f}%")
claim("target % at 5% MDE", "50_ab_sample_size", f"{ab.target_pct:.2f}%")
claim("absolute lift (pp)", "50_ab_sample_size", f"{ab.absolute_lift_pp:.2f} points")
claim("n per arm", "50_ab_sample_size", n0(ab.n_per_arm))
claim("n total", "50_ab_sample_size", n0(ab.n_total))
claim("days at 100% traffic", "50_ab_sample_size", f"{ab.days_at_100pct_traffic:.1f} days")
claim("new users per day", "50_ab_sample_size", n0(ab.avg_new_users_per_day))
du = row("51_ab_duration.csv")
claim("users per arm after 14 days", "51_ab_duration", n0(du.users_per_arm_after_14_days))
claim("detectable lift pp", "51_ab_duration", f"{du.detectable_lift_pp:.3f}-point")
claim("detectable lift relative", "51_ab_duration", f"{du.detectable_lift_relative_pct:.2f}% relative")
claim("extra activated users/day", "52_ab_value_of_mde", f"about {int(row('52_ab_value_of_mde.csv').extra_activated_users_per_day)} extra")

# ---- run the checks
print(f"{'CHECK':45s} {'TABLE':36s} {'IN findings.md':14s} TEXT")
bad = 0
matched_text = ""
for desc, table, shown in claims:
    ok = shown in txt
    bad += not ok
    matched_text += " " + shown
    print(f"{desc:45s} {table:36s} {'OK' if ok else 'MISSING':14s} {shown}")

# ---- any other number in findings.md that no claim covered? (dates, list numbers, 'Oct 1-7', 50/50 etc. are expected)
nums = re.findall(r"\d[\d,]*\.?\d*%?", txt)
covered = set(re.findall(r"\d[\d,]*\.?\d*%?", matched_text))
leftover = sorted({n.rstrip(".") for n in nums} - {c.rstrip(".") for c in covered})
print("\nNumbers in findings.md NOT matched to a table claim (should be dates / list numbers / fixed design choices only):")
print("  ", leftover)
print(f"\n{len(claims) - bad}/{len(claims)} claims verified.")
raise SystemExit(1 if bad else 0)
