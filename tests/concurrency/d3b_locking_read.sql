-- Demo 3b (SAFE): same, but the checked sum is a locking read, which always sees the latest committed rows.
START TRANSACTION;
SELECT COUNT(*) INTO @n FROM campaign;
SELECT account_id FROM monitored_bank_account WHERE account_id = 9001 FOR UPDATE;
SELECT IFNULL(SUM(amount), 0) INTO @s FROM outflow_allocation WHERE txn_id = 9002 FOR UPDATE;
DO SLEEP(2);
INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id)
SELECT 9002, 'OPERATING_COST', 2000000, 9002 FROM DUAL WHERE @s + 2000000 <= 3000000;
COMMIT;
