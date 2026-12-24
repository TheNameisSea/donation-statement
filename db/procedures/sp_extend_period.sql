-- db/procedures/sp_extend_period.sql : change collect_end / disburse_deadline and append history (BR-13, D-014).
-- Concurrency: C-10 (locks campaign row FOR UPDATE before reading old dates).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_extend_period;
DELIMITER //
CREATE PROCEDURE sp_extend_period(
    IN  p_actor_user_id       BIGINT UNSIGNED,
    IN  p_campaign_id         BIGINT UNSIGNED,
    IN  p_new_collect_end     DATE,
    IN  p_new_disburse_deadline DATE,
    IN  p_reason              VARCHAR(500),
    OUT p_history_id          BIGINT UNSIGNED
)
BEGIN
    DECLARE v_status       VARCHAR(16) DEFAULT NULL;
    DECLARE v_collect_start DATE DEFAULT NULL;
    DECLARE v_old_end      DATE DEFAULT NULL;
    DECLARE v_old_disburse DATE DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_history_id = NULL;

    -- 1. Validate input & permission
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
    END IF;
    IF p_reason IS NULL OR CHAR_LENGTH(TRIM(p_reason)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A reason is required to extend campaign dates';
    END IF;
    IF p_new_collect_end IS NULL OR p_new_disburse_deadline IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New dates are required';
    END IF;

    -- 2. Lock campaign row and check rules on locked data (L2, C-10)
    START TRANSACTION;
        SELECT status, collect_start, collect_end, disburse_deadline
          INTO v_status, v_collect_start, v_old_end, v_old_disburse
        FROM campaign
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;

        IF v_status IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
        END IF;
        IF v_status NOT IN ('DRAFT', 'ACTIVE') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only draft or active campaigns can be extended';
        END IF;
        IF p_new_collect_end = v_old_end AND p_new_disburse_deadline = v_old_disburse THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'At least one date must change';
        END IF;
        IF (p_new_collect_end <> v_old_end AND p_new_collect_end < CURDATE())
           OR (p_new_disburse_deadline <> v_old_disburse AND p_new_disburse_deadline < CURDATE()) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot move a changed date into the past';
        END IF;
        IF v_collect_start > p_new_collect_end OR p_new_collect_end > p_new_disburse_deadline THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid campaign dates: collect_start <= collect_end <= disburse_deadline required';
        END IF;

        UPDATE campaign
        SET collect_end       = p_new_collect_end,
            disburse_deadline = p_new_disburse_deadline
        WHERE campaign_id = p_campaign_id;

        INSERT INTO campaign_period_history (
            campaign_id, old_collect_end, new_collect_end,
            old_disburse_deadline, new_disburse_deadline,
            reason, changed_by_user_id, changed_at
        ) VALUES (
            p_campaign_id, v_old_end, p_new_collect_end,
            v_old_disburse, p_new_disburse_deadline,
            TRIM(p_reason), p_actor_user_id, NOW()
        );
        SET p_history_id = LAST_INSERT_ID();
    COMMIT;
END //
DELIMITER ;
