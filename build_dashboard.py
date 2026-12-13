"""
build_dashboard.py - step 8.
  (1) reshapes the small aggregated tables in outputs/tables into tidy CSVs for Power BI -> dashboard/*.csv
  (2) builds ONE self-contained HTML file (plotly.js embedded, works offline) -> dashboard/dashboard.html
No analysis here: every number is read from the tables the SQL produced.
"""
import pandas as pd
import plotly.graph_objects as go
from plotly.subplots import make_subplots
from plotly.offline import get_plotlyjs

T = "outputs/tables/"
D = "dashboard/"
BLUE, ORANGE, AQUA, MUTED, INK = "#2a78d6", "#eb6834", "#1baf7a", "#52514e", "#0b0b0b"
SEQ = [[0, "#cde2fb"], [0.35, "#86b6ef"], [0.65, "#2a78d6"], [1, "#0d366b"]]


def export_csvs():
    # ---- funnel: tidy long format (one row per level x step), plus the segment table as is
    f = pd.read_csv(T + "10_funnel_overall.csv")
    rows = []
    for _, r in f.iterrows():
        counts = [("1 view", r.viewed), ("2 cart", r.carted), ("3 purchase", r.purchased)]
        prev = None
        for step, n in counts:
            rows.append(dict(level=r.level, step=step, count=int(n),
                             pct_of_viewers=round(100 * n / r.viewed, 2),
                             pct_of_previous_step=round(100 * n / prev, 2) if prev else 100.0))
            prev = n
    pd.DataFrame(rows).to_csv(D + "funnel_overall.csv", index=False)
    pd.read_csv(T + "12_funnel_by_segment.csv").to_csv(D + "funnel_by_segment.csv", index=False)

    # ---- activation
    pd.read_csv(T + "22_activation_by_week.csv").to_csv(D + "activation_by_week.csv", index=False)
    pd.read_csv(T + "23_activation_by_first_category.csv").to_csv(D + "activation_by_category.csv", index=False)
    pd.read_csv(T + "21_activation_overall.csv").to_csv(D + "activation_overall.csv", index=False)

    # ---- engagement (daily, weekly, monthly)
    pd.read_csv(T + "30_dau.csv").to_csv(D + "engagement_daily.csv", index=False)
    pd.read_csv(T + "31_wau.csv").to_csv(D + "engagement_weekly.csv", index=False)
    pd.read_csv(T + "32_mau_stickiness.csv").to_csv(D + "engagement_monthly.csv", index=False)

    # ---- cohorts: long format (cohort_week, week_n, retention_pct) is what a Power BI matrix visual wants.
    #      Masked cells (after Nov 30) have an EMPTY retention_pct, never 0.
    pd.read_csv(T + "40_cohort_retention.csv").to_csv(D + "cohort_retention.csv", index=False)
    pd.read_csv(T + "43_purchase_retention.csv").to_csv(D + "cohort_purchase_retention.csv", index=False)
    print("-> dashboard/*.csv")


def panel_html(fig, div_id):
    fig.update_layout(template="plotly_white", paper_bgcolor="rgba(0,0,0,0)", plot_bgcolor="rgba(0,0,0,0)",
                      height=430, autosize=True, margin=dict(l=55, r=20, t=50, b=50), font=dict(family="system-ui, sans-serif", size=12, color=INK),
                      legend=dict(orientation="h", y=-0.2))
    return fig.to_html(full_html=False, include_plotlyjs=False, div_id=div_id, default_height="430px", default_width="100%", config={"displaylogo": False, "responsive": True})


def build_html():
    f = pd.read_csv(T + "10_funnel_overall.csv").set_index("level")
    seg = pd.read_csv(T + "12_funnel_by_segment.csv")
    act = pd.read_csv(T + "21_activation_overall.csv").iloc[0]
    aw = pd.read_csv(T + "22_activation_by_week.csv")
    ac = pd.read_csv(T + "23_activation_by_first_category.csv").sort_values("activation_rate_pct")
    dau = pd.read_csv(T + "30_dau.csv")
    wau = pd.read_csv(T + "31_wau.csv")
    mau = pd.read_csv(T + "32_mau_stickiness.csv")
    ret = pd.read_csv(T + "40_cohort_retention.csv")
    avg = pd.read_csv(T + "41_cohort_retention_avg.csv").set_index("week_n")
    ov = pd.read_csv(T + "01_dq_overview.csv").iloc[0]

    # ---- panel 1: funnel (session and user level)
    f1 = go.Figure()
    for lvl, col in [("session", BLUE), ("user", ORANGE)]:
        r = f.loc[lvl]
        vals = [r.viewed, r.carted, r.purchased]
        f1.add_bar(name=f"{lvl}-level", x=["view", "cart", "purchase"], y=[100 * v / vals[0] for v in vals], marker_color=col,
                   text=[f"{v/1e6:.2f}M" for v in vals], textposition="outside",
                   hovertemplate="%{x}: %{y:.1f}% of viewers<br>%{text}<extra>" + lvl + "</extra>")
    f1.update_layout(title="1. Funnel: view > cart > purchase", yaxis_title="% of viewers", yaxis_range=[0, 118], barmode="group")

    # ---- panel 2: activation by week + by first-viewed category
    f2 = make_subplots(rows=1, cols=2, column_widths=[0.5, 0.5], horizontal_spacing=0.16, subplot_titles=("by first-seen week", "by first-viewed category"))
    f2.add_bar(x=[f"{d[5:]} ({n}d)" for d, n in zip(aw.week_start, aw.days_included)], y=aw.activation_rate_pct, marker_color=BLUE,
               text=aw.activation_rate_pct.map(lambda v: f"{v:.1f}%"), textposition="outside", showlegend=False,
               hovertemplate="week of %{x} (days incl.)<br>%{y:.2f}%<extra></extra>", row=1, col=1)
    f2.add_bar(y=ac.first_view_category, x=ac.activation_rate_pct, orientation="h", marker_color=BLUE, showlegend=False,
               text=ac.activation_rate_pct.map(lambda v: f"{v:.1f}%"), textposition="outside",
               hovertemplate="%{y}: %{x:.2f}%<extra></extra>", row=1, col=2)
    f2.update_yaxes(range=[0, 13], title_text="7-day activation %", row=1, col=1)
    f2.update_xaxes(tickangle=-45, row=1, col=1)
    f2.update_xaxes(range=[0, 12.5], row=1, col=2)
    f2.update_layout(title="2. Activation: new users who buy within 7 days")

    # ---- panel 3: engagement trend - DAU (daily) on top, WAU (weekly) below. Two charts, two axes (no dual-axis chart).
    f3 = make_subplots(rows=2, cols=1, vertical_spacing=0.24, subplot_titles=("Daily active users (thousands)", "Weekly active users, full weeks (thousands)"))
    f3.add_scatter(x=dau.event_date, y=dau.dau / 1e3, mode="lines", name="DAU", line=dict(color=BLUE, width=2),
                   hovertemplate="%{x}<br>DAU %{y:.0f}k<extra></extra>", row=1, col=1)
    full = wau[wau.days_in_data >= 7]
    f3.add_scatter(x=full.week_start, y=full.wau / 1e3, mode="markers+lines", name="WAU (week starting)",
                   line=dict(color=ORANGE, width=2), marker=dict(size=8),
                   hovertemplate="week of %{x}<br>WAU %{y:.0f}k<extra></extra>", row=2, col=1)
    f3.add_vrect(x0="2019-11-14", x1="2019-11-17", fillcolor="#e34948", opacity=0.10, line_width=0, row=1, col=1,
                 annotation_text="promo burst", annotation_position="top left")
    f3.update_yaxes(rangemode="tozero")
    f3.update_layout(title="3. Engagement: DAU and WAU")

    # ---- panel 4: cohort heatmap (masked cells stay empty)
    pv = ret.pivot(index="cohort_week", columns="week_n", values="retention_pct")
    size = ret.drop_duplicates("cohort_week").set_index("cohort_week").cohort_users
    ylab = [f"{w[5:]} (n={size[w]/1e3:.0f}k)" for w in pv.index]
    text = pv.map(lambda v: "" if pd.isna(v) else (f"{v:.0f}" if v >= 10 else f"{v:.1f}"))
    f4 = go.Figure(go.Heatmap(z=pv.values, x=[f"W{c}" for c in pv.columns], y=ylab, text=text.values, texttemplate="%{text}",
                              colorscale=SEQ, zmin=0, zmax=40, xgap=2, ygap=2, colorbar=dict(title="% active", len=0.8),
                              hovertemplate="cohort %{y}<br>week %{x}: %{z:.1f}%<extra></extra>"))
    f4.update_yaxes(autorange="reversed")
    f4.update_layout(title="4. Weekly retention of new users (blank = no data yet; colour capped at 40%)")

    kpis = [
        ("Users / events", f"{ov.total_users/1e6:.2f}M / {ov.total_events/1e6:.0f}M"),
        ("Session view>purchase", f"{f.loc['session'].view_to_purchase_pct:.2f}%"),
        ("Cart abandonment (session)", f"{f.loc['session'].cart_abandonment_pct:.1f}%"),
        ("7-day activation", f"{act.activation_rate_pct:.2f}%"),
        ("Median time to 1st purchase", f"{act.median_minutes_to_first_purchase:.1f} min"),
        ("Week-1 retention", f"{avg.loc[1].weighted_retention_pct:.1f}%"),
        ("Stickiness (Nov)", f"{mau.iloc[-1].stickiness_pct:.1f}%"),
    ]
    tiles = "".join(f'<div class="tile"><div class="v">{v}</div><div class="k">{k}</div></div>' for k, v in kpis)

    html = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>E-commerce Product Analytics</title>
<style>
 :root {{ --bg:#f9f9f7; --card:#fcfcfb; --ink:#0b0b0b; --muted:#52514e; --line:#e1e0d9; }}
 body {{ margin:0; background:var(--bg); color:var(--ink); font-family:system-ui,-apple-system,sans-serif; }}
 header {{ padding:20px 16px 4px; max-width:1300px; margin:auto; }}
 h1 {{ font-size:22px; margin:0 0 4px; }} .sub {{ color:var(--muted); font-size:13px; }}
 .tiles {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(150px,1fr)); gap:10px; max-width:1300px; margin:12px auto; padding:0 16px; }}
 .tile {{ background:var(--card); border:1px solid var(--line); border-radius:8px; padding:10px 12px; }}
 .tile .v {{ font-size:22px; font-weight:650; }} .tile .k {{ font-size:12px; color:var(--muted); }}
 .grid {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(480px,1fr)); gap:12px; max-width:1300px; margin:auto; padding:0 16px 24px; }}
 .card {{ background:var(--card); border:1px solid var(--line); border-radius:8px; padding:6px; min-width:0; }}
 footer {{ max-width:1300px; margin:auto; padding:0 16px 28px; font-size:12px; color:var(--muted); }}
 @media (max-width:560px) {{ .grid {{ grid-template-columns:1fr; }} }}
</style>
<script>{get_plotlyjs()}</script></head>
<body>
<header><h1>E-commerce product analytics: Oct-Nov 2019</h1>
<div class="sub">REES46 multi-category store &middot; {ov.total_users:,.0f} users &middot; all numbers computed in DuckDB SQL (see METRICS.md)</div></header>
<div class="tiles">{tiles}</div>
<div class="grid">
 <div class="card">{panel_html(f1, "p1")}</div>
 <div class="card">{panel_html(f2, "p2")}</div>
 <div class="card">{panel_html(f3, "p3")}</div>
 <div class="card">{panel_html(f4, "p4")}</div>
</div>
<footer>Notes: new users = first seen on/after Oct 8 (Oct 1-7 = burn-in). Activation = purchase within 7 days of first event; users first seen Nov 24-30 excluded.
Nov 15 has no purchase events (tracking gap) and Nov 14-17 is a promo burst. Session funnel excludes Nov 15. Hover any mark for exact values.</footer>
<script>
 // make sure every chart re-measures its card once the CSS grid has been laid out
 function fit() {{ document.querySelectorAll('.js-plotly-plot').forEach(function(d) {{ Plotly.Plots.resize(d); }}); }}
 window.addEventListener('load', function() {{ fit(); setTimeout(fit, 300); }});
 window.addEventListener('resize', fit);
</script>
</body></html>"""
    open(D + "dashboard.html", "w").write(html)
    print("-> dashboard/dashboard.html")


def main():
    export_csvs()
    build_html()


if __name__ == "__main__":
    main()
