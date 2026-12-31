#!/usr/bin/env bash
# db/perf/run_all.sh : reproduce every number in docs/design/performance.md (task A6).
#
# Run from the repo root in Git Bash on a FRESH normal build (db/build.sql), against a server you can throw away:
#   MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/run_all.sh
# ARGS are the connection options of the Python tools (--host --port --user --password).
# Takes about 20 minutes: bulk load ~2 min, then one benchmark per step.
#
# Steps (each benchmark is saved in db/perf/results/<label>.json and results/<label>/Q*.txt):
#   before            original views/procedures, only PK/UNIQUE/FK indexes, audit_log without p2024,
#                     report table not partitioned
#   step1-a3-indexes  + the four A3 indexes as first designed
#   step2-covering    + idx_bank_transaction_account_occurred widened to a covering index
#   step3-views       + v_public_statement / v_outflow_status rewritten with LATERAL (no whole-table aggregates),
#                     v_campaign_balance gains a donations column for the home page
#   step4-queries     + sargable year ranges, aggregate-before-join (sp_rankings), detector rewrite,
#                     sp_flex_lookup + idx_party_display_name
#   step5-partitions  + audit_log p2024 and report_daily_campaign partitioned by year (= the final state of the repo)
set -euo pipefail
MYSQL=${MYSQL:-mysql -u root}
PY=${PY:-python}
ARGS=${ARGS:-}
DB="$MYSQL donation_statement"
P=db/perf
bench() { $PY -W ignore $P/run_bench.py $ARGS --label "$1"; }

echo "== bulk data"
$PY -W ignore $P/bulk_data.py $ARGS

echo "== back to the original state"
for f in v_public_statement v_outflow_status v_campaign_balance sp_rankings sp_report_totals sp_detect_flags; do
  $DB < $P/original/$f.sql
done
$DB -e "DROP PROCEDURE IF EXISTS sp_flex_lookup;
        ALTER TABLE report_daily_campaign REMOVE PARTITIONING;
        ALTER TABLE audit_log REORGANIZE PARTITION p2024, p2025 INTO (PARTITION p2025 VALUES LESS THAN (2026));"
$DB < $P/indexes_baseline.sql > /dev/null
bench before
$PY -W ignore $P/write_cost.py $ARGS --label before

echo "== step 1: the A3 indexes as first designed"
$DB -e "CREATE INDEX idx_bank_transaction_account_occurred ON bank_transaction (account_id, occurred_at);
        CREATE INDEX idx_kyc_request_person_submitted ON kyc_request (person_party_id, submitted_at);
        DROP INDEX fk_kyc_request_person ON kyc_request;
        CREATE INDEX idx_audit_log_table_row ON audit_log (table_name, row_pk);
        CREATE INDEX idx_campaign_status ON campaign (status, collect_end);
        ANALYZE TABLE bank_transaction, kyc_request, audit_log, campaign;" > /dev/null
bench step1-a3-indexes

echo "== step 2: covering index for statements and balances"
$DB -e "DROP INDEX idx_bank_transaction_account_occurred ON bank_transaction;
        CREATE INDEX idx_bank_transaction_account_occurred
            ON bank_transaction (account_id, occurred_at, txn_id, direction, txn_type, amount);
        ANALYZE TABLE bank_transaction;" > /dev/null
bench step2-covering

echo "== step 3: views without whole-table aggregates"
$DB < db/views/v_public_statement.sql
$DB < db/views/v_outflow_status.sql
$DB < db/views/v_campaign_balance.sql
bench step3-views

echo "== step 4: query rewrites and the name lookup"
for f in sp_rankings sp_report_totals sp_detect_flags sp_flex_lookup; do $DB < db/procedures/$f.sql; done
$DB -e "CREATE INDEX idx_party_display_name ON party (display_name); ANALYZE TABLE party;" > /dev/null
bench step4-queries

echo "== step 5: one partition per year"
$DB -e "ALTER TABLE audit_log REORGANIZE PARTITION p2025 INTO
            (PARTITION p2024 VALUES LESS THAN (2025), PARTITION p2025 VALUES LESS THAN (2026));
        ALTER TABLE report_daily_campaign PARTITION BY RANGE (YEAR(day)) (
            PARTITION p2024 VALUES LESS THAN (2025), PARTITION p2025 VALUES LESS THAN (2026),
            PARTITION p2026 VALUES LESS THAN (2027), PARTITION p2027 VALUES LESS THAN (2028),
            PARTITION pmax VALUES LESS THAN MAXVALUE);
        ANALYZE TABLE audit_log, report_daily_campaign;" > /dev/null
bench step5-partitions
$PY -W ignore $P/write_cost.py $ARGS --label final

$PY $P/summarize.py
