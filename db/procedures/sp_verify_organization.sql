-- db/procedures/sp_verify_organization.sql : admin verifies an organization (BR-05, D-033, FR-X02).
-- Called by: web_admin.

DROP PROCEDURE IF EXISTS sp_verify_organization;
DELIMITER //
CREATE PROCEDURE sp_verify_organization(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_org_party_id  BIGINT UNSIGNED
)
BEGIN
    DECLARE v_existing_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_verified_at DATETIME DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can verify organizations';
    END IF;

    -- 2. Lock and verify atomically
    START TRANSACTION;
        SELECT party_id, verified_at
          INTO v_existing_id, v_verified_at
        FROM organization
        WHERE party_id = p_org_party_id
        FOR UPDATE;

        IF v_existing_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Organization not found';
        END IF;
        IF v_verified_at IS NOT NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Organization is already verified';
        END IF;

        UPDATE organization
        SET verified_by_user_id = p_actor_user_id,
            verified_at         = NOW(),
            rejection_reason    = NULL
        WHERE party_id = p_org_party_id;
    COMMIT;
END //
DELIMITER ;
