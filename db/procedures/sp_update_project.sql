-- db/procedures/sp_update_project.sql : update project metadata/status; budget changes use sp_revise_budget (BR-17).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_update_project;
DELIMITER //
CREATE PROCEDURE sp_update_project(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_project_id    BIGINT UNSIGNED,
    IN p_name          VARCHAR(200),
    IN p_description   TEXT,
    IN p_status        VARCHAR(16)
)
BEGIN
    DECLARE v_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_dup_name    BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Validate input
    IF p_name IS NULL OR CHAR_LENGTH(TRIM(p_name)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Project name is required';
    END IF;
    IF p_status IS NULL OR p_status NOT IN ('PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid project status';
    END IF;

    -- 2. Lock project and update atomically
    START TRANSACTION;
        SELECT campaign_id INTO v_campaign_id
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

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_name = TRUE;
            UPDATE project
            SET name        = TRIM(p_name),
                description = NULLIF(TRIM(p_description), ''),
                status      = p_status
            WHERE project_id = p_project_id;
        END;

        IF v_dup_name THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A project with this name already exists in this campaign';
        END IF;
    COMMIT;
END //
DELIMITER ;
