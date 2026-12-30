-- db/procedures/sp_get_my_profile.sql : the logged-in user's own profile, for the web session (C1). Read-only.
-- Called by: web_user (r_user). Returns one row, or none if the account is gone or not ACTIVE (the app then logs out).
-- Re-runnable.

DROP PROCEDURE IF EXISTS sp_get_my_profile;
DELIMITER //
CREATE PROCEDURE sp_get_my_profile(IN p_actor_user_id BIGINT UNSIGNED)
READS SQL DATA
BEGIN
    SELECT u.user_id AS id, p.display_name AS name, u.email, u.role, u.person_party_id,
           EXISTS (SELECT 1 FROM org_member m WHERE m.person_party_id = u.person_party_id) AS is_org_member,
           EXISTS (SELECT 1 FROM org_member m WHERE m.person_party_id = u.person_party_id
                   AND m.member_role = 'MANAGER') AS is_manager,
           fn_is_authorized(u.user_id) AS is_authorized
    FROM user_account u
    JOIN party p ON p.party_id = u.person_party_id
    WHERE u.user_id = p_actor_user_id AND u.status = 'ACTIVE';
END //
DELIMITER ;
