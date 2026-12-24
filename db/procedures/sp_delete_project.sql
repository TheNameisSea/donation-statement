-- db/procedures/sp_delete_project.sql : delete a project with no allocations or budget revisions (BR-18).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_delete_project;
DELIMITER //
CREATE PROCEDURE sp_delete_project(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_project_id    BIGINT UNSIGNED
)
BEGIN
    DECLARE v_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_cnt         INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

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
        SELECT COUNT(*) INTO v_cnt
        FROM outflow_allocation
        WHERE project_id = p_project_id
        FOR UPDATE;
        IF v_cnt > 0 THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot delete a project that has outflow allocations';
        END IF;
        IF EXISTS (SELECT 1 FROM budget_revision WHERE project_id = p_project_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot delete a project that has budget revision history';
        END IF;

        DELETE FROM project WHERE project_id = p_project_id;
    COMMIT;
END //
DELIMITER ;
