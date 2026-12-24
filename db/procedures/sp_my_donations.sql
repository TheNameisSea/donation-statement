-- db/procedures/sp_my_donations.sql : list a donor's own intents and confirmed donations, including anonymous ones (D-022, FR-D04).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_my_donations;
DELIMITER //
CREATE PROCEDURE sp_my_donations(
    IN p_actor_user_id BIGINT UNSIGNED
)
BEGIN
    IF NOT fn_is_active_user(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active user can view their donations';
    END IF;

    SELECT pi.intent_id,
           pi.ref_code,
           pi.campaign_id,
           c.title AS campaign_title,
           pi.expected_amount,
           pi.is_anonymous,
           pi.created_at,
           pi.expires_at,
           CASE
               WHEN bt.txn_id IS NOT NULL THEN 'MATCHED'
               WHEN pi.expires_at < NOW() THEN 'EXPIRED'
               ELSE 'PENDING'
           END AS derived_status,
           bt.txn_id,
           bt.amount AS confirmed_amount,
           bt.occurred_at AS confirmed_at
    FROM payment_intent pi
    JOIN campaign c ON c.campaign_id = pi.campaign_id
    LEFT JOIN bank_transaction bt ON bt.intent_id = pi.intent_id
    WHERE pi.donor_user_id = p_actor_user_id
    ORDER BY pi.created_at DESC, pi.intent_id DESC;
END //
DELIMITER ;
