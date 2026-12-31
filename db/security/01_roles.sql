-- db/security/01_roles.sql : least-privilege MySQL roles and grants (task B3, D-026, BR-22, BR-42).
-- Procedures and views execute with DEFINER rights (SQL SECURITY DEFINER), so application roles
-- receive only SELECT on views and EXECUTE on procedures — NEVER direct table access.
-- Must run AFTER all views and procedures are created. Re-runnable.

CREATE ROLE IF NOT EXISTS
    'r_public',
    'r_user',
    'r_auditor',
    'r_admin',
    'r_webhook',
    'r_readonly';

-- Reset grants so re-running never leaves stale privileges
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'r_public', 'r_user', 'r_auditor', 'r_admin', 'r_webhook', 'r_readonly';

-- ───────────────────── r_public (unauthenticated web visitors) ─────────────────────
GRANT SELECT ON donation_statement.v_campaign_balance    TO 'r_public';
GRANT SELECT ON donation_statement.v_campaign_visibility TO 'r_public';   -- S2
GRANT SELECT ON donation_statement.v_public_statement    TO 'r_public';
GRANT SELECT ON donation_statement.v_outflow_status      TO 'r_public';
GRANT SELECT ON donation_statement.v_flex_lookup         TO 'r_public';
GRANT SELECT ON donation_statement.v_budget_vs_actual    TO 'r_public';
GRANT SELECT ON donation_statement.v_campaign_history    TO 'r_public';
GRANT SELECT ON donation_statement.v_owner_retention     TO 'r_public';
GRANT SELECT ON donation_statement.v_flags_open_public   TO 'r_public';
GRANT SELECT ON donation_statement.v_organization_list   TO 'r_public';
GRANT SELECT ON donation_statement.v_public_allocations TO 'r_public';
GRANT SELECT ON donation_statement.v_public_evidence TO 'r_public';

GRANT EXECUTE ON PROCEDURE donation_statement.sp_register_user            TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_login                    TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_trace_donation           TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_report_totals            TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_campaign_running_balance TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_rankings                 TO 'r_public';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_flex_lookup              TO 'r_public';   -- A6

-- ───────────────────── r_user (logged-in donor / authorized person / org manager) ─────────────────────
GRANT 'r_public' TO 'r_user';
GRANT SELECT ON donation_statement.v_banks TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_workspace TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_organization TO 'r_user';

GRANT EXECUTE ON PROCEDURE donation_statement.sp_submit_kyc            TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_create_organization   TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_add_org_member        TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_remove_org_member     TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_create_campaign       TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_campaign       TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_activate_campaign     TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_extend_period         TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_close_campaign        TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_cancel_campaign       TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_delete_campaign       TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_create_project        TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_project        TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_delete_project        TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_revise_budget         TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_create_payment_intent TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_get_my_profile         TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_request_campaign       TO 'r_user';  -- D-040
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_campaign_requests   TO 'r_user';  -- D-040
GRANT EXECUTE ON PROCEDURE donation_statement.sp_allocate_outflow      TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_allocation     TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_delete_allocation     TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_add_evidence          TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_delete_evidence       TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_get_intent_status     TO 'r_user';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_my_donations          TO 'r_user';

-- ───────────────────── r_auditor (independent reviewer) ─────────────────────
GRANT 'r_public' TO 'r_auditor';

GRANT SELECT ON donation_statement.v_flags_open TO 'r_auditor';
GRANT SELECT ON donation_statement.v_audit_log  TO 'r_auditor';

GRANT EXECUTE ON PROCEDURE donation_statement.sp_correct_transaction TO 'r_auditor';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_get_intent_status   TO 'r_auditor';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_resolve_flag TO 'r_auditor';   -- A5
GRANT EXECUTE ON PROCEDURE donation_statement.sp_detect_flags TO 'r_auditor';   -- A5: "check now"

-- ───────────────────── r_admin (platform operator — still NO direct table writes) ─────────────────────
GRANT 'r_user' TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_users TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_config TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_kyc TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_proposals TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_accounts TO 'r_admin';
GRANT SELECT ON donation_statement.v_admin_organizations TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_reject_verification TO 'r_admin';
GRANT SELECT ON donation_statement.v_pending_intents TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_review_campaign_request TO 'r_admin';

GRANT SELECT ON donation_statement.v_flags_open TO 'r_admin';
GRANT SELECT ON donation_statement.v_audit_log  TO 'r_admin';

GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_user         TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_get_kyc_detail      TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_review_kyc          TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_revoke_kyc          TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_verify_organization TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_verify_bank_account TO 'r_admin';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_update_config       TO 'r_admin';

-- ───────────────────── r_webhook (bank feed — ingestion ONLY, BR-22) ─────────────────────
GRANT EXECUTE ON PROCEDURE donation_statement.sp_ingest_bank_event TO 'r_webhook';

-- ───────────────────── r_readonly (human analysts / reporting tools) ─────────────────────
GRANT 'r_public' TO 'r_readonly';

GRANT SELECT ON donation_statement.v_flags_open          TO 'r_readonly';
GRANT SELECT ON donation_statement.v_audit_log           TO 'r_readonly';
GRANT SELECT ON donation_statement.report_daily_campaign TO 'r_readonly';
