-- Map rollups (unfiltered geo_cells), same refreshable pattern and cutoff as
-- daily_rollup (see 0002_rollups.sql for why refreshable).
--
-- The raw table is ordered by time, so a map query reads every geohash in
-- its date range: ~20 s for the full-history world map, 8-11 s for a
-- zoomed-in full-history viewport. Measured on full history:
--   geo_cells_daily   ~117M rows, ~480 MB, ordered by cell: a viewport reads
--                     only the cells covering it (Paris 8 s -> 0.08 s,
--                     France 11.5 s -> 1.8 s);
--   geo_coarse_daily  ~10.7M rows, ~84 MB, at the coarse map's precision
--                     (GEOHASH_PREFIX_LENGTH['coarse'] = 3 in changesets/geo.py),
--                     ordered by day: world map 20 s -> 0.35 s.

-- One row per (full-precision geohash, day).
CREATE TABLE IF NOT EXISTS geo_cells_daily
(
    cell       String CODEC(ZSTD(3)),
    day        Date CODEC(Delta, ZSTD(3)),
    changesets UInt32,
    objects    UInt64 CODEC(ZSTD(3))
)
ENGINE = MergeTree
ORDER BY (cell, day);

-- ~3 min. Nearly one group per changeset (full-precision geohash x day), so
-- memory is the constraint: the GROUP BY spills to disk past 1.5 GB, and 2
-- threads (1 for the insert) keep the whole query under the server's 4.5 GiB
-- cap. On the default 4 threads its peak grew from 1.5 to 3.6 GiB between
-- 2026-10-06 and 10-10, and it ran out of memory on 10-11. Measured 10-12
-- with 2 threads: 1.70-2.03 GiB over 3 runs, same duration (182-188 s).
-- (A lower spill threshold with smaller insert blocks ran out of memory.)
--
-- 2026-12-02: spill threshold 1.5 -> 3 GB. Reading changesets FINAL alone
-- takes ~0.86 GiB here, so past 1.5 GB the query never got back under the
-- threshold and spilled on almost every block: ~5,000 files of ~0.7 MB. The
-- final merge opens them all at once, and that merge peaked at 6.3-6.6 GiB,
-- against a ~6.8 GiB cap; it failed on 4 of the 7 days from 11-26 to 12-02.
-- With 3 GB (SELECT alone, full history): 883 files, 2.87 GiB peak, 44 s.
-- Scheduled refreshes since (12-03, 12-04): 2.88 GiB, 825-994 files, ~110 s.
-- Watch the spill count (ExternalAggregationWritePart in query_log): in the
-- thousands means the threshold is too close to the baseline again.
CREATE MATERIALIZED VIEW IF NOT EXISTS geo_cells_daily_refresh
REFRESH EVERY 1 DAY OFFSET 5 HOUR
TO geo_cells_daily
AS SELECT
    geohash AS cell,
    toDate(created_at) AS day,
    count() AS changesets,
    sum(changes_count) AS objects
FROM changesets FINAL
WHERE geohash IS NOT NULL AND created_at < toDateTime(today() - 1)
GROUP BY cell, day
SETTINGS max_bytes_before_external_group_by = 3000000000, max_threads = 2, max_insert_threads = 1;

-- CREATE ... IF NOT EXISTS leaves an existing view as it was: this brings one
-- created before 2026-10-12 to the query above (same query, kept identical).
ALTER TABLE geo_cells_daily_refresh MODIFY QUERY
SELECT
    geohash AS cell,
    toDate(created_at) AS day,
    count() AS changesets,
    sum(changes_count) AS objects
FROM changesets FINAL
WHERE geohash IS NOT NULL AND created_at < toDateTime(today() - 1)
GROUP BY cell, day
SETTINGS max_bytes_before_external_group_by = 3000000000, max_threads = 2, max_insert_threads = 1;

-- One row per (day, 3-character cell), derived from geo_cells_daily right
-- after each of its refreshes.
CREATE TABLE IF NOT EXISTS geo_coarse_daily
(
    day        Date,
    cell       String,
    changesets UInt64,
    objects    UInt64
)
ENGINE = MergeTree
ORDER BY (day, cell);

CREATE MATERIALIZED VIEW IF NOT EXISTS geo_coarse_daily_refresh
REFRESH EVERY 1 DAY OFFSET 5 HOUR DEPENDS ON geo_cells_daily_refresh
TO geo_coarse_daily
AS SELECT
    day,
    substring(cell, 1, 3) AS cell,
    sum(changesets) AS changesets,
    sum(objects) AS objects
FROM geo_cells_daily
GROUP BY day, cell;
