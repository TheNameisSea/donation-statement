-- db/views/v_campaign_history.sql : merged timeline of period extensions and budget revisions (task B4, FR-P04, FR-P05).
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_campaign_history AS
SELECT h.campaign_id,
       'PERIOD_EXTENSION'                                                     AS event_type,
       h.history_id                                                           AS source_id,
       h.changed_at                                                           AS event_time,
       CONCAT('Collect end: ', h.old_collect_end, ' -> ', h.new_collect_end,
              '; Disburse: ', h.old_disburse_deadline, ' -> ', h.new_disburse_deadline) AS summary,
       CONCAT(h.old_collect_end, ' / ', h.old_disburse_deadline)              AS old_value,
       CONCAT(h.new_collect_end, ' / ', h.new_disburse_deadline)              AS new_value,
       h.reason,
       p.display_name                                                         AS changed_by_name
FROM campaign_period_history h
JOIN user_account ua ON ua.user_id = h.changed_by_user_id
JOIN party p ON p.party_id = ua.person_party_id

UNION ALL

SELECT pr.campaign_id,
       'BUDGET_REVISION'                                                      AS event_type,
       br.revision_id                                                         AS source_id,
       br.revised_at                                                          AS event_time,
       CONCAT('Project "', pr.name, '": ', br.old_budget, ' -> ', br.new_budget, ' VND') AS summary,
       CAST(br.old_budget AS CHAR)                                            AS old_value,
       CAST(br.new_budget AS CHAR)                                            AS new_value,
       br.reason,
       p.display_name                                                         AS changed_by_name
FROM budget_revision br
JOIN project pr ON pr.project_id = br.project_id
JOIN user_account ua ON ua.user_id = br.revised_by_user_id
JOIN party p ON p.party_id = ua.person_party_id;
