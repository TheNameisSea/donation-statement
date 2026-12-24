-- db/seed/04_detect_flags.sql : first red-flag run on the sample data (task A5).
-- The hourly event ev_detect_flags does the same from then on. Dates in the sample data are relative to the build day,
-- so the same flags appear whenever the database is rebuilt (expected list: docs/design/red-flags.md §3).
-- Re-runnable: a second run raises nothing new.
SET time_zone = '+07:00';
CALL sp_detect_flags();
