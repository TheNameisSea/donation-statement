-- db/procedures/sp_add_org_member.sql : add member or update role inside an organization (BR-07, FR-M02).
-- Concurrency: C-12 (locks organization row FOR UPDATE before checking manager count on demotion).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_add_org_member;
DELIMITER //
CREATE PROCEDURE sp_add_org_member(
    IN p_actor_user_id   BIGINT UNSIGNED,
    IN p_org_party_id    BIGINT UNSIGNED,
    IN p_person_party_id BIGINT UNSIGNED,
    IN p_member_role     VARCHAR(16)
)
BEGIN
    DECLARE v_org_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_person_id    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_current_role VARCHAR(16) DEFAULT NULL;
    DECLARE v_mgr_count    INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Validate input
    IF p_member_role IS NULL OR p_member_role NOT IN ('MANAGER', 'MEMBER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid member role';
    END IF;

    -- 2. Lock organization first (L3, C-12)
    START TRANSACTION;
        SELECT party_id INTO v_org_id
        FROM organization
        WHERE party_id = p_org_party_id
        FOR UPDATE;

        IF v_org_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Organization not found';
        END IF;

        IF NOT fn_is_org_manager(p_actor_user_id, p_org_party_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a manager of this organization can manage members';
        END IF;

        SELECT party_id INTO v_person_id
        FROM person
        WHERE party_id = p_person_party_id;

        IF v_person_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Person not found';
        END IF;

        SELECT member_role INTO v_current_role
        FROM org_member
        WHERE org_party_id = p_org_party_id
          AND person_party_id = p_person_party_id
        FOR UPDATE;

        IF v_current_role = 'MANAGER' AND p_member_role = 'MEMBER' THEN
            SELECT COUNT(*) INTO v_mgr_count
            FROM org_member
            WHERE org_party_id = p_org_party_id
              AND member_role = 'MANAGER'
            FOR UPDATE;

            IF v_mgr_count <= 1 THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot demote the last manager of an organization';
            END IF;
        END IF;

        IF v_current_role IS NULL THEN
            INSERT INTO org_member (org_party_id, person_party_id, member_role)
            VALUES (p_org_party_id, p_person_party_id, p_member_role);
        ELSE
            UPDATE org_member
            SET member_role = p_member_role
            WHERE org_party_id = p_org_party_id
              AND person_party_id = p_person_party_id;
        END IF;
    COMMIT;
END //
DELIMITER ;
