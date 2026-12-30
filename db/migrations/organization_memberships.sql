-- Run from the repository root after admin_review_reasons.sql on existing databases.
USE donation_statement;
SET NAMES utf8mb4;
SOURCE db/procedures/sp_get_my_profile.sql;
SOURCE db/procedures/sp_web_management.sql;
GRANT EXECUTE ON PROCEDURE donation_statement.sp_get_my_profile TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_workspace TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_organization TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_review_campaign_request TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_reject_verification TO 'r_admin';
