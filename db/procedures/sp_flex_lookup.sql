-- db/procedures/sp_flex_lookup.sql : the flex checker's search (FR-P06, BR-40, D-022; task A6 index-friendly form).
-- Finds confirmed donations by exact ref code, or by the start of a donor's name. Never searches or reveals the
-- names of anonymous donors: anonymous intents are excluded before the name is compared, so a search cannot even
-- tell that a named person donated anonymously.
-- Fast on 1M transactions because each branch uses an index: the ref code its UNIQUE key, the name the prefix
-- index idx_party_display_name (db/schema/02_indexes.sql). A substring search (LOCATE / LIKE '%x%') can use no
-- index and scans every donation (docs/design/performance.md, Q8).
-- Called by: web_public (and higher roles via r_public). Re-runnable.

DROP PROCEDURE IF EXISTS sp_flex_lookup;

DELIMITER //

CREATE PROCEDURE sp_flex_lookup(
    IN p_term VARCHAR(150)
)
READS SQL DATA
BEGIN
    DECLARE v_term VARCHAR(150) DEFAULT TRIM(COALESCE(p_term, ''));
    DECLARE v_like VARCHAR(310);

    IF CHAR_LENGTH(v_term) < 2 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Search term must be at least 2 characters';
    END IF;
    -- the term is data, not a pattern: escape LIKE's wildcards
    SET v_like = CONCAT(REPLACE(REPLACE(REPLACE(v_term, '\\', '\\\\'), '%', '\\%'), '_', '\\_'), '%');

    SELECT x.txn_id, x.ref_code, x.donor_display, x.campaign_id, x.campaign_title, x.amount, x.occurred_at
    FROM (
        SELECT f.txn_id, f.ref_code, f.donor_display, f.campaign_id, f.campaign_title, f.amount, f.occurred_at
        FROM v_flex_lookup f
        WHERE f.ref_code = UPPER(v_term)
        UNION
        SELECT bt.txn_id, pi.ref_code, dp.display_name, c.campaign_id, c.title, bt.amount, bt.occurred_at
        FROM party dp
        JOIN user_account ua ON ua.person_party_id = dp.party_id
        JOIN payment_intent pi ON pi.donor_user_id = ua.user_id AND pi.is_anonymous = FALSE
        JOIN bank_transaction bt ON bt.intent_id = pi.intent_id AND bt.txn_type = 'DONATION'
        JOIN campaign c ON c.campaign_id = pi.campaign_id
        WHERE dp.display_name LIKE v_like
          AND dp.party_type = 'PERSON'
    ) x
    ORDER BY x.occurred_at DESC, x.txn_id DESC
    LIMIT 50;
END //

DELIMITER ;
