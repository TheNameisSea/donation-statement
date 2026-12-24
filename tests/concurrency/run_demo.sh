#!/usr/bin/env bash
# tests/concurrency/run_demo.sh : two-session concurrency demos (docs/design/concurrency.md §5).
# DESTROYS and rebuilds the donation_statement database. Run from the repo root in Git Bash:
#   MYSQL="mysql -u root -p<password>" bash tests/concurrency/run_demo.sh
set -u
MYSQL=${MYSQL:-mysql -u root}
D=tests/concurrency
q() { $MYSQL -N donation_statement -e "$1"; }
both() { $MYSQL donation_statement < "$1" 2>&1 | sed 's/^/  [A] /' & $MYSQL donation_statement < "$2" 2>&1 | sed 's/^/  [B] /'; wait; }

$MYSQL < db/build.sql && $MYSQL donation_statement < $D/fixtures.sql || exit 1

echo "Demo 1  duplicate webhook delivered twice at once (C-01)"
start=$(date +%s%N); both $D/d1_duplicate_webhook_a.sql $D/d1_duplicate_webhook_b.sql
echo "  took $(( ($(date +%s%N) - start) / 1000000 )) ms; rows stored: $(q "SELECT COUNT(*) FROM bank_transaction WHERE bank_txn_id='DUP-1'") (expected 1)"

for demo in d2_allocation_no_lock d2b_allocation_money_lock d3_read_before_lock d3b_locking_read; do
  q "DELETE FROM outflow_allocation"
  both $D/$demo.sql $D/$demo.sql >/dev/null
  echo "Demo ${demo#d}: allocated $(q "SELECT IFNULL(SUM(amount),0) FROM outflow_allocation WHERE txn_id=9002") of 3000000 (C-04)"
done

echo "Demo 4  two accounts locked in opposite order (C-03)"
both $D/d4_lock_order_a.sql $D/d4_lock_order_b_opposite.sql
echo "Demo 4b same order"
both $D/d4_lock_order_a.sql $D/d4_lock_order_a.sql; echo "  (no error = both committed)"

echo "Demo 5  red-flag run starts while the previous one is still going (C-16)"
both $D/d5_flag_run_a.sql $D/d5_flag_run_b.sql
echo "  open flags: $(q "SELECT COUNT(*) FROM flag WHERE status='OPEN'") (unchanged); a run after A finished raises: $(q "SET time_zone='+07:00'; CALL sp_detect_flags()") (expected 0)"
