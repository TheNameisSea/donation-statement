-- Demo 4/4b, session A: locks account 9001, then 9002.
START TRANSACTION;
SELECT account_id INTO @x FROM monitored_bank_account WHERE account_id = 9001 FOR UPDATE;
DO SLEEP(1);
SELECT account_id INTO @x FROM monitored_bank_account WHERE account_id = 9002 FOR UPDATE;
COMMIT;
