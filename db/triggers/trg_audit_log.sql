-- db/triggers/trg_audit_log.sql : trigger-based audit trail for mutable tables + bank_transaction corrections (BR-43, NFR-09).
-- Records both CURRENT_USER() (MySQL login) and @app_user_id (web session user).
-- Password salts/hashes and encrypted binary fields are redacted in JSON snapshots.
-- Re-runnable.

-- Drop all audit triggers
DROP TRIGGER IF EXISTS trg_campaign_after_insert;
DROP TRIGGER IF EXISTS trg_campaign_after_update;
DROP TRIGGER IF EXISTS trg_campaign_after_delete;
DROP TRIGGER IF EXISTS trg_project_after_insert;
DROP TRIGGER IF EXISTS trg_project_after_update;
DROP TRIGGER IF EXISTS trg_project_after_delete;
DROP TRIGGER IF EXISTS trg_user_account_after_insert;
DROP TRIGGER IF EXISTS trg_user_account_after_update;
DROP TRIGGER IF EXISTS trg_user_account_after_delete;
DROP TRIGGER IF EXISTS trg_person_after_insert;
DROP TRIGGER IF EXISTS trg_person_after_update;
DROP TRIGGER IF EXISTS trg_person_after_delete;
DROP TRIGGER IF EXISTS trg_organization_after_insert;
DROP TRIGGER IF EXISTS trg_organization_after_update;
DROP TRIGGER IF EXISTS trg_organization_after_delete;
DROP TRIGGER IF EXISTS trg_org_member_after_insert;
DROP TRIGGER IF EXISTS trg_org_member_after_update;
DROP TRIGGER IF EXISTS trg_org_member_after_delete;
DROP TRIGGER IF EXISTS trg_kyc_request_after_insert;
DROP TRIGGER IF EXISTS trg_kyc_request_after_update;
DROP TRIGGER IF EXISTS trg_kyc_request_after_delete;
DROP TRIGGER IF EXISTS trg_monitored_bank_account_after_insert;
DROP TRIGGER IF EXISTS trg_monitored_bank_account_after_update;
DROP TRIGGER IF EXISTS trg_monitored_bank_account_after_delete;
DROP TRIGGER IF EXISTS trg_outflow_allocation_after_insert;
DROP TRIGGER IF EXISTS trg_outflow_allocation_after_update;
DROP TRIGGER IF EXISTS trg_outflow_allocation_after_delete;
DROP TRIGGER IF EXISTS trg_evidence_after_insert;
DROP TRIGGER IF EXISTS trg_evidence_after_update;
DROP TRIGGER IF EXISTS trg_evidence_after_delete;
DROP TRIGGER IF EXISTS trg_flag_after_insert;
DROP TRIGGER IF EXISTS trg_flag_after_update;
DROP TRIGGER IF EXISTS trg_flag_after_delete;
DROP TRIGGER IF EXISTS trg_system_config_after_insert;
DROP TRIGGER IF EXISTS trg_system_config_after_update;
DROP TRIGGER IF EXISTS trg_system_config_after_delete;
DROP TRIGGER IF EXISTS trg_bank_transaction_after_update;
DROP TRIGGER IF EXISTS trg_campaign_request_after_insert;
DROP TRIGGER IF EXISTS trg_campaign_request_after_update;
DROP TRIGGER IF EXISTS trg_campaign_request_after_delete;

DELIMITER //

-- ─── campaign ───
CREATE TRIGGER trg_campaign_after_insert AFTER INSERT ON campaign FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign', CAST(NEW.campaign_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('campaign_id', NEW.campaign_id, 'owner_party_id', NEW.owner_party_id, 'title', NEW.title,
                    'target_amount', NEW.target_amount, 'collect_start', NEW.collect_start,
                    'collect_end', NEW.collect_end, 'disburse_deadline', NEW.disburse_deadline,
                    'status', NEW.status, 'activated_at', NEW.activated_at, 'closed_at', NEW.closed_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_campaign_after_update AFTER UPDATE ON campaign FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign', CAST(NEW.campaign_id AS CHAR), 'UPDATE',
        JSON_OBJECT('campaign_id', OLD.campaign_id, 'owner_party_id', OLD.owner_party_id, 'title', OLD.title,
                    'target_amount', OLD.target_amount, 'collect_start', OLD.collect_start,
                    'collect_end', OLD.collect_end, 'disburse_deadline', OLD.disburse_deadline,
                    'status', OLD.status, 'activated_at', OLD.activated_at, 'closed_at', OLD.closed_at),
        JSON_OBJECT('campaign_id', NEW.campaign_id, 'owner_party_id', NEW.owner_party_id, 'title', NEW.title,
                    'target_amount', NEW.target_amount, 'collect_start', NEW.collect_start,
                    'collect_end', NEW.collect_end, 'disburse_deadline', NEW.disburse_deadline,
                    'status', NEW.status, 'activated_at', NEW.activated_at, 'closed_at', NEW.closed_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_campaign_after_delete AFTER DELETE ON campaign FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign', CAST(OLD.campaign_id AS CHAR), 'DELETE',
        JSON_OBJECT('campaign_id', OLD.campaign_id, 'owner_party_id', OLD.owner_party_id, 'title', OLD.title,
                    'target_amount', OLD.target_amount, 'collect_start', OLD.collect_start,
                    'collect_end', OLD.collect_end, 'disburse_deadline', OLD.disburse_deadline,
                    'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── project ───
CREATE TRIGGER trg_project_after_insert AFTER INSERT ON project FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('project', CAST(NEW.project_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('project_id', NEW.project_id, 'campaign_id', NEW.campaign_id, 'name', NEW.name,
                    'original_budget', NEW.original_budget, 'status', NEW.status),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_project_after_update AFTER UPDATE ON project FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('project', CAST(NEW.project_id AS CHAR), 'UPDATE',
        JSON_OBJECT('project_id', OLD.project_id, 'campaign_id', OLD.campaign_id, 'name', OLD.name,
                    'original_budget', OLD.original_budget, 'status', OLD.status),
        JSON_OBJECT('project_id', NEW.project_id, 'campaign_id', NEW.campaign_id, 'name', NEW.name,
                    'original_budget', NEW.original_budget, 'status', NEW.status),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_project_after_delete AFTER DELETE ON project FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('project', CAST(OLD.project_id AS CHAR), 'DELETE',
        JSON_OBJECT('project_id', OLD.project_id, 'campaign_id', OLD.campaign_id, 'name', OLD.name,
                    'original_budget', OLD.original_budget, 'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── user_account (password_salt & password_hash redacted) ───
CREATE TRIGGER trg_user_account_after_insert AFTER INSERT ON user_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('user_account', CAST(NEW.user_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('user_id', NEW.user_id, 'person_party_id', NEW.person_party_id, 'email', NEW.email,
                    'role', NEW.role, 'status', NEW.status, 'credentials', '[REDACTED]'),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_user_account_after_update AFTER UPDATE ON user_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('user_account', CAST(NEW.user_id AS CHAR), 'UPDATE',
        JSON_OBJECT('user_id', OLD.user_id, 'email', OLD.email, 'role', OLD.role,
                    'status', OLD.status, 'last_login_at', OLD.last_login_at,
                    'password_changed', NOT (OLD.password_hash <=> NEW.password_hash)),
        JSON_OBJECT('user_id', NEW.user_id, 'email', NEW.email, 'role', NEW.role,
                    'status', NEW.status, 'last_login_at', NEW.last_login_at,
                    'password_changed', NOT (OLD.password_hash <=> NEW.password_hash)),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_user_account_after_delete AFTER DELETE ON user_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('user_account', CAST(OLD.user_id AS CHAR), 'DELETE',
        JSON_OBJECT('user_id', OLD.user_id, 'person_party_id', OLD.person_party_id, 'email', OLD.email,
                    'role', OLD.role, 'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── person (encrypted blobs redacted) ───
CREATE TRIGGER trg_person_after_insert AFTER INSERT ON person FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('person', CAST(NEW.party_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('party_id', NEW.party_id, 'full_name', NEW.full_name, 'date_of_birth', NEW.date_of_birth,
                    'phone_enc', IF(NEW.phone_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'national_id_enc', IF(NEW.national_id_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'has_national_id', NEW.national_id_hash IS NOT NULL),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_person_after_update AFTER UPDATE ON person FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('person', CAST(NEW.party_id AS CHAR), 'UPDATE',
        JSON_OBJECT('party_id', OLD.party_id, 'full_name', OLD.full_name, 'date_of_birth', OLD.date_of_birth,
                    'phone_enc', IF(OLD.phone_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'national_id_enc', IF(OLD.national_id_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'has_national_id', OLD.national_id_hash IS NOT NULL),
        JSON_OBJECT('party_id', NEW.party_id, 'full_name', NEW.full_name, 'date_of_birth', NEW.date_of_birth,
                    'phone_enc', IF(NEW.phone_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'national_id_enc', IF(NEW.national_id_enc IS NULL, NULL, '[ENCRYPTED]'),
                    'has_national_id', NEW.national_id_hash IS NOT NULL),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_person_after_delete AFTER DELETE ON person FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('person', CAST(OLD.party_id AS CHAR), 'DELETE',
        JSON_OBJECT('party_id', OLD.party_id, 'full_name', OLD.full_name, 'date_of_birth', OLD.date_of_birth),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── organization ───
CREATE TRIGGER trg_organization_after_insert AFTER INSERT ON organization FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('organization', CAST(NEW.party_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('party_id', NEW.party_id, 'legal_name', NEW.legal_name, 'registration_no', NEW.registration_no,
                    'address', NEW.address, 'contact_email', NEW.contact_email,
                    'verified_by_user_id', NEW.verified_by_user_id, 'verified_at', NEW.verified_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_organization_after_update AFTER UPDATE ON organization FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('organization', CAST(NEW.party_id AS CHAR), 'UPDATE',
        JSON_OBJECT('party_id', OLD.party_id, 'legal_name', OLD.legal_name, 'registration_no', OLD.registration_no,
                    'address', OLD.address, 'contact_email', OLD.contact_email,
                    'verified_by_user_id', OLD.verified_by_user_id, 'verified_at', OLD.verified_at),
        JSON_OBJECT('party_id', NEW.party_id, 'legal_name', NEW.legal_name, 'registration_no', NEW.registration_no,
                    'address', NEW.address, 'contact_email', NEW.contact_email,
                    'verified_by_user_id', NEW.verified_by_user_id, 'verified_at', NEW.verified_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_organization_after_delete AFTER DELETE ON organization FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('organization', CAST(OLD.party_id AS CHAR), 'DELETE',
        JSON_OBJECT('party_id', OLD.party_id, 'legal_name', OLD.legal_name, 'registration_no', OLD.registration_no),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── org_member ───
CREATE TRIGGER trg_org_member_after_insert AFTER INSERT ON org_member FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('org_member', CONCAT(NEW.org_party_id, ':', NEW.person_party_id), 'INSERT', NULL,
        JSON_OBJECT('org_party_id', NEW.org_party_id, 'person_party_id', NEW.person_party_id,
                    'member_role', NEW.member_role),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_org_member_after_update AFTER UPDATE ON org_member FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('org_member', CONCAT(NEW.org_party_id, ':', NEW.person_party_id), 'UPDATE',
        JSON_OBJECT('org_party_id', OLD.org_party_id, 'person_party_id', OLD.person_party_id,
                    'member_role', OLD.member_role),
        JSON_OBJECT('org_party_id', NEW.org_party_id, 'person_party_id', NEW.person_party_id,
                    'member_role', NEW.member_role),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_org_member_after_delete AFTER DELETE ON org_member FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('org_member', CONCAT(OLD.org_party_id, ':', OLD.person_party_id), 'DELETE',
        JSON_OBJECT('org_party_id', OLD.org_party_id, 'person_party_id', OLD.person_party_id,
                    'member_role', OLD.member_role),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── kyc_request ───
CREATE TRIGGER trg_kyc_request_after_insert AFTER INSERT ON kyc_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('kyc_request', CAST(NEW.request_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('request_id', NEW.request_id, 'person_party_id', NEW.person_party_id,
                    'status', NEW.status, 'document_url', NEW.document_url),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_kyc_request_after_update AFTER UPDATE ON kyc_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('kyc_request', CAST(NEW.request_id AS CHAR), 'UPDATE',
        JSON_OBJECT('request_id', OLD.request_id, 'status', OLD.status,
                    'reviewed_by_user_id', OLD.reviewed_by_user_id, 'reviewed_at', OLD.reviewed_at,
                    'review_note', OLD.review_note),
        JSON_OBJECT('request_id', NEW.request_id, 'status', NEW.status,
                    'reviewed_by_user_id', NEW.reviewed_by_user_id, 'reviewed_at', NEW.reviewed_at,
                    'review_note', NEW.review_note),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_kyc_request_after_delete AFTER DELETE ON kyc_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('kyc_request', CAST(OLD.request_id AS CHAR), 'DELETE',
        JSON_OBJECT('request_id', OLD.request_id, 'person_party_id', OLD.person_party_id, 'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── monitored_bank_account ───
CREATE TRIGGER trg_monitored_bank_account_after_insert AFTER INSERT ON monitored_bank_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('monitored_bank_account', CAST(NEW.account_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('account_id', NEW.account_id, 'campaign_id', NEW.campaign_id, 'bank_bin', NEW.bank_bin,
                    'account_number', NEW.account_number, 'holder_name', NEW.holder_name,
                    'verified_by_user_id', NEW.verified_by_user_id, 'verified_at', NEW.verified_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_monitored_bank_account_after_update AFTER UPDATE ON monitored_bank_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('monitored_bank_account', CAST(NEW.account_id AS CHAR), 'UPDATE',
        JSON_OBJECT('account_id', OLD.account_id, 'campaign_id', OLD.campaign_id,
                    'verified_by_user_id', OLD.verified_by_user_id, 'verified_at', OLD.verified_at),
        JSON_OBJECT('account_id', NEW.account_id, 'campaign_id', NEW.campaign_id,
                    'verified_by_user_id', NEW.verified_by_user_id, 'verified_at', NEW.verified_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_monitored_bank_account_after_delete AFTER DELETE ON monitored_bank_account FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('monitored_bank_account', CAST(OLD.account_id AS CHAR), 'DELETE',
        JSON_OBJECT('account_id', OLD.account_id, 'campaign_id', OLD.campaign_id, 'bank_bin', OLD.bank_bin,
                    'account_number', OLD.account_number),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── outflow_allocation ───
CREATE TRIGGER trg_outflow_allocation_after_insert AFTER INSERT ON outflow_allocation FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('outflow_allocation', CAST(NEW.allocation_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('allocation_id', NEW.allocation_id, 'txn_id', NEW.txn_id, 'purpose', NEW.purpose,
                    'project_id', NEW.project_id, 'refunded_txn_id', NEW.refunded_txn_id,
                    'amount', NEW.amount, 'description', NEW.description),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_outflow_allocation_after_update AFTER UPDATE ON outflow_allocation FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('outflow_allocation', CAST(NEW.allocation_id AS CHAR), 'UPDATE',
        JSON_OBJECT('allocation_id', OLD.allocation_id, 'txn_id', OLD.txn_id, 'purpose', OLD.purpose,
                    'project_id', OLD.project_id, 'refunded_txn_id', OLD.refunded_txn_id,
                    'amount', OLD.amount, 'description', OLD.description),
        JSON_OBJECT('allocation_id', NEW.allocation_id, 'txn_id', NEW.txn_id, 'purpose', NEW.purpose,
                    'project_id', NEW.project_id, 'refunded_txn_id', NEW.refunded_txn_id,
                    'amount', NEW.amount, 'description', NEW.description),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_outflow_allocation_after_delete AFTER DELETE ON outflow_allocation FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('outflow_allocation', CAST(OLD.allocation_id AS CHAR), 'DELETE',
        JSON_OBJECT('allocation_id', OLD.allocation_id, 'txn_id', OLD.txn_id, 'purpose', OLD.purpose,
                    'project_id', OLD.project_id, 'refunded_txn_id', OLD.refunded_txn_id,
                    'amount', OLD.amount, 'description', OLD.description),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── evidence ───
CREATE TRIGGER trg_evidence_after_insert AFTER INSERT ON evidence FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('evidence', CAST(NEW.evidence_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('evidence_id', NEW.evidence_id, 'txn_id', NEW.txn_id, 'evidence_type', NEW.evidence_type,
                    'document_no', NEW.document_no, 'url', NEW.url, 'description', NEW.description),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_evidence_after_update AFTER UPDATE ON evidence FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('evidence', CAST(NEW.evidence_id AS CHAR), 'UPDATE',
        JSON_OBJECT('evidence_id', OLD.evidence_id, 'txn_id', OLD.txn_id, 'evidence_type', OLD.evidence_type,
                    'document_no', OLD.document_no, 'url', OLD.url, 'description', OLD.description),
        JSON_OBJECT('evidence_id', NEW.evidence_id, 'txn_id', NEW.txn_id, 'evidence_type', NEW.evidence_type,
                    'document_no', NEW.document_no, 'url', NEW.url, 'description', NEW.description),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_evidence_after_delete AFTER DELETE ON evidence FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('evidence', CAST(OLD.evidence_id AS CHAR), 'DELETE',
        JSON_OBJECT('evidence_id', OLD.evidence_id, 'txn_id', OLD.txn_id, 'evidence_type', OLD.evidence_type,
                    'document_no', OLD.document_no, 'url', OLD.url),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── flag ───
CREATE TRIGGER trg_flag_after_insert AFTER INSERT ON flag FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('flag', CAST(NEW.flag_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('flag_id', NEW.flag_id, 'campaign_id', NEW.campaign_id, 'party_id', NEW.party_id,
                    'flag_type', NEW.flag_type, 'severity', NEW.severity, 'status', NEW.status),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_flag_after_update AFTER UPDATE ON flag FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('flag', CAST(NEW.flag_id AS CHAR), 'UPDATE',
        JSON_OBJECT('flag_id', OLD.flag_id, 'status', OLD.status, 'resolved_by_user_id', OLD.resolved_by_user_id,
                    'resolved_at', OLD.resolved_at, 'resolution_note', OLD.resolution_note),
        JSON_OBJECT('flag_id', NEW.flag_id, 'status', NEW.status, 'resolved_by_user_id', NEW.resolved_by_user_id,
                    'resolved_at', NEW.resolved_at, 'resolution_note', NEW.resolution_note),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_flag_after_delete AFTER DELETE ON flag FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('flag', CAST(OLD.flag_id AS CHAR), 'DELETE',
        JSON_OBJECT('flag_id', OLD.flag_id, 'flag_type', OLD.flag_type, 'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── system_config ───
CREATE TRIGGER trg_system_config_after_insert AFTER INSERT ON system_config FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('system_config', NEW.config_key, 'INSERT', NULL,
        JSON_OBJECT('config_key', NEW.config_key, 'config_value', NEW.config_value, 'value_type', NEW.value_type),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_system_config_after_update AFTER UPDATE ON system_config FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('system_config', NEW.config_key, 'UPDATE',
        JSON_OBJECT('config_key', OLD.config_key, 'config_value', OLD.config_value, 'value_type', OLD.value_type),
        JSON_OBJECT('config_key', NEW.config_key, 'config_value', NEW.config_value, 'value_type', NEW.value_type),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_system_config_after_delete AFTER DELETE ON system_config FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('system_config', OLD.config_key, 'DELETE',
        JSON_OBJECT('config_key', OLD.config_key, 'config_value', OLD.config_value, 'value_type', OLD.value_type),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── campaign_request (proposals and their admin review, D-040, D-042) ───
CREATE TRIGGER trg_campaign_request_after_insert AFTER INSERT ON campaign_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign_request', CAST(NEW.request_id AS CHAR), 'INSERT', NULL,
        JSON_OBJECT('request_id', NEW.request_id, 'user_id', NEW.user_id, 'title', NEW.title,
                    'target_amount', NEW.target_amount, 'organization_name', NEW.organization_name,
                    'registration_no', NEW.registration_no, 'status', NEW.status),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_campaign_request_after_update AFTER UPDATE ON campaign_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign_request', CAST(NEW.request_id AS CHAR), 'UPDATE',
        JSON_OBJECT('request_id', OLD.request_id, 'status', OLD.status, 'review_note', OLD.review_note,
                    'reviewed_by_user_id', OLD.reviewed_by_user_id, 'reviewed_at', OLD.reviewed_at),
        JSON_OBJECT('request_id', NEW.request_id, 'status', NEW.status, 'review_note', NEW.review_note,
                    'reviewed_by_user_id', NEW.reviewed_by_user_id, 'reviewed_at', NEW.reviewed_at),
        CURRENT_USER(), @app_user_id);
END //

CREATE TRIGGER trg_campaign_request_after_delete AFTER DELETE ON campaign_request FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('campaign_request', CAST(OLD.request_id AS CHAR), 'DELETE',
        JSON_OBJECT('request_id', OLD.request_id, 'user_id', OLD.user_id, 'title', OLD.title, 'status', OLD.status),
        NULL, CURRENT_USER(), @app_user_id);
END //

-- ─── bank_transaction (interpretation corrections only, D-031, BR-24) ───
CREATE TRIGGER trg_bank_transaction_after_update AFTER UPDATE ON bank_transaction FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, old_data, new_data, db_user, app_user_id)
    VALUES ('bank_transaction', CAST(NEW.txn_id AS CHAR), 'UPDATE',
        JSON_OBJECT('txn_id', OLD.txn_id, 'txn_type', OLD.txn_type,
                    'intent_id', OLD.intent_id, 'paired_txn_id', OLD.paired_txn_id),
        JSON_OBJECT('txn_id', NEW.txn_id, 'txn_type', NEW.txn_type,
                    'intent_id', NEW.intent_id, 'paired_txn_id', NEW.paired_txn_id,
                    'reason', @audit_reason),
        CURRENT_USER(), @app_user_id);
END //

DELIMITER ;
