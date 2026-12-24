-- db/procedures/sp_remove_org_member.sql : remove a member from an organization (BR-07, FR-M02).
-- Concurrency: C-12 (locks organization row FOR UPDATE before counting managers).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_remove_org_member;
DELIMITER //
CREATE PROCEDURE sp_remove_org_member(
    IN p_actor_user_id   BIGINT UNSIGNED,
    IN p_org_party_id    BIGINT UNSIGNED,
    IN p_person_party_id BIGINT UNSIGNED
)
BEGIN
    DECLARE v_org_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_current_role VARCHAR(16) DEFAULT NULL;
    DECLARE v_mgr_count    INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Lock organization first (L3, C-12)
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

        SELECT member_role INTO v_current_role
        FROM org_member
        WHERE org_party_id = p_org_party_id
          AND person_party_id = p_person_party_id
        FOR UPDATE;

        IF v_current_role IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Member not found in this organization';
        END IF;

        IF v_current_role = 'MANAGER' THEN
            SELECT COUNT(*) INTO v_mgr_count
            FROM org_member
            WHERE org_party_id = p_org_party_id
              AND member_role = 'MANAGER'
            FOR UPDATE;

            IF v_mgr_count <= 1 THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot remove the last manager of an organization';
            END IF;
        END IF;

        DELETE FROM org_member
        WHERE org_party_id = p_org_party_id
          AND person_party_id = p_person_party_id;
    COMMIT;
END //
DELIMITER ;
