# 01 - Data quality

## Size
- Rows loaded: 109,950,743; exact duplicates removed: 130,739 (0.12%); rows kept: 109,820,004
- Events: 109,820,004 | Users: 5,316,649 | Sessions: 23,016,650 | Products: 206,876
- Date range (UTC): 2019-10-01 to 2019-11-30 23:59:59

## Missing values (after dedup; 'unknown' = was NULL)
| column | missing rows | % missing |
|---|---|---|
| event_time | 0 | 0.0% |
| user_session | 12 | 0.0% |
| user_id | 0 | 0.0% |
| price | 0 | 0.0% |
| category_id | 0 | 0.0% |
| product_id | 0 | 0.0% |
| brand | 15,321,303 | 13.951% |
| event_type | 0 | 0.0% |
| category_code | 35,383,685 | 32.22% |

## Events by type
| type | events | % of events | users | sessions |
|---|---|---|---|---|
| view | 104,331,840 | 95.0% | 5,316,128 | 23,005,603 |
| cart | 3,828,461 | 3.49% | 1,054,133 | 2,316,432 |
| purchase | 1,659,703 | 1.51% | 697,470 | 1,402,758 |

## Other checks
- Rows with price <= 0: 256,657 (0.234%)
- Rows with NULL user_session: 12

## Spike days (total events > 2 x median daily events of 1,540,670)
| date | events | x median |
|---|---|---|
| 2019-11-15 | 6,205,340 | 4.03 |
| 2019-11-16 | 6,488,924 | 4.21 |
| 2019-11-17 | 6,379,921 | 4.14 |

## Purchase-tracking gaps (purchases < 0.5 x median daily purchases)
| date | purchases | x median |
|---|---|---|
| 2019-11-15 | 0 | 0.0 |

## What this means for the analysis
- Nov 15-17 are 4x a normal day and look like a site-wide promotion: users and events per user both jump. They are real behaviour, so they are KEPT, but cohorts/trends touching them are read with care.
- Nov 15 has ZERO purchase events while views and carts are normal: a purchase-tracking outage. Anyone active only on Nov 15 cannot show a purchase, so activation and purchase metrics are slightly understated for that period. Step 4 includes a sensitivity check that drops users first seen Nov 14-17.
- category_code and brand are often missing, so category cuts use an explicit 'unknown' bucket.
- Price <= 0 rows are kept in the funnel but excluded from price-band cuts.

![daily events](charts/02_daily_events_by_type.png)
