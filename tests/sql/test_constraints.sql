-- tests/sql/test_constraints.sql : every table-level constraint from A3 (PK/UNIQUE/FK/CHECK/generated).
-- Each negative test expects a specific MySQL error number (see 00_helpers.sql).
-- Runs inside a transaction and rolls back, so it leaves no data behind.
-- Rules enforced by triggers/procedures (BR-12, BR-24, BR-29, BR-30, BR-32, BR-33, ...) are tested by B.

START TRANSACTION;

-- ───────── fixtures (explicit ids 9001+) ─────────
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

CALL t_assert('fixtures loaded', (SELECT COUNT(*) FROM bank_transaction WHERE txn_id BETWEEN 9001 AND 9005) = 5);

-- ───────── parties & subtypes (BR-44) ─────────
CALL t_expect_errno('party: display name cannot be blank', 3819,
  'INSERT INTO party (party_type, display_name) VALUES (''PERSON'', ''  '')');
CALL t_expect_errno('BR-44 person row cannot be created for an ORGANIZATION party', 1452,
  'INSERT INTO person (party_id, full_name) VALUES (9003, ''X'')');
CALL t_expect_errno('BR-44 person.party_type must be PERSON', 3819,
  'INSERT INTO person (party_id, party_type, full_name) VALUES (9003, ''ORGANIZATION'', ''X'')');
CALL t_expect_errno('BR-44 organization row cannot be created for a PERSON party', 1452,
  'INSERT INTO organization (party_id, legal_name, registration_no, created_by_user_id) VALUES (9004, ''X'', ''R-X'', 9002)');
CALL t_expect_errno('BR-44 party_type cannot change while a subtype row exists', 1451,
  'UPDATE party SET party_type = ''ORGANIZATION'' WHERE party_id = 9002');
CALL t_expect_errno('person requires an existing party', 1452,
  'INSERT INTO person (party_id, full_name) VALUES (999999, ''X'')');
CALL t_expect_errno('person: encrypted ID and its hash come together', 3819,
  'UPDATE person SET national_id_hash = REPEAT(''0'', 64) WHERE party_id = 9004');
CALL t_expect_errno('BR-03 national ID hash is unique', 1062,
  'UPDATE person SET national_id_enc = 0x01, national_id_hash = REPEAT(''f'', 64) WHERE party_id IN (9002, 9004)');

-- ───────── user accounts (BR-01, BR-02) ─────────
CALL t_expect_errno('BR-01 a person has at most one account', 1062,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash) VALUES (9002, ''other@test.vn'', REPEAT(''c'',32), SHA2(''z'',256))');
CALL t_expect_errno('BR-02 email is unique', 1062,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash) VALUES (9004, ''donor@test.vn'', REPEAT(''c'',32), SHA2(''z'',256))');
CALL t_expect_errno('user: email must look like an email', 3819,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash) VALUES (9004, ''not-an-email'', REPEAT(''c'',32), SHA2(''z'',256))');
CALL t_expect_errno('user: password hash must be 64 hex chars', 3819,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash) VALUES (9004, ''p@test.vn'', REPEAT(''c'',32), REPEAT(''Z'',64))');
CALL t_expect_errno('user: role is only USER/AUDITOR/ADMIN (D-027)', 1265,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash, role) VALUES (9004, ''p@test.vn'', REPEAT(''c'',32), SHA2(''z'',256), ''MANAGER'')');
CALL t_expect_errno('user: account needs an existing person', 1452,
  'INSERT INTO user_account (person_party_id, email, password_salt, password_hash) VALUES (999999, ''q@test.vn'', REPEAT(''c'',32), SHA2(''z'',256))');

-- ───────── organizations ─────────
CALL t_expect_ok('org: second organization party can be created',
  'INSERT INTO party (party_id, party_type, display_name) VALUES (9006, ''ORGANIZATION'', ''Org 3'')');
CALL t_expect_errno('org: registration number is unique', 1062,
  'INSERT INTO organization (party_id, legal_name, registration_no, created_by_user_id) VALUES (9006, ''Org 3'', ''REG-9003'', 9002)');
CALL t_expect_errno('org: verified_by and verified_at come together', 3819,
  'UPDATE organization SET verified_by_user_id = 9001 WHERE party_id = 9003');

-- ───────── KYC (BR-04) ─────────
CALL t_expect_ok('KYC: first pending request',
  'INSERT INTO kyc_request (person_party_id, document_url) VALUES (9002, ''https://files.test/id1.jpg'')');
CALL t_expect_errno('BR-04 only one PENDING request per person', 1062,
  'INSERT INTO kyc_request (person_party_id, document_url) VALUES (9002, ''https://files.test/id2.jpg'')');
CALL t_expect_errno('KYC: a decided request needs reviewed_at', 3819,
  'UPDATE kyc_request SET status = ''APPROVED'' WHERE person_party_id = 9002');
CALL t_expect_errno('KYC: a pending request has no reviewer', 3819,
  'UPDATE kyc_request SET reviewed_by_user_id = 9001, reviewed_at = NOW() WHERE person_party_id = 9002');
CALL t_expect_ok('KYC: approve the pending request',
  'UPDATE kyc_request SET status = ''APPROVED'', reviewed_by_user_id = 9001, reviewed_at = submitted_at WHERE person_party_id = 9002');
CALL t_expect_ok('BR-04 a new request is allowed once the old one is decided',
  'INSERT INTO kyc_request (person_party_id, document_url) VALUES (9002, ''https://files.test/id3.jpg'')');

-- ───────── org membership ─────────
CALL t_expect_ok('org_member: add manager',
  'INSERT INTO org_member (org_party_id, person_party_id, member_role) VALUES (9003, 9002, ''MANAGER'')');
CALL t_expect_errno('org_member: a person joins an organization once', 1062,
  'INSERT INTO org_member (org_party_id, person_party_id) VALUES (9003, 9002)');
CALL t_expect_errno('org_member: organization must exist (a person party is not one)', 1452,
  'INSERT INTO org_member (org_party_id, person_party_id) VALUES (9004, 9002)');

-- ───────── campaigns (BR-09) ─────────
CALL t_expect_errno('BR-09 collect_start <= collect_end', 3819,
  'INSERT INTO campaign (owner_party_id, title, collect_start, collect_end, disburse_deadline, created_by_user_id) VALUES (9002, ''T'', ''2027-02-01'', ''2027-01-01'', ''2027-03-01'', 9002)');
CALL t_expect_errno('BR-09 collect_end <= disburse_deadline', 3819,
  'INSERT INTO campaign (owner_party_id, title, collect_start, collect_end, disburse_deadline, created_by_user_id) VALUES (9002, ''T'', ''2027-01-01'', ''2027-02-01'', ''2027-01-15'', 9002)');
CALL t_expect_errno('campaign: target amount > 0 when set', 3819,
  'INSERT INTO campaign (owner_party_id, title, target_amount, collect_start, collect_end, disburse_deadline, created_by_user_id) VALUES (9002, ''T'', 0, ''2027-01-01'', ''2027-01-31'', ''2027-02-28'', 9002)');
CALL t_expect_errno('campaign: a DRAFT has no activated_at', 3819,
  'UPDATE campaign SET activated_at = NOW() WHERE campaign_id = 9003');
CALL t_expect_errno('campaign: ACTIVE needs activated_at', 3819,
  'UPDATE campaign SET status = ''ACTIVE'' WHERE campaign_id = 9003');
CALL t_expect_errno('campaign: CLOSED needs closed_at', 3819,
  'UPDATE campaign SET status = ''CLOSED'' WHERE campaign_id = 9001');
CALL t_expect_ok('campaign: a DRAFT can be CANCELLED without ever being activated',
  'UPDATE campaign SET status = ''CANCELLED'', closed_at = NOW() WHERE campaign_id = 9003');
CALL t_expect_errno('campaign: owner must be an existing party', 1452,
  'INSERT INTO campaign (owner_party_id, title, collect_start, collect_end, disburse_deadline, created_by_user_id) VALUES (999999, ''T'', ''2027-01-01'', ''2027-01-31'', ''2027-02-28'', 9002)');
CALL t_expect_errno('BR-15 a campaign with a project cannot be deleted (RESTRICT)', 1451,
  'DELETE FROM campaign WHERE campaign_id = 9001');

-- ───────── period history (BR-13) ─────────
CALL t_expect_errno('BR-13 an extension must change a date', 3819,
  'INSERT INTO campaign_period_history (campaign_id, old_collect_end, new_collect_end, old_disburse_deadline, new_disburse_deadline, reason, changed_by_user_id) VALUES (9001, ''2026-12-31'', ''2026-12-31'', ''2027-03-31'', ''2027-03-31'', ''why'', 9002)');
CALL t_expect_errno('BR-13 an extension needs a reason', 3819,
  'INSERT INTO campaign_period_history (campaign_id, old_collect_end, new_collect_end, old_disburse_deadline, new_disburse_deadline, reason, changed_by_user_id) VALUES (9001, ''2026-12-31'', ''2027-01-15'', ''2027-03-31'', ''2027-03-31'', '' '', 9002)');
CALL t_expect_errno('BR-13 new collect_end <= new disburse_deadline', 3819,
  'INSERT INTO campaign_period_history (campaign_id, old_collect_end, new_collect_end, old_disburse_deadline, new_disburse_deadline, reason, changed_by_user_id) VALUES (9001, ''2026-12-31'', ''2027-05-01'', ''2027-03-31'', ''2027-03-31'', ''why'', 9002)');

-- ───────── banks & monitored accounts (BR-10) ─────────
CALL t_expect_errno('bank: BIN is 6 digits', 3819,
  'INSERT INTO bank (bank_bin, short_name, full_name) VALUES (''97A422'', ''Fake'', ''Fake Bank'')');
CALL t_expect_errno('BR-10 one monitored account per campaign', 1062,
  'INSERT INTO monitored_bank_account (campaign_id, bank_bin, account_number, holder_name) VALUES (9001, ''970418'', ''0009998887'', ''X'')');
CALL t_expect_errno('BR-10 an account is never reused by another campaign', 1062,
  'INSERT INTO monitored_bank_account (campaign_id, bank_bin, account_number, holder_name) VALUES (9003, ''970422'', ''0001112223'', ''X'')');
CALL t_expect_ok('BR-10 the same number at a different bank is a different account',
  'INSERT INTO monitored_bank_account (campaign_id, bank_bin, account_number, holder_name) VALUES (9003, ''970418'', ''0001112223'', ''X'')');
CALL t_expect_errno('account: number is 6-20 digits/uppercase letters', 3819,
  'UPDATE monitored_bank_account SET account_number = ''12-34'' WHERE account_id = 9001');
CALL t_expect_errno('account: bank must exist', 1452,
  'UPDATE monitored_bank_account SET bank_bin = ''999999'' WHERE account_id = 9001');
CALL t_expect_errno('account: verified_by and verified_at come together', 3819,
  'UPDATE monitored_bank_account SET verified_at = NOW() WHERE account_id = 9001');

-- ───────── projects & budgets (BR-16, BR-17) ─────────
CALL t_expect_errno('BR-16 project budget > 0', 3819,
  'INSERT INTO project (campaign_id, name, original_budget) VALUES (9001, ''Water'', 0)');
CALL t_expect_errno('BR-16 project names are unique within a campaign', 1062,
  'INSERT INTO project (campaign_id, name, original_budget) VALUES (9001, ''Rice'', 100)');
CALL t_expect_ok('BR-16 the same project name is fine in another campaign',
  'INSERT INTO project (campaign_id, name, original_budget) VALUES (9002, ''Rice'', 100)');
CALL t_expect_errno('BR-17 a revision must change the budget', 3819,
  'INSERT INTO budget_revision (project_id, old_budget, new_budget, reason, revised_by_user_id) VALUES (9001, 50000000, 50000000, ''why'', 9002)');
CALL t_expect_errno('BR-17 a revision needs a reason', 3819,
  'INSERT INTO budget_revision (project_id, old_budget, new_budget, reason, revised_by_user_id) VALUES (9001, 50000000, 60000000, '''', 9002)');

-- ───────── payment intents (BR-19, BR-20) ─────────
CALL t_expect_errno('BR-20 ref code format DN + 8 uppercase hex', 3819,
  'INSERT INTO payment_intent (ref_code, campaign_id, donor_user_id, expected_amount, expires_at) VALUES (''dn0000000c'', 9001, 9002, 1000, NOW() + INTERVAL 30 MINUTE)');
CALL t_expect_errno('BR-20 ref codes are unique', 1062,
  'INSERT INTO payment_intent (ref_code, campaign_id, donor_user_id, expected_amount, expires_at) VALUES (''DN0000000A'', 9001, 9002, 1000, NOW() + INTERVAL 30 MINUTE)');
CALL t_expect_errno('BR-19 expected amount > 0', 3819,
  'INSERT INTO payment_intent (ref_code, campaign_id, donor_user_id, expected_amount, expires_at) VALUES (''DN0000000C'', 9001, 9002, 0, NOW() + INTERVAL 30 MINUTE)');
CALL t_expect_errno('intent: expires after it is created', 3819,
  'INSERT INTO payment_intent (ref_code, campaign_id, donor_user_id, expected_amount, created_at, expires_at) VALUES (''DN0000000C'', 9001, 9002, 1000, ''2026-12-10 10:00'', ''2026-12-10 09:00'')');

-- ───────── bank transactions (BR-20, BR-23, BR-25, BR-26, BR-27) ─────────
CALL t_expect_errno('amount > 0', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9001, ''N-1'', ''IN'', -5, NOW(), ''ANONYMOUS_IN'')');
CALL t_expect_errno('BR-23 a bank txn id is ingested once per account', 1062,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9001, ''B-5'', ''IN'', 100000, NOW(), ''ANONYMOUS_IN'')');
CALL t_expect_ok('BR-23 the same bank txn id on another account is allowed',
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9002, ''B-5'', ''IN'', 100000, NOW(), ''ANONYMOUS_IN'')');
CALL t_expect_errno('BR-25 IN cannot be an OUTFLOW', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9001, ''N-2'', ''IN'', 100, NOW(), ''OUTFLOW'')');
CALL t_expect_errno('BR-25 OUT cannot be a DONATION', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, intent_id) VALUES (9001, ''N-3'', ''OUT'', 100, NOW(), ''DONATION'', 9002)');
CALL t_expect_errno('BR-26 a DONATION references an intent', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9001, ''N-4'', ''IN'', 100, NOW(), ''DONATION'')');
CALL t_expect_errno('BR-26 only a DONATION references an intent', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, intent_id) VALUES (9001, ''N-5'', ''IN'', 100, NOW(), ''ANONYMOUS_IN'', 9002)');
CALL t_expect_errno('BR-20 an intent is matched by at most one transaction', 1062,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, intent_id) VALUES (9001, ''N-6'', ''IN'', 100, NOW(), ''DONATION'', 9001)');
CALL t_expect_errno('BR-27 a transfer has a monitored counterparty', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (9001, ''N-7'', ''OUT'', 100, NOW(), ''TRANSFER_OUT'')');
CALL t_expect_errno('BR-27 a monitored counterparty makes it a transfer', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, counterparty_account_id) VALUES (9001, ''N-8'', ''OUT'', 100, NOW(), ''OUTFLOW'', 9002)');
CALL t_expect_errno('transfer: counterparty is not the account itself', 3819,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, counterparty_account_id) VALUES (9001, ''N-9'', ''OUT'', 100, NOW(), ''TRANSFER_OUT'', 9001)');
-- 1644 = SIGNAL from trg_bank_transaction_before_insert, which runs before the CHECK chk_bank_transaction_pair_type (3819)
CALL t_expect_errno('BR-27 only transfers are paired', 1644,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, paired_txn_id) VALUES (9001, ''N-10'', ''OUT'', 100, NOW(), ''OUTFLOW'', 9001)');
CALL t_expect_errno('BR-27 a transaction is in at most one pair', 1062,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type, counterparty_account_id, paired_txn_id) VALUES (9002, ''N-11'', ''IN'', 1000000, NOW(), ''TRANSFER_IN'', 9001, 9003)');
CALL t_expect_errno('transaction: account must be monitored', 1452,
  'INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (999999, ''N-12'', ''IN'', 100, NOW(), ''ANONYMOUS_IN'')');
CALL t_expect_errno('an intent matched by a transaction cannot be deleted (RESTRICT)', 1451,
  'DELETE FROM payment_intent WHERE intent_id = 9001');

-- ───────── outflow allocations & evidence (BR-31, BR-34) ─────────
CALL t_expect_ok('allocation: project spend',
  'INSERT INTO outflow_allocation (txn_id, purpose, project_id, amount, created_by_user_id) VALUES (9002, ''PROJECT_SPEND'', 9001, 2000000, 9002)');
CALL t_expect_ok('allocation: refund of a donation',
  'INSERT INTO outflow_allocation (txn_id, purpose, refunded_txn_id, amount, created_by_user_id) VALUES (9002, ''REFUND'', 9001, 500000, 9002)');
CALL t_expect_errno('BR-31 PROJECT_SPEND needs a project', 3819,
  'INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id) VALUES (9002, ''PROJECT_SPEND'', 100, 9002)');
CALL t_expect_errno('BR-31 REFUND has no project', 3819,
  'INSERT INTO outflow_allocation (txn_id, purpose, project_id, refunded_txn_id, amount, created_by_user_id) VALUES (9002, ''REFUND'', 9001, 9001, 100, 9002)');
CALL t_expect_errno('BR-31 OPERATING_COST has no refund target', 3819,
  'INSERT INTO outflow_allocation (txn_id, purpose, refunded_txn_id, amount, created_by_user_id) VALUES (9002, ''OPERATING_COST'', 9001, 100, 9002)');
CALL t_expect_errno('allocation amount > 0', 3819,
  'INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id) VALUES (9002, ''OPERATING_COST'', 0, 9002)');
CALL t_expect_errno('BR-18 a project with allocations cannot be deleted', 1451,
  'DELETE FROM project WHERE project_id = 9001');
CALL t_expect_errno('BR-34 evidence must reference an existing transaction', 1452,
  'INSERT INTO evidence (txn_id, evidence_type, url, uploaded_by_user_id) VALUES (999999, ''INVOICE'', ''https://files.test/inv.pdf'', 9002)');
CALL t_expect_errno('evidence: url is http(s)', 3819,
  'INSERT INTO evidence (txn_id, evidence_type, url, uploaded_by_user_id) VALUES (9002, ''INVOICE'', ''ftp://x'', 9002)');
CALL t_expect_ok('BR-34 an outflow can have several evidence items',
  'INSERT INTO evidence (txn_id, evidence_type, url, uploaded_by_user_id) VALUES (9002, ''INVOICE'', ''https://files.test/a.pdf'', 9002), (9002, ''PHOTO'', ''https://files.test/b.jpg'', 9002)');

-- ───────── flags (BR-36, BR-37, BR-38) ─────────
CALL t_expect_errno('BR-36 a flag targets a campaign or an owner, not both', 3819,
  'INSERT INTO flag (campaign_id, party_id, flag_type, severity, details) VALUES (9001, 9002, ''HIGH_RETENTION'', ''HIGH'', ''x'')');
CALL t_expect_errno('BR-36 a flag needs a target', 3819,
  'INSERT INTO flag (flag_type, severity, details) VALUES (''HIGH_RETENTION'', ''HIGH'', ''x'')');
CALL t_expect_ok('flag: open a campaign flag',
  'INSERT INTO flag (flag_id, campaign_id, flag_type, severity, details) VALUES (9001, 9001, ''UNEXPLAINED_OUTFLOW'', ''MEDIUM'', ''x'')');
CALL t_expect_errno('BR-37 one OPEN flag per target and type', 1062,
  'INSERT INTO flag (campaign_id, flag_type, severity, details) VALUES (9001, ''UNEXPLAINED_OUTFLOW'', ''MEDIUM'', ''again'')');
CALL t_expect_ok('BR-37 the same type on an owner is a different target',
  'INSERT INTO flag (party_id, flag_type, severity, details) VALUES (9002, ''OWNER_HIGH_RETENTION'', ''HIGH'', ''x'')');
CALL t_expect_errno('BR-38 resolving needs a note', 3819,
  'UPDATE flag SET status = ''RESOLVED'', resolved_by_user_id = 9001, resolved_at = NOW() WHERE flag_id = 9001');
CALL t_expect_ok('BR-38 resolve with a note',
  'UPDATE flag SET status = ''RESOLVED'', resolved_by_user_id = 9001, resolved_at = NOW(), resolution_note = ''evidence added'' WHERE flag_id = 9001');
CALL t_expect_ok('BR-37 after resolving, the same flag can open again',
  'INSERT INTO flag (campaign_id, flag_type, severity, details) VALUES (9001, ''UNEXPLAINED_OUTFLOW'', ''MEDIUM'', ''again'')');

-- ───────── audit log & config ─────────
CALL t_expect_errno('audit: INSERT rows have no old_data', 3819,
  'INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user) VALUES (''t'', ''1'', ''INSERT'', JSON_OBJECT(''a'',1), JSON_OBJECT(''a'',2), ''u'')');
CALL t_expect_ok('audit: valid UPDATE row lands in its year partition',
  'INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user) VALUES (''t'', ''1'', ''UPDATE'', JSON_OBJECT(''a'',1), JSON_OBJECT(''a'',2), ''u'')');
CALL t_expect_errno('config: INT values must be integers', 3819,
  'UPDATE system_config SET config_value = ''abc'' WHERE config_key = ''retention_grace_days''');
CALL t_assert('config: reference thresholds are seeded', (SELECT COUNT(*) FROM system_config) >= 8);
CALL t_assert('config: reference banks are seeded', (SELECT COUNT(*) FROM bank) >= 10);

ROLLBACK;
