-- db/procedures/sp_revise_budget.sql : append a budget_revision row (BR-17, D-017).
-- Concurrency: C-11 (locks project row FOR UPDATE, reads latest revision with locking read).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_revise_budget;
DELIMITER //
CREATE PROCEDURE sp_revise_budget(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_project_id    BIGINT UNSIGNED,
    IN  p_new_budget    DECIMAL(15,0),
    IN  p_reason        VARCHAR(500),
    OUT p_revision_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_campaign_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_orig_budget  DECIMAL(15,0) DEFAULT NULL;
    DECLARE v_latest_budget DECIMAL(15,0) DEFAULT NULL;
    DECLARE v_old_budget   DECIMAL(15,0) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_revision_id = NULL;

    -- 1. Validate input
    IF p_new_budget IS NULL OR p_new_budget <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New budget must be a positive amount';
    END IF;
    IF p_reason IS NULL OR CHAR_LENGTH(TRIM(p_reason)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A reason is required to revise a budget';
    END IF;

    -- 2. Lock project and read current budget atomically (L2, C-11)
    START TRANSACTION;
        SELECT campaign_id, original_budget
          INTO v_campaign_id, v_orig_budget
        FROM project
        WHERE project_id = p_project_id
        FOR UPDATE;

        IF v_campaign_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Project not found';
        END IF;
        IF NOT fn_can_manage_campaign(p_actor_user_id, v_campaign_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
        END IF;

        SELECT new_budget INTO v_latest_budget
        FROM budget_revision
        WHERE project_id = p_project_id
        ORDER BY revised_at DESC, revision_id DESC
        LIMIT 1
        FOR UPDATE;

        SET v_old_budget = COALESCE(v_latest_budget, v_orig_budget);
        IF p_new_budget = v_old_budget THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New budget must differ from the current budget';
        END IF;

        INSERT INTO budget_revision (project_id, old_budget, new_budget, reason, revised_by_user_id, revised_at)
        VALUES (p_project_id, v_old_budget, p_new_budget, TRIM(p_reason), p_actor_user_id, NOW());
        SET p_revision_id = LAST_INSERT_ID();
    COMMIT;
END //
DELIMITER ;
