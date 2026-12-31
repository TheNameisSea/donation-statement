#!/usr/bin/env bash
# db/perf/paired.sh : the headline before/after numbers of docs/design/performance.md (task A6).
#
# Timings on a laptop drift by 20-40 % over a 20-minute run (CPU boost, background work), so run_all.sh is used to
# attribute each gain to a step (rows read and plans are exact), and this script measures the original and the final
# state back to back, a few minutes apart. Run after run_all.sh, which leaves the database in the final state:
#   MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/paired.sh
set -euo pipefail
MYSQL=${MYSQL:-mysql -u root}
PY=${PY:-python}
ARGS=${ARGS:-}
DB="$MYSQL donation_statement"
P=db/perf

echo "== original state"
for f in v_public_statement v_outflow_status v_campaign_balance sp_rankings sp_report_totals sp_detect_flags; do
  $DB < $P/original/$f.sql
done
$DB -e "DROP PROCEDURE IF EXISTS sp_flex_lookup;
        ALTER TABLE report_daily_campaign REMOVE PARTITIONING;
        ALTER TABLE audit_log REORGANIZE PARTITION p2024, p2025 INTO (PARTITION p2025 VALUES LESS THAN (2026));"
$DB < $P/indexes_baseline.sql > /dev/null
$PY -W ignore $P/run_bench.py $ARGS --label paired-before
$PY -W ignore $P/write_cost.py $ARGS --label paired-before

echo "== final state"
$DB < db/schema/02_indexes.sql
$DB -e "DROP INDEX fk_kyc_request_person ON kyc_request;
        ALTER TABLE audit_log REORGANIZE PARTITION p2025 INTO
            (PARTITION p2024 VALUES LESS THAN (2025), PARTITION p2025 VALUES LESS THAN (2026));
        ALTER TABLE report_daily_campaign PARTITION BY RANGE (YEAR(day)) (
            PARTITION p2024 VALUES LESS THAN (2025), PARTITION p2025 VALUES LESS THAN (2026),
            PARTITION p2026 VALUES LESS THAN (2027), PARTITION p2027 VALUES LESS THAN (2028),
            PARTITION pmax VALUES LESS THAN MAXVALUE);
        ANALYZE TABLE bank_transaction, kyc_request, audit_log, campaign, party, report_daily_campaign;" > /dev/null
for f in db/views/v_public_statement.sql db/views/v_outflow_status.sql db/views/v_campaign_balance.sql \
         db/procedures/sp_rankings.sql db/procedures/sp_report_totals.sql db/procedures/sp_detect_flags.sql \
         db/procedures/sp_flex_lookup.sql; do
  $DB < $f
done
$PY -W ignore $P/run_bench.py $ARGS --label paired-final
$PY -W ignore $P/write_cost.py $ARGS --label paired-final

$PY $P/summarize.py --paired
