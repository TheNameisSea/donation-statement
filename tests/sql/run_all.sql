-- tests/sql/run_all.sql : run after a fresh db/build.sql, from the repo root:
--   mysql -u root -p donation_statement < tests/sql/run_all.sql
-- Any line starting with FAIL means the PR is not ready.
SET NAMES utf8mb4;
SET time_zone = '+07:00';
SOURCE tests/sql/00_helpers.sql;
SOURCE tests/sql/test_constraints.sql;
SOURCE tests/sql/test_seed.sql;
SOURCE tests/sql/test_sample_money.sql;
SOURCE tests/sql/test_flags.sql;          -- A5: needs the seed state, so before tests that add data
SOURCE tests/sql/test_performance.sql;    -- A6
-- [B] SOURCE tests/sql/test_procedures.sql; test_triggers.sql; ...
SOURCE tests/sql/test_procedures.sql;
SOURCE tests/sql/test_triggers.sql;
SOURCE tests/sql/test_views_analytics.sql;
SOURCE tests/sql/test_web_management.sql;   -- S2: D-042 review, visibility view
