-- db/procedures/sp_update_user.sql : admin updates a user's system role or status (D-027, FR-X04).
-- Called by: web_admin.

DROP PROCEDURE IF EXISTS sp_update_user;
DELIMITER //
CREATE PROCEDURE sp_update_user(
    IN p_actor_user_id  BIGINT UNSIGNED,
    IN p_target_user_id BIGINT UNSIGNED,
    IN p_role           VARCHAR(16),
    IN p_status         VARCHAR(16)
)
BEGIN
    DECLARE v_existing_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can update users';
    END IF;

    -- 2. Validate input
    IF p_role IS NULL OR p_role NOT IN ('USER', 'AUDITOR', 'ADMIN') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid role';
    END IF;
    IF p_status IS NULL OR p_status NOT IN ('ACTIVE', 'LOCKED', 'DEACTIVATED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid status';
    END IF;
    IF p_target_user_id = p_actor_user_id AND (p_role <> 'ADMIN' OR p_status <> 'ACTIVE') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Admins cannot lock, deactivate, or demote themselves';
    END IF;

    -- 3. Update atomically
    START TRANSACTION;
        SELECT user_id INTO v_existing_id
        FROM user_account
        WHERE user_id = p_target_user_id
        FOR UPDATE;

        IF v_existing_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'User not found';
        END IF;

        UPDATE user_account
        SET role = p_role, status = p_status
        WHERE user_id = p_target_user_id;
    COMMIT;
END //
DELIMITER ;
