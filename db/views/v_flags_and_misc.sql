-- db/views/v_flags_and_misc.sql : open flags (public summary + auditor details), organization list, and auditor log view (task B4).
-- Re-runnable.

-- Public summary of open flags (omits internal detail strings)
CREATE OR REPLACE VIEW v_flags_open_public AS
SELECT f.flag_id,
       f.campaign_id,
       c.title        AS campaign_title,
       f.party_id,
       p.display_name AS party_name,
       f.flag_type,
       f.severity,
       f.created_at
FROM flag f
LEFT JOIN campaign c ON c.campaign_id = f.campaign_id
LEFT JOIN party p ON p.party_id = f.party_id
WHERE f.status = 'OPEN';

-- Auditor / admin detailed open flags view
CREATE OR REPLACE VIEW v_flags_open AS
SELECT f.flag_id,
       f.campaign_id,
       c.title        AS campaign_title,
       f.party_id,
       p.display_name AS party_name,
       f.flag_type,
       f.severity,
       f.details,
       f.status,
       f.created_at
FROM flag f
LEFT JOIN campaign c ON c.campaign_id = f.campaign_id
LEFT JOIN party p ON p.party_id = f.party_id
WHERE f.status = 'OPEN';

-- Public organization list
CREATE OR REPLACE VIEW v_organization_list AS
SELECT o.party_id                     AS org_party_id,
       o.legal_name,
       o.registration_no,
       o.address,
       o.contact_email,
       (o.verified_at IS NOT NULL)    AS is_verified,
       o.verified_at,
       COALESCE(mc.member_count, 0)   AS member_count
FROM organization o
LEFT JOIN (
    SELECT org_party_id, COUNT(*) AS member_count
    FROM org_member
    GROUP BY org_party_id
) mc ON mc.org_party_id = o.party_id;

-- Auditor / admin audit log view
CREATE OR REPLACE VIEW v_audit_log AS
SELECT a.log_id,
       a.table_name,
       a.row_pk,
       a.action,
       a.old_data,
       a.new_data,
       a.db_user,
       a.app_user_id,
       p.display_name AS actor_name,
       a.changed_at
FROM audit_log a
LEFT JOIN user_account ua ON ua.user_id = a.app_user_id
LEFT JOIN party p ON p.party_id = ua.person_party_id;
