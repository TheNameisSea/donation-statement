-- Demo 1, session A: first delivery, holds its transaction for 2 s.
START TRANSACTION;
INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type)
VALUES (9001, 'DUP-1', 'IN', 100000, NOW(), 'ANONYMOUS_IN');
DO SLEEP(2);
COMMIT;
