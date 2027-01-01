-- tests/sql/test_triggers.sql : tests for B2 triggers (immutability, append-only, caps, status, audit log).
-- Expects a fresh db/build.sql (with seed data). Uses errno 1644 (SQLSTATE '45000') for SIGNAL checks.

SET @app_user_id = 2;

-- ───────────────────── 1. Bank facts immutable (BR-24, D-006) ─────────────────────
SET @sample_txn = (SELECT txn_id FROM bank_transaction WHERE txn_type = 'DONATION' ORDER BY txn_id LIMIT 1);
SET @sample_out = (SELECT txn_id FROM bank_transaction WHERE txn_type = 'OUTFLOW' ORDER BY txn_id LIMIT 1);
SET @sample_in_other = (SELECT txn_id FROM bank_transaction WHERE account_id = 2 AND txn_type IN ('DONATION', 'ANONYMOUS_IN') ORDER BY txn_id LIMIT 1);
SET @sample_camp1_proj = (SELECT project_id FROM project WHERE campaign_id = 1 ORDER BY project_id LIMIT 1);
SET @sample_camp2_proj = (SELECT project_id FROM project WHERE campaign_id = 2 ORDER BY project_id LIMIT 1);

CALL t_expect_errno('cannot DELETE bank_transaction even as root', 1644,
    CONCAT('DELETE FROM bank_transaction WHERE txn_id = ', @sample_txn));
CALL t_expect_errno('cannot UPDATE bank_transaction.amount', 1644,
    CONCAT('UPDATE bank_transaction SET amount = amount + 1 WHERE txn_id = ', @sample_txn));
CALL t_expect_errno('cannot UPDATE bank_transaction.content', 1644,
    CONCAT('UPDATE bank_transaction SET content = ''tampered'' WHERE txn_id = ', @sample_txn));
CALL t_expect_errno('cannot UPDATE bank_transaction.occurred_at', 1644,
    CONCAT('UPDATE bank_transaction SET occurred_at = NOW() WHERE txn_id = ', @sample_txn));

-- Valid correction of interpretation IS allowed and produces an audit_log row
SET @audit_before_bt = (SELECT COUNT(*) FROM audit_log WHERE table_name = 'bank_transaction');
SET @old_intent = (SELECT intent_id FROM bank_transaction WHERE txn_id = @sample_txn);
SET @audit_reason = 'trigger test unlink';
CALL t_expect_ok('auditor correction of intent_id/txn_type allowed by trigger',
    CONCAT('UPDATE bank_transaction SET txn_type = ''ANONYMOUS_IN'', intent_id = NULL WHERE txn_id = ', @sample_txn));
CALL t_assert('bank_transaction correction wrote audit_log row',
    (SELECT COUNT(*) FROM audit_log WHERE table_name = 'bank_transaction') = @audit_before_bt + 1);
-- Restore original link so later tests see seeded state
SET @audit_reason = 'trigger test restore';
UPDATE bank_transaction SET txn_type = 'DONATION', intent_id = @old_intent WHERE txn_id = @sample_txn;

-- ───────────────────── 2. Append-only history tables ─────────────────────
SET @hist_id = (SELECT history_id FROM campaign_period_history ORDER BY history_id LIMIT 1);
SET @rev_id  = (SELECT revision_id FROM budget_revision ORDER BY revision_id LIMIT 1);
SET @log_id  = (SELECT log_id FROM audit_log ORDER BY log_id LIMIT 1);
SET @kyc_id  = (SELECT request_id FROM kyc_request ORDER BY request_id LIMIT 1);

CALL t_expect_errno('cannot UPDATE campaign_period_history', 1644,
    CONCAT('UPDATE campaign_period_history SET reason = ''hack'' WHERE history_id = ', @hist_id));
CALL t_expect_errno('cannot DELETE campaign_period_history', 1644,
    CONCAT('DELETE FROM campaign_period_history WHERE history_id = ', @hist_id));
CALL t_expect_errno('cannot UPDATE budget_revision', 1644,
    CONCAT('UPDATE budget_revision SET reason = ''hack'' WHERE revision_id = ', @rev_id));
CALL t_expect_errno('cannot DELETE budget_revision', 1644,
    CONCAT('DELETE FROM budget_revision WHERE revision_id = ', @rev_id));
CALL t_expect_errno('cannot UPDATE audit_log', 1644,
    CONCAT('UPDATE audit_log SET row_pk = ''0'' WHERE log_id = ', @log_id));
CALL t_expect_errno('cannot DELETE audit_log', 1644,
    CONCAT('DELETE FROM audit_log WHERE log_id = ', @log_id));
CALL t_expect_errno('cannot DELETE kyc_request', 1644,
    CONCAT('DELETE FROM kyc_request WHERE request_id = ', @kyc_id));

INSERT INTO flag (campaign_id, flag_type, severity, details, status)
VALUES (1, 'HIGH_OVERHEAD', 'LOW', 'Trigger test flag', 'OPEN');
SET @test_flag_id = LAST_INSERT_ID();
CALL t_expect_errno('cannot DELETE flag', 1644,
    CONCAT('DELETE FROM flag WHERE flag_id = ', @test_flag_id));
UPDATE flag SET status = 'DISMISSED', resolved_by_user_id = 2, resolved_at = NOW(), resolution_note = 'Cleanup trigger test'
WHERE flag_id = @test_flag_id;

-- ───────────────────── 3. Outflow allocation & evidence rules (BR-29..BR-34) ─────────────────────
-- Find an outflow on campaign 1 with no allocations yet (or create a clean test campaign)
SET @camp_trig_out_acct = (SELECT account_id FROM monitored_bank_account WHERE campaign_id = 1);
SET @out_c1 = (SELECT txn_id FROM bank_transaction WHERE account_id = @camp_trig_out_acct AND txn_type = 'OUTFLOW' ORDER BY txn_id LIMIT 1);
SET @out_c1_amt = (SELECT amount FROM bank_transaction WHERE txn_id = @out_c1);

CALL t_expect_errno('allocation trigger rejects non-OUTFLOW txn', 1644,
    CONCAT('INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id) VALUES (', @sample_txn, ', ''OPERATING_COST'', 1000, 1)'));
CALL t_expect_errno('allocation trigger rejects cross-campaign project', 1644,
    CONCAT('INSERT INTO outflow_allocation (txn_id, purpose, project_id, amount, created_by_user_id) VALUES (', @out_c1, ', ''PROJECT_SPEND'', ', @sample_camp2_proj, ', 1000, 1)'));
CALL t_expect_errno('allocation trigger rejects over-allocation', 1644,
    CONCAT('INSERT INTO outflow_allocation (txn_id, purpose, amount, created_by_user_id) VALUES (', @out_c1, ', ''OPERATING_COST'', ', @out_c1_amt + 1, ', 1)'));
CALL t_expect_errno('allocation trigger rejects cross-campaign refund', 1644,
    CONCAT('INSERT INTO outflow_allocation (txn_id, purpose, refunded_txn_id, amount, created_by_user_id) VALUES (', @out_c1, ', ''REFUND'', ', @sample_in_other, ', 1000, 1)'));

CALL t_expect_errno('evidence trigger rejects non-OUTFLOW txn', 1644,
    CONCAT('INSERT INTO evidence (txn_id, evidence_type, url, uploaded_by_user_id) VALUES (', @sample_txn, ', ''INVOICE'', ''https://files.example.com/x.pdf'', 1)'));

-- ───────────────────── 4. Campaign status forward-only (BR-12) ─────────────────────
-- Seeded campaign 12 is CLOSED, campaign 14 is CANCELLED, campaign 1 is ACTIVE
CALL t_expect_errno('campaign trigger blocks ACTIVE -> DRAFT', 1644,
    'UPDATE campaign SET status = ''DRAFT'', activated_at = NULL WHERE campaign_id = 1');
CALL t_expect_errno('campaign trigger blocks CLOSED -> ACTIVE', 1644,
    'UPDATE campaign SET status = ''ACTIVE'', closed_at = NULL WHERE campaign_id = 12');
CALL t_expect_errno('campaign trigger blocks CANCELLED -> ACTIVE', 1644,
    'UPDATE campaign SET status = ''ACTIVE'', closed_at = NULL WHERE campaign_id = 14');

-- ───────────────────── 5. Audit log coverage & redaction (BR-43) ─────────────────────
SET @aud_before = (SELECT COUNT(*) FROM audit_log WHERE table_name = 'system_config');
UPDATE system_config SET config_value = '30' WHERE config_key = 'retention_max_pct';
CALL t_assert('audit_log records UPDATE on system_config with @app_user_id',
    (SELECT COUNT(*) FROM audit_log WHERE table_name = 'system_config') = @aud_before + 1
    AND (SELECT app_user_id = 2 FROM audit_log WHERE table_name = 'system_config' ORDER BY log_id DESC LIMIT 1));
CALL t_assert('audit_log never leaks password_hash for user_account',
    (SELECT COUNT(*) FROM audit_log
     WHERE table_name = 'user_account'
       AND (JSON_CONTAINS_PATH(COALESCE(new_data, JSON_OBJECT()), 'one', '$.password_hash')
            OR JSON_CONTAINS_PATH(COALESCE(new_data, JSON_OBJECT()), 'one', '$.password_salt'))) = 0);

-- One connection that writes in two different years (error 1748 without trg_audit_log_before_insert).
SET @log_before = (SELECT COALESCE(MAX(log_id), 0) FROM audit_log);
SET SESSION timestamp = UNIX_TIMESTAMP('2026-12-31 23:59:00');
UPDATE system_config SET config_value = '31' WHERE config_key = 'retention_max_pct';
SET SESSION timestamp = UNIX_TIMESTAMP('2027-01-01 00:01:00');
UPDATE system_config SET config_value = '30' WHERE config_key = 'retention_max_pct';
SET SESSION timestamp = DEFAULT;
CALL t_assert('audit_log accepts changes from one connection in two different years',
    (SELECT COUNT(DISTINCT YEAR(changed_at)) FROM audit_log WHERE log_id > @log_before) = 2);
