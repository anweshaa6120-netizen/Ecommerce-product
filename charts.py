"""
charts.py - draws PNG charts (matplotlib) from the CSV tables that the SQL produced.
Each stepN() function is called by run.py right after sql/0N_*.sql. No analysis happens here.
"""
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap

T = "outputs/tables/"
C = "outputs/charts/"

# Palette (validated reference palette): series colours in fixed order + blue sequential ramp
BLUE, ORANGE, AQUA, RED = "#2a78d6", "#eb6834", "#1baf7a", "#e34948"
INK, MUTED, GRID = "#0b0b0b", "#52514e", "#e1e0d9"
SEQ = LinearSegmentedColormap.from_list("seq", ["#cde2fb", "#86b6ef", "#2a78d6", "#184f95", "#0d366b"])

plt.rcParams.update({
    "figure.facecolor": "#fcfcfb", "axes.facecolor": "#fcfcfb", "savefig.facecolor": "#fcfcfb",
    "axes.edgecolor": "#c3c2b7", "axes.labelcolor": MUTED, "xtick.color": MUTED, "ytick.color": MUTED,
    "text.color": INK, "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.6,
    "axes.spines.top": False, "axes.spines.right": False, "font.size": 10,
    "axes.titlesize": 12, "axes.titleweight": "bold", "axes.titlelocation": "left",
})


def save(fig, name):
    fig.tight_layout()
    fig.savefig(C + name, dpi=150)
    plt.close(fig)
    print(f"-> outputs/charts/{name}")


def seg_bars(ax, s, dim, col, color, label):
    """Categories -> horizontal bars sorted by value; ordered axes (price/weekday/hour) -> vertical bars in natural order."""
    s = s.copy(); s["segment"] = s.segment.astype(str)
    if dim == "top_category":
        s = s.sort_values(col)
        ax.barh(s.segment, s[col], color=color, height=0.6); ax.set_xlabel(label); ax.grid(axis="y", visible=False)
    else:
        ax.bar(s.segment, s[col], color=color, width=0.6); ax.set_ylabel(label); ax.grid(axis="x", visible=False)
        if dim == "hour_utc":
            ax.set_xticks(range(0, 24, 2)); ax.set_xticklabels([f"{h:02d}" for h in range(0, 24, 2)])


# ------------------------------------------------------------------ step 2
def step2():
    d = pd.read_csv(T + "05_dq_daily_events.csv", parse_dates=["event_date"])
    fig, ax = plt.subplots(figsize=(11, 4.8))
    ax.plot(d.event_date, d.views / 1e6, color=BLUE, lw=2, label="view")
    ax.plot(d.event_date, d.carts / 1e6, color=ORANGE, lw=2, label="cart")
    ax.plot(d.event_date, d.purchases / 1e6, color=AQUA, lw=2, label="purchase")
    ax.set_yscale("log")                       # views are ~50x purchases, log scale shows all three
    ax.set_ylabel("events per day (millions, log scale)")
    for _, r in d[d.is_spike].iterrows():       # mark spike days
        ax.axvline(r.event_date, color=RED, alpha=0.18, lw=6)
    ax.annotate("Spike days (>2x median)\nNov 15-17", xy=(pd.Timestamp("2019-11-15"), 3), xytext=(pd.Timestamp("2019-10-26"), 4.5),
                color=RED, arrowprops=dict(arrowstyle="-", color=RED))
    ax.annotate("0 purchases logged\non Nov 15", xy=(pd.Timestamp("2019-11-15"), 0.0123), xytext=(pd.Timestamp("2019-11-19"), 0.0125),
                color=MUTED, arrowprops=dict(arrowstyle="-", color=MUTED))
    ax.set_title("Daily events by type, Oct-Nov 2019")
    ax.legend(frameon=False, ncol=3, loc="upper left")
    save(fig, "02_daily_events_by_type.png")

    write_dq_md()


def write_dq_md():
    """Writes outputs/01_data_quality.md. Every number is read from the tables in outputs/tables."""
    ov = pd.read_csv(T + "01_dq_overview.csv").iloc[0]
    nulls = pd.read_csv(T + "02_dq_null_pct.csv")
    oth = pd.read_csv(T + "03_dq_other_checks.csv").iloc[0]
    bt = pd.read_csv(T + "04_dq_events_by_type.csv")
    sp = pd.read_csv(T + "06_dq_spike_days.csv")
    lowp = pd.read_csv(T + "08_dq_low_purchase_days.csv")
    ld = pd.read_csv(T + "00_load_counts.csv").iloc[0]
    daily = pd.read_csv(T + "05_dq_daily_events.csv")
    med = int(daily.median_daily_events.iloc[0])

    L = ["# 01 - Data quality", "",
         "## Size",
         f"- Rows loaded: {int(ld.rows_before_dedup):,}; exact duplicates removed: {int(ld.duplicates_removed):,} ({ld.pct_removed}%); rows kept: {int(ld.rows_after_dedup):,}",
         f"- Events: {int(ov.total_events):,} | Users: {int(ov.total_users):,} | Sessions: {int(ov.total_sessions):,} | Products: {int(ov.total_products):,}",
         f"- Date range (UTC): {ov.first_event} to {ov.last_event}", "",
         "## Missing values (after dedup; 'unknown' = was NULL)",
         "| column | missing rows | % missing |", "|---|---|---|"]
    for _, r in nulls.iterrows():
        L.append(f"| {r.column_name} | {int(r.missing_rows):,} | {r.pct_missing}% |")
    L += ["", "## Events by type", "| type | events | % of events | users | sessions |", "|---|---|---|---|---|"]
    for _, r in bt.iterrows():
        L.append(f"| {r.event_type} | {int(r.events):,} | {r.pct_of_events}% | {int(r.users):,} | {int(r.sessions):,} |")
    L += ["", "## Other checks",
          f"- Rows with price <= 0: {int(oth.rows_price_zero_or_negative):,} ({oth.pct_price_zero_or_negative}%)",
          f"- Rows with NULL user_session: {int(oth.rows_null_session)}", "",
          f"## Spike days (total events > 2 x median daily events of {med:,})"]
    if len(sp):
        L += ["| date | events | x median |", "|---|---|---|"]
        L += [f"| {r.event_date} | {int(r.total_events):,} | {r.ratio_to_median} |" for _, r in sp.iterrows()]
    else:
        L.append("None.")
    L += ["", "## Purchase-tracking gaps (purchases < 0.5 x median daily purchases)"]
    if len(lowp):
        L += ["| date | purchases | x median |", "|---|---|---|"]
        L += [f"| {r.event_date} | {int(r.purchases):,} | {r.ratio_to_median} |" for _, r in lowp.iterrows()]
    L += ["", "## What this means for the analysis",
          "- Nov 15-17 are 4x a normal day and look like a site-wide promotion: users and events per user both jump. "
          "They are real behaviour, so they are KEPT, but cohorts/trends touching them are read with care.",
          "- Nov 15 has ZERO purchase events while views and carts are normal: a purchase-tracking outage. "
          "Anyone active only on Nov 15 cannot show a purchase, so activation and purchase metrics are slightly understated for that period. "
          "Step 4 includes a sensitivity check that drops users first seen Nov 14-17.",
          "- category_code and brand are often missing, so category cuts use an explicit 'unknown' bucket.",
          "- Price <= 0 rows are kept in the funnel but excluded from price-band cuts.", "",
          "![daily events](charts/02_daily_events_by_type.png)"]
    open("outputs/01_data_quality.md", "w").write("\n".join(L) + "\n")
    print("-> outputs/01_data_quality.md")


# ------------------------------------------------------------------ step 3
def step3():
    f = pd.read_csv(T + "10_funnel_overall.csv").set_index("level")
    seg = pd.read_csv(T + "12_funnel_by_segment.csv")

    # (a) overall funnel, session vs user level, as % of viewers
    fig, axes = plt.subplots(1, 2, figsize=(11, 4.2), sharey=True)
    for ax, lvl in zip(axes, ["session", "user"]):
        r = f.loc[lvl]
        vals = [r.viewed, r.carted, r.purchased]
        bars = ax.bar(["view", "cart", "purchase"], [100 * v / vals[0] for v in vals], color=[BLUE, ORANGE, AQUA], width=0.55)
        for b, v in zip(bars, vals):
            ax.text(b.get_x() + b.get_width() / 2, b.get_height() + 2, f"{v/1e6:.2f}M\n({100*v/vals[0]:.1f}%)", ha="center", fontsize=9)
        ax.set_title(f"{lvl.capitalize()}-level funnel")
        ax.set_ylim(0, 120)
        ax.grid(axis="x", visible=False)
    axes[0].set_ylabel("% of viewers")
    save(fig, "03_funnel_overall.png")

    # (b) conversion view->purchase by segment (4 small panels)
    fig, axes = plt.subplots(2, 2, figsize=(12, 7.5))
    for ax, dim, title in zip(axes.flat, ["top_category", "price_band", "weekday", "hour_utc"],
                              ["Top-10 categories", "Price band", "Weekday of session start", "Hour of session start (UTC)"]):
        seg_bars(ax, seg[seg.dimension == dim], dim, "view_to_cart_pct", BLUE, "view -> cart %")
        ax.set_title(title)
    save(fig, "03_funnel_view_to_cart_by_segment.png")

    fig, axes = plt.subplots(2, 2, figsize=(12, 7.5))
    for ax, dim, title in zip(axes.flat, ["top_category", "price_band", "weekday", "hour_utc"],
                              ["Top-10 categories", "Price band", "Weekday of session start", "Hour of session start (UTC)"]):
        seg_bars(ax, seg[seg.dimension == dim], dim, "cart_abandonment_pct", ORANGE, "cart abandonment %")
        ax.set_title(title)
    save(fig, "03_cart_abandonment_by_segment.png")


# ------------------------------------------------------------------ step 4
def step4():
    w = pd.read_csv(T + "22_activation_by_week.csv")
    c = pd.read_csv(T + "23_activation_by_first_category.csv").sort_values("activation_rate_pct")
    ov = pd.read_csv(T + "21_activation_overall.csv").iloc[0]
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.6))
    ax = axes[0]
    labels = [f"{d[5:]}\n({n}d)" for d, n in zip(w.week_start, w.days_included)]
    bars = ax.bar(labels, w.activation_rate_pct, color=BLUE, width=0.6)
    for b, v in zip(bars, w.activation_rate_pct):
        ax.text(b.get_x() + b.get_width() / 2, v + 0.2, f"{v:.1f}%", ha="center", fontsize=9)
    ax.axhline(ov.activation_rate_pct, color=MUTED, ls="--", lw=1)
    ax.text(-0.4, ov.activation_rate_pct + 0.25, f"overall {ov.activation_rate_pct:.2f}%", color=MUTED, fontsize=9)
    ax.set_title("7-day activation by first-seen week")
    ax.set_xlabel("week starting (Mon), days included")
    ax.set_ylabel("activation rate %")
    ax.grid(axis="x", visible=False)
    ax = axes[1]
    ax.barh(c.first_view_category, c.activation_rate_pct, color=BLUE, height=0.6)
    for y, v in enumerate(c.activation_rate_pct):
        ax.text(v + 0.15, y, f"{v:.1f}%", va="center", fontsize=9)
    ax.set_title("Activation by category of first product viewed")
    ax.set_xlabel("activation rate %")
    ax.grid(axis="y", visible=False)
    save(fig, "04_activation.png")


# ------------------------------------------------------------------ step 5
def step5():
    d = pd.read_csv(T + "30_dau.csv", parse_dates=["event_date"])
    w = pd.read_csv(T + "31_wau.csv", parse_dates=["week_start"])
    fig, axes = plt.subplots(1, 3, figsize=(15, 4.4))
    ax = axes[0]
    ax.plot(d.event_date, d.dau / 1e3, color=BLUE, lw=2)
    ax.axvspan(pd.Timestamp("2019-11-14"), pd.Timestamp("2019-11-17"), color=RED, alpha=0.12)
    ax.set_title("Daily active users")
    ax.set_ylabel("DAU (thousands)")
    ax.tick_params(axis="x", rotation=30)
    ax = axes[1]
    full = w[w.days_in_data >= 7]          # draw only full weeks as solid, partial weeks as hollow markers
    ax.plot(w.week_start, w.wau / 1e3, color=BLUE, lw=2, marker="o", ms=5)
    ax.plot(w[w.days_in_data < 7].week_start, w[w.days_in_data < 7].wau / 1e3, ls="none", marker="o", ms=7, mfc="#fcfcfb", mec=BLUE)
    ax.set_title("Weekly active users (hollow = partial week)")
    ax.set_ylabel("WAU (thousands)")
    ax.tick_params(axis="x", rotation=30)
    ax = axes[2]
    ax.plot(w.week_start, w.sessions_per_active_user, color=ORANGE, lw=2, marker="o", ms=5, label="sessions per active user")
    ax.plot(w.week_start, w.events_per_session, color=AQUA, lw=2, marker="o", ms=5, label="events per session")
    ax.set_title("Depth per week")
    ax.set_ylim(0, 7)
    ax.legend(frameon=False, loc="upper left")
    ax.tick_params(axis="x", rotation=30)
    save(fig, "05_engagement.png")


# ------------------------------------------------------------------ step 6
def heatmap(ax, pivot, title, xlabel, ylabel_fmt, vmax):
    """Draw a cohort heatmap. NaN cells (masked: beyond Nov 30) are drawn as grey hatched boxes."""
    import numpy as np
    data = pivot.values.astype(float)
    ax.imshow(np.where(np.isnan(data), 0, np.nan), cmap="Greys", vmin=0, vmax=3, aspect="auto")   # grey base for masked
    im = ax.imshow(np.ma.masked_invalid(data), cmap=SEQ, vmin=0, vmax=vmax, aspect="auto")
    for i in range(data.shape[0]):
        for j in range(data.shape[1]):
            v = data[i, j]
            if np.isnan(v):
                ax.add_patch(plt.Rectangle((j - .5, i - .5), 1, 1, fill=False, hatch="///", edgecolor="#c3c2b7", lw=0))
            else:
                ax.text(j, i, f"{v:.0f}" if v >= 10 else f"{v:.1f}", ha="center", va="center", fontsize=9,
                        color="white" if v > vmax * 0.55 else INK)
    ax.set_xticks(range(data.shape[1])); ax.set_xticklabels(pivot.columns)
    ax.set_yticks(range(data.shape[0])); ax.set_yticklabels([ylabel_fmt(i) for i in pivot.index])
    ax.set_title(title); ax.set_xlabel(xlabel)
    ax.grid(False)
    for sp in ax.spines.values():
        sp.set_visible(False)
    return im


def step6():
    r = pd.read_csv(T + "40_cohort_retention.csv")
    p1 = r.pivot(index="cohort_week", columns="week_n", values="retention_pct")
    size = r.drop_duplicates("cohort_week").set_index("cohort_week").cohort_users
    fig, ax = plt.subplots(figsize=(9.5, 5))
    im = heatmap(ax, p1, "Weekly retention of new users (% of cohort active in week N)", "weeks since first seen (week 0 = first-seen week)",
                 lambda w: f"{w[5:]}  (n={size[w]/1e3:.0f}k)", 40)
    ax.text(0.0, -0.17, "Hatched = no data yet (after Nov 30). Week Nov 25 has 6 days only. Colour scale capped at 40% so weeks 1-7 stay readable.",
            transform=ax.transAxes, fontsize=8, color=MUTED)
    save(fig, "06_cohort_retention_heatmap.png")

    q = pd.read_csv(T + "43_purchase_retention.csv")
    p2 = q.pivot(index="first_purchase_week", columns="week_n", values="repurchase_pct")
    sz = q.drop_duplicates("first_purchase_week").set_index("first_purchase_week").first_time_buyers
    fig, ax = plt.subplots(figsize=(9.5, 5))
    heatmap(ax, p2, "Repeat purchase: % of first-time buyers buying again in week N", "weeks after first-purchase week",
            lambda w: f"{w[5:]}  (n={sz[w]/1e3:.0f}k)", 16)
    ax.text(0.0, -0.17, "Hatched = no data yet. Nov 15 has no purchase events (tracking gap), so Nov 11-week cells are understated.",
            transform=ax.transAxes, fontsize=8, color=MUTED)
    save(fig, "06_purchase_retention_heatmap.png")
