-- db/procedures/sp_campaign_request.sql : submit and list campaign proposals (D-040). Called by: web_user.
-- Re-runnable.

DROP PROCEDURE IF EXISTS sp_request_campaign;
DROP PROCEDURE IF EXISTS sp_my_campaign_requests;
DELIMITER //
CREATE PROCEDURE sp_request_campaign(
    IN p_actor_user_id BIGINT UNSIGNED, IN p_title VARCHAR(200), IN p_description TEXT,
    IN p_target DECIMAL(15,0), IN p_organization VARCHAR(200),
    IN p_registration VARCHAR(50), IN p_document VARCHAR(500)
)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR 1062
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'REQUEST_PENDING';
    SET @app_user_id = p_actor_user_id;
    INSERT INTO campaign_request (user_id, title, description, target_amount,
                                  organization_name, registration_no, document_url)
    SELECT user_id, p_title, p_description, p_target, p_organization, p_registration, p_document
    FROM user_account WHERE user_id = p_actor_user_id AND status = 'ACTIVE';
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SESSION_EXPIRED';
    END IF;
    SELECT LAST_INSERT_ID() AS id;
END //

CREATE PROCEDURE sp_my_campaign_requests(IN p_actor_user_id BIGINT UNSIGNED)
READS SQL DATA
BEGIN
    SELECT r.request_id AS id, r.title, r.description, r.target_amount AS target, r.status,
           r.organization_name, r.registration_no, r.review_note,
           DATE_FORMAT(r.submitted_at, '%d/%m/%Y %H:%i') AS submitted,
           DATE_FORMAT(r.reviewed_at, '%d/%m/%Y %H:%i') AS reviewed
    FROM campaign_request r JOIN user_account u ON u.user_id = r.user_id
    WHERE r.user_id = p_actor_user_id AND u.status = 'ACTIVE'
    ORDER BY r.request_id DESC;
END //
DELIMITER ;
