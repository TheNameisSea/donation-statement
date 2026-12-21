-- Demo 2 (UNSAFE): check-then-insert with a plain read. Run in two sessions at once.
-- Each sees 0 allocated and adds 2,000,000 to the 3,000,000 outflow 9002.
START TRANSACTION;
SELECT IFNULL(SUM(amount), 0) INTO @s FROM outflow_allocation WHERE txn_id = 9002;
DO SLEEP(2);
INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id)
SELECT 9002, 'OPERATING_COST', 2000000, 9002 FROM DUAL WHERE @s + 2000000 <= 3000000;
COMMIT;
