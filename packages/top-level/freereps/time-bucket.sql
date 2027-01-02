-- shim.time_bucket is the function of plain-postgresql.patch, public.time_bucket
-- the one of TimescaleDB.
CREATE TEMP TABLE cases AS
SELECT w::interval AS width, ts
FROM unnest(ARRAY['5 minutes', '1 hour', '1 day', '1 week', '30 days', '1 month']) AS w,
LATERAL (
    -- Around the origin (2000-01-03), and far before and after it.
    SELECT generate_series('1999-11-01+00'::timestamptz, '2000-03-01+00', '37 minutes 11 seconds')
    UNION ALL
    SELECT generate_series('1969-12-20+00'::timestamptz, '2040-01-01+00', '7 hours 13 minutes 0.123456 seconds')
    UNION ALL
    -- On every boundary of a day, and a microsecond before it.
    SELECT d - o FROM generate_series('1995-01-01+00'::timestamptz, '2030-01-01+00', '1 day') AS d,
        unnest(ARRAY[interval '0', interval '1 microsecond']) AS o
) AS t(ts);

DO $$
DECLARE
    zone text;
    wrong bigint;
BEGIN
    -- The time zone of the session must not matter.
    FOREACH zone IN ARRAY ARRAY['UTC', 'Europe/Berlin', 'America/Los_Angeles'] LOOP
        PERFORM set_config('timezone', zone, false);
        SELECT count(*) INTO wrong FROM cases
        WHERE shim.time_bucket(width, ts) IS DISTINCT FROM public.time_bucket(width, ts);
        ASSERT wrong = 0, format('%s buckets differ in %s', wrong, zone);
    END LOOP;

    ASSERT shim.time_bucket('1 week', '2000-01-02 23:59+00') = '1999-12-27+00';
    ASSERT shim.time_bucket('1 week', '2000-01-03 00:00+00') = '2000-01-03+00';
    ASSERT shim.time_bucket('1 week', '2027-01-03 12:00+00') = '2026-12-28+00';
    ASSERT shim.time_bucket('1 month', '1999-12-31 23:59+00') = '1999-12-01+00';
    ASSERT shim.time_bucket('1 month', '2028-02-29 12:00+00') = '2028-02-01+00';
    ASSERT shim.time_bucket(NULL, now()) IS NULL;
    ASSERT shim.time_bucket('1 day', NULL) IS NULL;

    -- Unsupported widths have to fail instead of returning something else.
    BEGIN
        PERFORM shim.time_bucket('3 months', now());
        ASSERT false, 'a bucket of 3 months was accepted';
    EXCEPTION WHEN feature_not_supported THEN
    END;
END $$;

SELECT width::text, count(*) AS equal FROM cases GROUP BY width::text;
