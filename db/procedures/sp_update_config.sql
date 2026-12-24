-- db/procedures/sp_update_config.sql : admin updates red-flag / system thresholds (BR-39, FR-X05).
-- Called by: web_admin ONLY.

DROP PROCEDURE IF EXISTS sp_update_config;
DELIMITER //
CREATE PROCEDURE sp_update_config(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_config_key    VARCHAR(64),
    IN p_config_value  VARCHAR(255)
)
BEGIN
    DECLARE v_type VARCHAR(16) DEFAULT NULL;
    DECLARE v_val  VARCHAR(255);
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can update system config';
    END IF;

    SET v_val = TRIM(COALESCE(p_config_value, ''));
    IF v_val = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Config value is required';
    END IF;

    START TRANSACTION;
        SELECT value_type INTO v_type
        FROM system_config
        WHERE config_key = p_config_key
        FOR UPDATE;

        IF v_type IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config key not found';
        END IF;

        IF v_type = 'INT' AND NOT REGEXP_LIKE(v_val, '^-?[0-9]+$') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config value must be an integer';
        END IF;
        IF v_type = 'DECIMAL' AND NOT REGEXP_LIKE(v_val, '^-?[0-9]+(\\.[0-9]+)?$') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config value must be a decimal number';
        END IF;

        UPDATE system_config
        SET config_value       = v_val,
            updated_by_user_id = p_actor_user_id,
            updated_at         = NOW()
        WHERE config_key = p_config_key;
    COMMIT;
END //
DELIMITER ;
