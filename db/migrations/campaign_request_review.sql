-- db/migrations/campaign_request_review.sql : D-042 follow-ups on an existing installation (task S2).
-- Run once from the repository root after admin_review_reasons.sql and organization_memberships.sql:
--   mysql -u root -p donation_statement -e "source db/migrations/campaign_request_review.sql"
-- New installations already include all of this in db/build.sql.
USE donation_statement;
SET NAMES utf8mb4;

-- 1. Who reviewed a proposal and when.
ALTER TABLE campaign_request
    ADD COLUMN reviewed_by_user_id BIGINT UNSIGNED NULL AFTER submitted_at,
    ADD COLUMN reviewed_at DATETIME NULL AFTER reviewed_by_user_id;

-- Proposals decided before this migration have no recorded reviewer. Attribute them to the first admin at the
-- submission time, and say so in the note, so the new CHECKs hold without inventing a silent history.
UPDATE campaign_request
SET reviewed_by_user_id = (SELECT MIN(user_id) FROM user_account WHERE role = 'ADMIN'),
    reviewed_at = submitted_at,
    review_note = COALESCE(review_note, 'Reviewed before reviewer tracking (migration)')
WHERE status <> 'PENDING' AND reviewed_by_user_id IS NULL;

ALTER TABLE campaign_request
    ADD CONSTRAINT fk_campaign_request_reviewed_by FOREIGN KEY (reviewed_by_user_id) REFERENCES user_account(user_id),
    ADD CONSTRAINT chk_campaign_request_review CHECK (
        (status = 'PENDING') = (reviewed_by_user_id IS NULL) AND (status = 'PENDING') = (reviewed_at IS NULL)),
    ADD CONSTRAINT chk_campaign_request_not_self CHECK (reviewed_by_user_id IS NULL OR reviewed_by_user_id <> user_id),
    ADD CONSTRAINT chk_campaign_request_review_after CHECK (reviewed_at IS NULL OR reviewed_at >= submitted_at),
    ADD CONSTRAINT chk_campaign_request_reject_note CHECK (status <> 'REJECTED' OR review_note IS NOT NULL),
    ADD CONSTRAINT chk_campaign_request_org CHECK ((organization_name IS NULL) = (registration_no IS NULL)),
    ADD CONSTRAINT chk_campaign_request_url CHECK (document_url IS NULL OR document_url LIKE 'http://%' OR document_url LIKE 'https://%');

-- 2. A rejection reason only exists while the item is unverified.
UPDATE organization SET rejection_reason = NULL WHERE verified_at IS NOT NULL AND rejection_reason IS NOT NULL;
UPDATE monitored_bank_account SET rejection_reason = NULL WHERE verified_at IS NOT NULL AND rejection_reason IS NOT NULL;
ALTER TABLE organization
    ADD CONSTRAINT chk_organization_rejection CHECK (verified_at IS NULL OR rejection_reason IS NULL);
ALTER TABLE monitored_bank_account
    ADD CONSTRAINT chk_monitored_bank_account_rejection CHECK (verified_at IS NULL OR rejection_reason IS NULL);

-- 3. Procedures, views and audit triggers used by the current web app.
SOURCE db/views/v_campaign_balance.sql;
SOURCE db/views/v_campaign_visibility.sql;
SOURCE db/views/v_web_management.sql;
SOURCE db/procedures/sp_flex_lookup.sql;
SOURCE db/procedures/sp_campaign_request.sql;
SOURCE db/procedures/sp_web_management.sql;
SOURCE db/triggers/trg_audit_log.sql;
SOURCE db/triggers/trg_append_only.sql;       -- audit_log accepts changes across a year boundary (error 1748)

-- Replacing stored procedures removes their per-routine grants.
GRANT EXECUTE ON PROCEDURE donation_statement.sp_request_campaign TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_campaign_requests TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_workspace TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_organization TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_review_campaign_request TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_reject_verification TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_proposals TO 'r_admin';
GRANT SELECT ON donation_statement.v_campaign_visibility TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_flex_lookup TO 'r_public';
