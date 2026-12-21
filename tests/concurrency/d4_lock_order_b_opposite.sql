-- Demo 4 (UNSAFE), session B: opposite order (9002, then 9001) -> deadlock 1213 (rule L3).
START TRANSACTION;
SELECT account_id INTO @x FROM monitored_bank_account WHERE account_id = 9002 FOR UPDATE;
DO SLEEP(1);
SELECT account_id INTO @x FROM monitored_bank_account WHERE account_id = 9001 FOR UPDATE;
COMMIT;
