-- Demo 1, session B: the bank's retry, 0.5 s later. Waits for A, then fails with 1062.
DO SLEEP(0.5);
INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type)
VALUES (9001, 'DUP-1', 'IN', 100000, NOW(), 'ANONYMOUS_IN');
