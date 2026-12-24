-- db/triggers/trg_campaign_status.sql : enforce forward-only campaign status transitions (BR-12).
-- Allowed: DRAFT -> ACTIVE, DRAFT -> CANCELLED, ACTIVE -> CLOSED, ACTIVE -> CANCELLED (or unchanged).
-- Re-runnable.

DROP TRIGGER IF EXISTS trg_campaign_before_update;

DELIMITER //

CREATE TRIGGER trg_campaign_before_update
BEFORE UPDATE ON campaign
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        IF NOT (
            (OLD.status = 'DRAFT'  AND NEW.status IN ('ACTIVE', 'CANCELLED')) OR
            (OLD.status = 'ACTIVE' AND NEW.status IN ('CLOSED', 'CANCELLED'))
        ) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid campaign status transition (status may only move forward)';
        END IF;
    END IF;
END //

DELIMITER ;
