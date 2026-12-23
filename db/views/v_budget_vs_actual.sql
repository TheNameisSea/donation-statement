-- db/views/v_budget_vs_actual.sql : original budget, current budget, actual spending & revisions per project (task B4, FR-P04).
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_budget_vs_actual AS
SELECT pr.project_id,
       pr.campaign_id,
       pr.name,
       pr.description,
       pr.status,
       pr.original_budget,
       COALESCE(lr.new_budget, pr.original_budget)                                        AS current_budget,
       COALESCE(sp.spent, 0)                                                              AS spent,
       COALESCE(lr.new_budget, pr.original_budget) - COALESCE(sp.spent, 0)                AS remaining_budget,
       ROUND(COALESCE(sp.spent, 0) * 100.0 / COALESCE(lr.new_budget, pr.original_budget), 2) AS pct_used,
       COALESCE(rc.revision_count, 0)                                                     AS revision_count
FROM project pr
LEFT JOIN (
    SELECT project_id, new_budget
    FROM (
        SELECT project_id,
               new_budget,
               ROW_NUMBER() OVER (PARTITION BY project_id ORDER BY revised_at DESC, revision_id DESC) AS rn
        FROM budget_revision
    ) ranked
    WHERE rn = 1
) lr ON lr.project_id = pr.project_id
LEFT JOIN (
    SELECT project_id, COUNT(*) AS revision_count
    FROM budget_revision
    GROUP BY project_id
) rc ON rc.project_id = pr.project_id
LEFT JOIN (
    SELECT project_id, SUM(amount) AS spent
    FROM outflow_allocation
    WHERE purpose = 'PROJECT_SPEND'
    GROUP BY project_id
) sp ON sp.project_id = pr.project_id;
