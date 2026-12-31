-- db/views/v_campaign_visibility.sql : is a campaign's statement public? (task S2, docs/design/performance.md §7).
-- The statement page only needs the campaign status and whether its bank account is verified. Joining
-- v_campaign_balance for that adds up every transaction, allocation and flag of every campaign on each page load;
-- this view reads one campaign row and one account row through their keys.
-- Same values as v_campaign_balance.status / is_account_verified. Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_campaign_visibility AS
SELECT c.campaign_id,
       c.status,
       (mba.verified_at IS NOT NULL) AS is_account_verified
FROM campaign c
JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id;
