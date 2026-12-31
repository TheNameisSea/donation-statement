CREATE OR REPLACE VIEW v_admin_users AS
SELECT u.user_id, u.person_party_id, p.display_name, u.email, u.role, u.status
FROM user_account u JOIN party p ON p.party_id = u.person_party_id;

CREATE OR REPLACE VIEW v_admin_kyc AS
SELECT k.request_id, p.display_name, k.status, k.submitted_at, k.reviewed_at
FROM kyc_request k JOIN party p ON p.party_id = k.person_party_id;

CREATE OR REPLACE VIEW v_admin_proposals AS
SELECT r.request_id, r.user_id, p.display_name, r.title, r.description, r.target_amount,
       r.organization_name, r.registration_no, r.document_url, r.status, r.submitted_at, r.review_note,
       r.reviewed_by_user_id, rp.display_name AS reviewer_name, r.reviewed_at
FROM campaign_request r JOIN user_account u ON u.user_id = r.user_id
JOIN party p ON p.party_id = u.person_party_id
LEFT JOIN user_account ru ON ru.user_id = r.reviewed_by_user_id
LEFT JOIN party rp ON rp.party_id = ru.person_party_id;

CREATE OR REPLACE VIEW v_admin_accounts AS
SELECT b.account_id, b.campaign_id, b.title, b.owner_name, b.bank_bin, b.account_number,
       b.holder_name, b.is_account_verified, b.status, b.held, a.rejection_reason
FROM v_campaign_balance b JOIN monitored_bank_account a ON a.account_id = b.account_id;

CREATE OR REPLACE VIEW v_admin_organizations AS
SELECT v.*, o.rejection_reason
FROM v_organization_list v JOIN organization o ON o.party_id = v.org_party_id;

CREATE OR REPLACE VIEW v_admin_config AS
SELECT config_key, config_value, value_type, description FROM system_config;

CREATE OR REPLACE VIEW v_pending_intents AS
SELECT i.intent_id, i.ref_code, i.expected_amount, i.campaign_id, i.expires_at
FROM payment_intent i LEFT JOIN bank_transaction t ON i.intent_id = t.intent_id
WHERE t.txn_id IS NULL AND i.expires_at >= NOW();

CREATE OR REPLACE VIEW v_banks AS SELECT bank_bin, short_name FROM bank;

CREATE OR REPLACE VIEW v_public_allocations AS
SELECT a.allocation_id, a.txn_id, a.purpose, a.project_id, p.name AS project_name,
       a.refunded_txn_id, a.amount, a.description
FROM outflow_allocation a LEFT JOIN project p ON p.project_id = a.project_id;

CREATE OR REPLACE VIEW v_public_evidence AS
SELECT evidence_id, txn_id, evidence_type, document_no, url, description FROM evidence;
