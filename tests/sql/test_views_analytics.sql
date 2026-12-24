-- tests/sql/test_views_analytics.sql : tests for B4 views, report_daily_campaign, analytics & recursive trace.
-- Expects a fresh db/build.sql (with seed data + initial sp_refresh_reports(NULL)).

-- ───────────────────── 1. Core view sanity & reconciliation ─────────────────────
CALL t_assert('v_campaign_balance matches live bank_transaction sums for all campaigns',
    (SELECT COUNT(*) FROM (
        SELECT cb.campaign_id
        FROM v_campaign_balance cb
        LEFT JOIN (
            SELECT mba.campaign_id,
                   SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE 0 END) AS rcv,
                   SUM(CASE WHEN bt.direction = 'OUT' THEN bt.amount ELSE 0 END) AS out_amt
            FROM bank_transaction bt
            JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
            GROUP BY mba.campaign_id
        ) live ON live.campaign_id = cb.campaign_id
        WHERE cb.received <> COALESCE(live.rcv, 0)
           OR cb.total_out <> COALESCE(live.out_amt, 0)
           OR cb.held <> COALESCE(live.rcv, 0) - COALESCE(live.out_amt, 0)
    ) diff) = 0);

CALL t_assert('v_public_statement row count equals bank_transaction row count',
    (SELECT COUNT(*) FROM v_public_statement) = (SELECT COUNT(*) FROM bank_transaction));

-- BR-40: anonymous donors are never exposed by name
CALL t_assert('v_public_statement masks every anonymous donation as Anonymous',
    (SELECT COUNT(*)
     FROM v_public_statement vs
     JOIN bank_transaction bt ON bt.txn_id = vs.txn_id
     LEFT JOIN payment_intent pi ON pi.intent_id = bt.intent_id
     WHERE (bt.txn_type = 'ANONYMOUS_IN' OR (bt.txn_type = 'DONATION' AND pi.is_anonymous = TRUE))
       AND vs.donor_display <> 'Anonymous') = 0);

CALL t_assert('v_flex_lookup masks every anonymous donation as Anonymous',
    (SELECT COUNT(*)
     FROM v_flex_lookup
     WHERE is_anonymous = TRUE AND donor_display <> 'Anonymous') = 0);

CALL t_assert('v_outflow_status matches OUTFLOW count in bank_transaction',
    (SELECT COUNT(*) FROM v_outflow_status)
    = (SELECT COUNT(*) FROM bank_transaction WHERE txn_type = 'OUTFLOW'));

CALL t_assert('v_budget_vs_actual row count equals project row count',
    (SELECT COUNT(*) FROM v_budget_vs_actual) = (SELECT COUNT(*) FROM project));

CALL t_assert('v_campaign_history row count equals extensions + revisions',
    (SELECT COUNT(*) FROM v_campaign_history)
    = (SELECT COUNT(*) FROM campaign_period_history) + (SELECT COUNT(*) FROM budget_revision));

CALL t_assert('v_owner_retention covers every campaign owner party',
    (SELECT COUNT(*) FROM v_owner_retention)
    = (SELECT COUNT(DISTINCT owner_party_id) FROM campaign));

-- ───────────────────── 2. Summary table matches live aggregation (C-17) ─────────────────────
CALL sp_refresh_reports(NULL);
CALL t_assert('report_daily_campaign total_in matches bank_transaction sum',
    (SELECT COALESCE(SUM(total_in), 0) FROM report_daily_campaign)
    = (SELECT COALESCE(SUM(amount), 0) FROM bank_transaction WHERE direction = 'IN'));
CALL t_assert('report_daily_campaign total_out matches bank_transaction sum',
    (SELECT COALESCE(SUM(total_out), 0) FROM report_daily_campaign)
    = (SELECT COALESCE(SUM(amount), 0) FROM bank_transaction WHERE direction = 'OUT'));

-- ───────────────────── 3. Read & analytics procedures ─────────────────────
CALL t_expect_ok('sp_trace_donation succeeds for campaign 8 (8->9->10 chain)',
    'CALL sp_trace_donation(8)');
CALL t_expect_ok('sp_report_totals DAILY succeeds',
    'CALL sp_report_totals(''DAILY'', NULL, 1)');
CALL t_expect_ok('sp_report_totals MONTHLY succeeds',
    'CALL sp_report_totals(''MONTHLY'', NULL, NULL)');
CALL t_expect_ok('sp_report_totals YEARLY succeeds',
    'CALL sp_report_totals(''YEARLY'', NULL, NULL)');
CALL t_expect_errno('sp_report_totals rejects invalid granularity', 1644,
    'CALL sp_report_totals(''HOURLY'', NULL, NULL)');
CALL t_expect_ok('sp_campaign_running_balance succeeds for campaign 1',
    'CALL sp_campaign_running_balance(1)');
CALL t_expect_ok('sp_rankings succeeds for all years',
    'CALL sp_rankings(NULL)');
CALL t_expect_ok('sp_my_donations succeeds for donor 12',
    'CALL sp_my_donations(12)');
-- Intent ids come from sp_create_payment_intent during the seed replay, so look the owner up instead of hard-coding it.
SET @t_owner = (SELECT donor_user_id FROM payment_intent WHERE intent_id = 1);
SET @t_other = (SELECT MIN(user_id) FROM user_account WHERE user_id BETWEEN 10 AND 23 AND user_id <> @t_owner);  -- plain donors, no managed campaigns
CALL t_expect_errno('sp_get_intent_status rejects unrelated user', 1644,
    CONCAT('CALL sp_get_intent_status(', @t_other, ', 1)'));
CALL t_expect_ok('sp_get_intent_status succeeds for the intent owner',
    CONCAT('CALL sp_get_intent_status(', @t_owner, ', 1)'));
CALL t_expect_ok('sp_get_kyc_detail succeeds for admin (user 1)',
    'CALL sp_get_kyc_detail(1, 1)');
CALL t_expect_errno('sp_get_kyc_detail rejects non-admin (user 10)', 1644,
    'CALL sp_get_kyc_detail(10, 1)');
CALL t_expect_errno('sp_update_config rejects non-admin (user 10)', 1644,
    'CALL sp_update_config(10, ''retention_max_pct'', ''25'')');
CALL t_expect_errno('sp_update_config rejects non-numeric INT value', 1644,
    'CALL sp_update_config(1, ''extension_max_count'', ''abc'')');
