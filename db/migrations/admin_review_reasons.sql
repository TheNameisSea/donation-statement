-- Run once from the repository root on an existing installation.
-- New installations already include these columns in db/build.sql.
USE donation_statement;
SET NAMES utf8mb4;
ALTER TABLE organization ADD COLUMN rejection_reason VARCHAR(500) NULL;
ALTER TABLE monitored_bank_account ADD COLUMN rejection_reason VARCHAR(500) NULL;
ALTER TABLE campaign_request ADD COLUMN review_note VARCHAR(500) NULL;

SOURCE db/views/v_web_management.sql;
SOURCE db/procedures/sp_campaign_request.sql;
SOURCE db/procedures/sp_web_management.sql;
SOURCE db/procedures/sp_verify_bank_account.sql;
SOURCE db/procedures/sp_verify_organization.sql;

-- Replacing stored procedures removes their per-routine grants.
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_workspace TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_organization TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_request_campaign TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_campaign_requests TO 'r_user';
GRANT SELECT ON donation_statement.v_admin_accounts TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_organizations TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_review_campaign_request TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_reject_verification TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_verify_bank_account TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_verify_organization TO 'r_admin';
