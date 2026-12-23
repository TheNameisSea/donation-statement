-- db/procedures/sp_create_project.sql : create a sub-budget project inside a campaign (BR-16, FR-M05).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_create_project;
DELIMITER //
CREATE PROCEDURE sp_create_project(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_campaign_id   BIGINT UNSIGNED,
    IN  p_name          VARCHAR(200),
    IN  p_description   TEXT,
    IN  p_budget        DECIMAL(15,0),
    OUT p_project_id    BIGINT UNSIGNED
)
BEGIN
    DECLARE v_status   VARCHAR(16) DEFAULT NULL;
    DECLARE v_dup_name BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_project_id = NULL;

    -- 1. Validate input & permission
    IF p_name IS NULL OR CHAR_LENGTH(TRIM(p_name)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Project name is required';
    END IF;
    IF p_budget IS NULL OR p_budget <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Budget must be a positive amount';
    END IF;
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
    END IF;

    -- 2. Lock campaign and insert project atomically
    START TRANSACTION;
        SELECT status INTO v_status
        FROM campaign
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;

        IF v_status IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
        END IF;
        IF v_status IN ('CLOSED', 'CANCELLED') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot add projects to a closed or cancelled campaign';
        END IF;

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_name = TRUE;
            INSERT INTO project (campaign_id, name, description, original_budget)
            VALUES (p_campaign_id, TRIM(p_name), NULLIF(TRIM(p_description), ''), p_budget);
            SET p_project_id = LAST_INSERT_ID();
        END;

        IF v_dup_name THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A project with this name already exists in this campaign';
        END IF;
    COMMIT;
END //
DELIMITER ;
