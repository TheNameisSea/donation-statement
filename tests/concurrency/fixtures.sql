-- tests/concurrency/fixtures.sql : committed fixtures for the two-session demos (same rows as test_constraints.sql).
INSERT INTO party (party_id, party_type, display_name) VALUES
    (9001, 'PERSON', 'Test Admin'), (9002, 'PERSON', 'Test Donor'),
    (9003, 'ORGANIZATION', 'Test Org'), (9004, 'PERSON', 'Spare Person');
INSERT INTO person (party_id, full_name) VALUES (9001, 'Test Admin'), (9002, 'Test Donor'), (9004, 'Spare Person');
INSERT INTO user_account (user_id, person_party_id, email, password_salt, password_hash, role) VALUES
    (9001, 9001, 'admin@test.vn', REPEAT('a', 32), SHA2('x', 256), 'ADMIN'),
    (9002, 9002, 'donor@test.vn', REPEAT('b', 32), SHA2('y', 256), 'USER');
INSERT INTO organization (party_id, legal_name, registration_no, created_by_user_id) VALUES
    (9003, 'Test Org JSC', 'REG-9003', 9002);
INSERT INTO campaign (campaign_id, owner_party_id, title, collect_start, collect_end, disburse_deadline,
                      status, activated_at, created_by_user_id) VALUES
    (9001, 9002, 'Flood relief', '2026-12-01', '2026-12-31', '2027-03-31', 'ACTIVE', '2026-12-01 08:00', 9002),
    (9002, 9003, 'School roofs', '2026-12-01', '2026-12-31', '2027-03-31', 'ACTIVE', '2026-12-01 08:00', 9002),
    (9003, 9002, 'Empty draft',  '2027-01-01', '2027-01-31', '2027-02-28', 'DRAFT', NULL, 9002);
INSERT INTO monitored_bank_account (account_id, campaign_id, bank_bin, account_number, holder_name) VALUES
    (9001, 9001, '970422', '0001112223', 'TEST DONOR'),
    (9002, 9002, '970436', '0004445556', 'TEST ORG JSC');
INSERT INTO project (project_id, campaign_id, name, original_budget) VALUES (9001, 9001, 'Rice', 50000000);
INSERT INTO payment_intent (intent_id, ref_code, campaign_id, donor_user_id, expected_amount, created_at, expires_at) VALUES
    (9001, 'DN0000000A', 9001, 9002, 500000, '2026-12-10 10:00', '2026-12-10 10:30'),
    (9002, 'DN0000000B', 9001, 9002, 200000, '2026-12-10 10:00', '2026-12-10 10:30');
INSERT INTO bank_transaction (txn_id, account_id, bank_txn_id, direction, amount, occurred_at, txn_type,
                              intent_id, counterparty_account_id, paired_txn_id) VALUES
    (9001, 9001, 'B-1', 'IN',  500000,   '2026-12-10 10:05', 'DONATION',     9001, NULL, NULL),
    (9002, 9001, 'B-2', 'OUT', 3000000,  '2026-12-11 09:00', 'OUTFLOW',      NULL, NULL, NULL),
    (9003, 9001, 'B-3', 'OUT', 1000000,  '2026-12-12 09:00', 'TRANSFER_OUT', NULL, 9002, NULL),
    (9004, 9002, 'B-4', 'IN',  1000000,  '2026-12-12 09:01', 'TRANSFER_IN',  NULL, 9001, 9003),
    (9005, 9001, 'B-5', 'IN',  100000,   '2026-12-12 10:00', 'ANONYMOUS_IN', NULL, NULL, NULL);

