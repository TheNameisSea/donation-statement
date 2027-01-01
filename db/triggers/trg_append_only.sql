-- db/triggers/trg_append_only.sql : block UPDATE/DELETE on append-only history tables and DELETE on flag/kyc_request (D-006, BR-13, BR-17, BR-38, BR-43).
-- Re-runnable.

DROP TRIGGER IF EXISTS trg_campaign_period_history_before_update;
DROP TRIGGER IF EXISTS trg_campaign_period_history_before_delete;
DROP TRIGGER IF EXISTS trg_budget_revision_before_update;
DROP TRIGGER IF EXISTS trg_budget_revision_before_delete;
DROP TRIGGER IF EXISTS trg_audit_log_before_insert;
DROP TRIGGER IF EXISTS trg_audit_log_before_update;
DROP TRIGGER IF EXISTS trg_audit_log_before_delete;
DROP TRIGGER IF EXISTS trg_flag_before_delete;
DROP TRIGGER IF EXISTS trg_kyc_request_before_delete;

DELIMITER //

CREATE TRIGGER trg_campaign_period_history_before_update
BEFORE UPDATE ON campaign_period_history
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'campaign_period_history is append-only and cannot be updated';
END //

CREATE TRIGGER trg_campaign_period_history_before_delete
BEFORE DELETE ON campaign_period_history
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'campaign_period_history is append-only and cannot be deleted';
END //

CREATE TRIGGER trg_budget_revision_before_update
BEFORE UPDATE ON budget_revision
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'budget_revision is append-only and cannot be updated';
END //

CREATE TRIGGER trg_budget_revision_before_delete
BEFORE DELETE ON budget_revision
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'budget_revision is append-only and cannot be deleted';
END //

-- audit_log is partitioned by YEAR(changed_at). Without this trigger MySQL picks the partition when an audit trigger
-- first runs in a connection and keeps that choice, so a connection that writes in two different years fails with
-- error 1748 (the seed replay, or a pooled web connection open over New Year). Assigning the partition column in a
-- BEFORE INSERT trigger makes MySQL choose the partition for every row. The value itself does not change.
CREATE TRIGGER trg_audit_log_before_insert
BEFORE INSERT ON audit_log
FOR EACH ROW
BEGIN
    SET NEW.changed_at = COALESCE(NEW.changed_at, NOW());
END //

CREATE TRIGGER trg_audit_log_before_update
BEFORE UPDATE ON audit_log
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'audit_log is append-only and cannot be updated';
END //

CREATE TRIGGER trg_audit_log_before_delete
BEFORE DELETE ON audit_log
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'audit_log is append-only and cannot be deleted';
END //

CREATE TRIGGER trg_flag_before_delete
BEFORE DELETE ON flag
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Flags cannot be deleted; resolve or dismiss them instead';
END //

CREATE TRIGGER trg_kyc_request_before_delete
BEFORE DELETE ON kyc_request
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'KYC request history cannot be deleted';
END //

DELIMITER ;
