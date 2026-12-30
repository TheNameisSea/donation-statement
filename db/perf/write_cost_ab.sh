#!/usr/bin/env bash
# db/perf/write_cost_ab.sh : write cost of the covering index, measured A/B/A/B (task A6).
# A single before/after pair is useless on a laptop whose speed drifts, so this drops and re-creates the only index
# A6 adds to bank_transaction three times, timing 10,000 inserts (rolled back) each time, a minute or two apart.
#   MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/write_cost_ab.sh
set -euo pipefail
MYSQL=${MYSQL:-mysql -u root}; PY=${PY:-python}; ARGS=${ARGS:-}
DB="$MYSQL donation_statement"
for round in 1 2 3; do
  $DB -e "DROP INDEX idx_bank_transaction_account_occurred ON bank_transaction"
  $PY -W ignore db/perf/write_cost.py $ARGS --label "ab-without-$round"
  $DB -e "CREATE INDEX idx_bank_transaction_account_occurred
          ON bank_transaction (account_id, occurred_at, txn_id, direction, txn_type, amount)"
  $PY -W ignore db/perf/write_cost.py $ARGS --label "ab-with-$round"
done
