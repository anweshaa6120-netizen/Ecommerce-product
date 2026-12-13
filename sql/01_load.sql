-- =====================================================================================
-- 01_load.sql  -  Raw CSVs  ->  one clean Parquet file (data/events.parquet)
-- =====================================================================================

-- WHAT: read both monthly CSVs with explicit column types and store them as Parquet.
-- WHY : the CSVs are ~14.7 GB. Parquet is columnar + compressed, so every later query
--       reads only the columns it needs and is many times faster. event_time is kept as text
--       here (it looks like '2019-10-01 00:00:00 UTC') and cast to TIMESTAMP in the next step.
COPY (
    SELECT *
    FROM read_csv(
        ['{{RAW_DIR}}/2019-Oct.csv', '{{RAW_DIR}}/2019-Nov.csv'],
        header = true,
        columns = {
            'event_time':    'VARCHAR',
            'event_type':    'VARCHAR',
            'product_id':    'BIGINT',
            'category_id':   'BIGINT',
            'category_code': 'VARCHAR',
            'brand':         'VARCHAR',
            'price':         'DOUBLE',
            'user_id':       'BIGINT',
            'user_session':  'VARCHAR'
        }
    )
) TO 'data/events_raw.parquet' (FORMAT parquet, COMPRESSION zstd);

-- WHAT: row count BEFORE dedup.   WHY: so we can report exactly how many rows dedup removes.
CREATE OR REPLACE TABLE load_counts AS
SELECT count(*) AS rows_before_dedup
FROM read_parquet('data/events_raw.parquet');

-- WHAT: build the clean table: drop exact duplicate rows, cast event_time to TIMESTAMP,
--       label missing category_code / brand as 'unknown', derive top_category.
-- WHY : - SELECT DISTINCT removes rows identical in every column (logging duplicates would
--         otherwise inflate event counts).
--       - ' UTC' is stripped so the text casts cleanly; all times stay in UTC.
--       - 'unknown' (instead of NULL) means GROUP BY keeps those rows as their own segment.
--       - top_category = text before the first '.' in category_code (electronics.smartphone -> electronics).
--         split_part(x, '.', 1) returns the whole string if there is no dot, which is what we want.
COPY (
    SELECT DISTINCT
        CAST(replace(event_time, ' UTC', '') AS TIMESTAMP)       AS event_time,
        event_type,
        product_id,
        category_id,
        coalesce(category_code, 'unknown')                       AS category_code,
        coalesce(brand, 'unknown')                               AS brand,
        price,
        user_id,
        user_session,
        split_part(coalesce(category_code, 'unknown'), '.', 1)   AS top_category
    FROM read_parquet('data/events_raw.parquet')
) TO 'data/events.parquet' (FORMAT parquet, COMPRESSION zstd);

-- WHAT: row count AFTER dedup, and how many rows were removed.
-- WHY : required sanity check on the load step.
-- @export: 00_load_counts
SELECT
    b.rows_before_dedup,
    a.rows_after_dedup,
    b.rows_before_dedup - a.rows_after_dedup                                         AS duplicates_removed,
    round(100.0 * (b.rows_before_dedup - a.rows_after_dedup) / b.rows_before_dedup, 2) AS pct_removed
FROM load_counts b,
     (SELECT count(*) AS rows_after_dedup FROM read_parquet('data/events.parquet')) a;
