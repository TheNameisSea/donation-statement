-- db/views/v_flex_lookup.sql : public donation verification / "flex checker" (task B4, FR-P06, BR-40, D-022).
-- Never reveals names of anonymous donors.
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_flex_lookup AS
SELECT bt.txn_id,
       pi.ref_code,
       CASE WHEN pi.is_anonymous THEN 'Anonymous' ELSE dp.display_name END AS donor_display,
       pi.is_anonymous,
       c.campaign_id,
       c.title                                                             AS campaign_title,
       bt.amount,
       bt.occurred_at
FROM bank_transaction bt
JOIN payment_intent pi ON pi.intent_id = bt.intent_id
JOIN campaign c ON c.campaign_id = pi.campaign_id
JOIN user_account ua ON ua.user_id = pi.donor_user_id
JOIN party dp ON dp.party_id = ua.person_party_id
WHERE bt.txn_type = 'DONATION';
