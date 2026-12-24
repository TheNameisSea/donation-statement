-- tests/sql/test_flags.sql : red-flag detection and resolution (task A5; docs/design/red-flags.md).
-- Runs after a fresh db/build.sql (which already ran sp_detect_flags once) and after 00_helpers.sql.
-- Flags can't be deleted (BR-38) and sp_resolve_flag commits, so this file can't roll back. It leaves one extra
-- RESOLVED flag on campaign 7 and the same open flags the build produced.
SET time_zone = '+07:00';

-- ─── 1. Each scenario campaign gets exactly its flag (db/seed/README.md) ───
CALL t_assert('flags: build raised exactly the 8 scenario flags',
  (SELECT COUNT(*) FROM flag WHERE status = 'OPEN') = 8);
CALL t_assert('flags: campaign 2 HIGH_RETENTION (holds ~95% 60 days after deadline)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 2 AND flag_type = 'HIGH_RETENTION' AND status = 'OPEN' AND severity = 'HIGH'));
CALL t_assert('flags: campaign 3 REPEATED_EXTENSION (4 extensions > extension_max_count)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 3 AND flag_type = 'REPEATED_EXTENSION' AND status = 'OPEN'));
CALL t_assert('flags: campaign 4 UNEXPLAINED_OUTFLOW (3 outflows)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 4 AND flag_type = 'UNEXPLAINED_OUTFLOW' AND status = 'OPEN'
          AND details LIKE '3 outgoing payment(s)%'));
CALL t_assert('flags: campaign 5 TRANSFER_MISMATCH (transfer to 11 never arrived)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 5 AND flag_type = 'TRANSFER_MISMATCH' AND status = 'OPEN'));
CALL t_assert('flags: campaign 6 BUDGET_PATCHED (project 12 raised after overspending)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 6 AND flag_type = 'BUDGET_PATCHED' AND status = 'OPEN'));
CALL t_assert('flags: campaign 7 HIGH_OVERHEAD (40% operating cost)',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 7 AND flag_type = 'HIGH_OVERHEAD' AND status = 'OPEN'
          AND details LIKE 'Operating cost is 40%'));
CALL t_assert('flags: owner 5 OWNER_HIGH_RETENTION on the party, not on a campaign (D-036)',
  EXISTS (SELECT 1 FROM flag WHERE party_id = 5 AND campaign_id IS NULL AND flag_type = 'OWNER_HIGH_RETENTION' AND status = 'OPEN'));
CALL t_assert('flags: campaign 12 MONEY_AFTER_CLOSE',
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 12 AND flag_type = 'MONEY_AFTER_CLOSE' AND status = 'OPEN'));

-- ─── 2. No false positives ───
CALL t_assert('flags: healthy campaign 1 has no flag (completed transfer to 11, refund, 1% overhead)',
  NOT EXISTS (SELECT 1 FROM flag WHERE campaign_id = 1));
CALL t_assert('flags: campaigns 8 and 9 have no HIGH_RETENTION (money moved out by transfers)',
  NOT EXISTS (SELECT 1 FROM flag WHERE campaign_id IN (8, 9) AND flag_type = 'HIGH_RETENTION'));
CALL t_assert('flags: campaigns 10, 11, 13, 14 have no flag',
  NOT EXISTS (SELECT 1 FROM flag WHERE campaign_id IN (10, 11, 13, 14)));
CALL t_assert('flags: owner 3 gets no owner flag (no internal transfers; campaign 2''s own flag says it)',
  NOT EXISTS (SELECT 1 FROM flag WHERE party_id = 3));
CALL t_assert('flags: owner 26 gets no owner flag (its internal transfer 5 -> 11 is from campaigns not yet past deadline)',
  NOT EXISTS (SELECT 1 FROM flag WHERE party_id = 26));

-- ─── 3. Idempotent: running again raises nothing (BR-37) ───
SET @t_before = (SELECT COUNT(*) FROM flag);
CALL sp_detect_flags();
CALL t_assert('flags: second run raises no duplicates', (SELECT COUNT(*) FROM flag) = @t_before);

-- ─── 4. Resolve: auditor only, valid status, note required ───
SET @t_flag = (SELECT flag_id FROM flag WHERE campaign_id = 7 AND flag_type = 'HIGH_OVERHEAD' AND status = 'OPEN');
SET @t_donor = (SELECT user_id FROM user_account WHERE role = 'USER' AND status = 'ACTIVE' ORDER BY user_id LIMIT 1);
SET @t_auditor = (SELECT user_id FROM user_account WHERE role = 'AUDITOR' AND status = 'ACTIVE' ORDER BY user_id LIMIT 1);
SET @t_admin = (SELECT user_id FROM user_account WHERE role = 'ADMIN' AND status = 'ACTIVE' ORDER BY user_id LIMIT 1);
CALL t_expect_errno('resolve: a donor cannot resolve a flag', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_donor, ', ', @t_flag, ', ''RESOLVED'', ''looks fine'')'));
CALL t_expect_errno('resolve: an admin cannot resolve a flag (auditors are independent)', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_admin, ', ', @t_flag, ', ''RESOLVED'', ''looks fine'')'));
CALL t_expect_errno('resolve: status must be RESOLVED or DISMISSED', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_auditor, ', ', @t_flag, ', ''OPEN'', ''reopen'')'));
CALL t_expect_errno('resolve: a note is required', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_auditor, ', ', @t_flag, ', ''DISMISSED'', ''   '')'));
CALL t_expect_errno('resolve: unknown flag', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_auditor, ', 999999, ''DISMISSED'', ''x'')'));
CALL t_expect_ok('resolve: the auditor dismisses the overhead flag with a note',
  CONCAT('CALL sp_resolve_flag(', @t_auditor, ', ', @t_flag, ', ''DISMISSED'', ''Transport for medical supplies, invoices checked'')'));
CALL t_assert('resolve: flag is DISMISSED with who, when and the note',
  EXISTS (SELECT 1 FROM flag WHERE flag_id = @t_flag AND status = 'DISMISSED' AND resolved_by_user_id = @t_auditor
          AND resolved_at IS NOT NULL AND resolution_note LIKE 'Transport%'));
CALL t_assert('resolve: the change is in the audit log with the MySQL user',
  EXISTS (SELECT 1 FROM audit_log WHERE table_name = 'flag' AND row_pk = CAST(@t_flag AS CHAR) AND action = 'UPDATE'));
CALL t_expect_errno('resolve: a closed flag cannot be resolved again', 1644,
  CONCAT('CALL sp_resolve_flag(', @t_auditor, ', ', @t_flag, ', ''RESOLVED'', ''again'')'));

-- ─── 5. Re-raise rule: not within flag_reopen_days, again afterwards if still true ───
CALL sp_detect_flags();
CALL t_assert('reopen: a dismissed flag is not raised again within flag_reopen_days',
  NOT EXISTS (SELECT 1 FROM flag WHERE campaign_id = 7 AND flag_type = 'HIGH_OVERHEAD' AND status = 'OPEN'));
UPDATE system_config SET config_value = '0' WHERE config_key = 'flag_reopen_days';
CALL sp_detect_flags();
CALL t_assert('reopen: once the window has passed, a condition that is still true is raised again',
  (SELECT COUNT(*) FROM flag WHERE campaign_id = 7 AND flag_type = 'HIGH_OVERHEAD') = 2 AND
  EXISTS (SELECT 1 FROM flag WHERE campaign_id = 7 AND flag_type = 'HIGH_OVERHEAD' AND status = 'OPEN'));
UPDATE system_config SET config_value = '30' WHERE config_key = 'flag_reopen_days';

-- ─── 6. The one-open-flag rule holds even for a direct insert (UNIQUE open_key, BR-37) ───
CALL t_expect_errno('flags: a second OPEN flag of the same type and campaign is rejected', 1062,
  'INSERT INTO flag (campaign_id, flag_type, severity, details) VALUES (2, ''HIGH_RETENTION'', ''HIGH'', ''dup'')');

-- ─── 7. Scheduling and privileges ───
CALL t_assert('event: ev_detect_flags is enabled and runs hourly',
  EXISTS (SELECT 1 FROM information_schema.events WHERE event_schema = DATABASE() AND event_name = 'ev_detect_flags'
          AND status = 'ENABLED' AND interval_value = '1' AND interval_field = 'HOUR'));
CALL t_assert('grants: r_auditor may run sp_resolve_flag and sp_detect_flags; r_user may not',
  (SELECT COUNT(*) FROM mysql.procs_priv WHERE Db = DATABASE() AND User = 'r_auditor'
     AND Routine_name IN ('sp_resolve_flag', 'sp_detect_flags')) = 2 AND
  NOT EXISTS (SELECT 1 FROM mysql.procs_priv WHERE Db = DATABASE() AND User = 'r_user'
     AND Routine_name IN ('sp_resolve_flag', 'sp_detect_flags')));
CALL t_assert('config: every threshold the detector reads exists in system_config',
  (SELECT COUNT(*) FROM system_config WHERE config_key IN ('retention_max_pct', 'retention_grace_days', 'extension_max_count',
     'unexplained_outflow_days', 'transfer_unpaired_days', 'overhead_max_pct', 'flag_reopen_days')) = 7);
