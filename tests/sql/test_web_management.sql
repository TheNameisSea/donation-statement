-- tests/sql/test_web_management.sql : admin review of proposals and verifications (D-040, D-042, task S2),
-- and the statement page's visibility view. Runs after a fresh db/build.sql and 00_helpers.sql; adds data.
-- Seed users: 1 admin, 2 auditor, 10 donor (an.nguyen), 11 donor. Org 28 and bank account 13 are unverified.
SET time_zone = '+07:00';

-- ─── Visibility view (statement page, performance.md §7) ───
CALL t_assert('web: v_campaign_visibility has the same status and verification as v_campaign_balance',
  (SELECT COUNT(*) FROM v_campaign_visibility) = (SELECT COUNT(*) FROM v_campaign_balance) AND
  NOT EXISTS (SELECT 1 FROM v_campaign_balance b LEFT JOIN v_campaign_visibility v ON v.campaign_id = b.campaign_id
              WHERE v.campaign_id IS NULL OR v.status <> b.status OR v.is_account_verified <> b.is_account_verified));

-- ─── Proposal review records who and when (D-042) ───
CALL sp_request_campaign(10, 'S2 test proposal A', 'Test', 5000000, NULL, NULL, NULL);
SET @req_a = (SELECT MAX(request_id) FROM campaign_request WHERE user_id = 10);
CALL sp_request_campaign(10, 'S2 test proposal B', 'Test', 7000000, NULL, NULL, NULL);
SET @req_b = (SELECT MAX(request_id) FROM campaign_request WHERE user_id = 10);

CALL t_assert('web: a new proposal is PENDING with no reviewer',
  (SELECT status = 'PENDING' AND reviewed_by_user_id IS NULL AND reviewed_at IS NULL
   FROM campaign_request WHERE request_id = @req_a));
CALL t_expect_errno('web: a user cannot submit the same pending proposal twice (C-19)', 1644,
  "CALL sp_request_campaign(10, 'S2 test proposal A', 'Again', 5000000, NULL, NULL, NULL)");
CALL t_expect_errno('web: only an admin can review a proposal', 1644,
  CONCAT('CALL sp_review_campaign_request(2, ', @req_a, ", 'APPROVED', NULL)"));
CALL t_expect_errno('web: a rejection needs a note', 1644,
  CONCAT('CALL sp_review_campaign_request(1, ', @req_b, ", 'REJECTED', '   ')"));

CALL t_expect_ok('web: admin approves a proposal',
  CONCAT('CALL sp_review_campaign_request(1, ', @req_a, ", 'APPROVED', NULL)"));
CALL t_assert('web: the approval stores the reviewer and the time',
  (SELECT status = 'APPROVED' AND reviewed_by_user_id = 1 AND reviewed_at IS NOT NULL AND reviewed_at >= submitted_at
   FROM campaign_request WHERE request_id = @req_a));
CALL t_assert('web: the approval is in audit_log with the admin as app user',
  EXISTS (SELECT 1 FROM audit_log WHERE table_name = 'campaign_request' AND row_pk = CAST(@req_a AS CHAR)
          AND action = 'UPDATE' AND app_user_id = 1
          AND JSON_UNQUOTE(JSON_EXTRACT(new_data, '$.status')) = 'APPROVED'
          AND JSON_EXTRACT(new_data, '$.reviewed_by_user_id') = 1));
CALL t_assert('web: the proposal submission is in audit_log',
  EXISTS (SELECT 1 FROM audit_log WHERE table_name = 'campaign_request' AND row_pk = CAST(@req_a AS CHAR)
          AND action = 'INSERT' AND app_user_id = 10));
CALL t_expect_errno('web: a decided proposal cannot be reviewed again (C-18)', 1644,
  CONCAT('CALL sp_review_campaign_request(1, ', @req_a, ", 'REJECTED', 'Changed my mind')"));
CALL t_assert('web: v_admin_proposals shows the reviewer name',
  (SELECT reviewer_name = (SELECT p.display_name FROM user_account u JOIN party p ON p.party_id = u.person_party_id
                           WHERE u.user_id = 1)
   FROM v_admin_proposals WHERE request_id = @req_a));

CALL t_expect_ok('web: admin rejects a proposal with a note',
  CONCAT('CALL sp_review_campaign_request(1, ', @req_b, ", 'REJECTED', 'Missing documents')"));
CALL t_assert('web: the rejection stores reviewer, time and note',
  (SELECT status = 'REJECTED' AND reviewed_by_user_id = 1 AND reviewed_at IS NOT NULL AND review_note = 'Missing documents'
   FROM campaign_request WHERE request_id = @req_b));

-- ─── CHECKs hold even for writes that bypass the procedures ───
CALL t_expect_errno('web: CHECK - a decided proposal must name its reviewer', 3819,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, status) VALUES (11, 'x', 'x', 1, 'APPROVED')");
CALL t_expect_errno('web: CHECK - a pending proposal cannot have a reviewer', 3819,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, reviewed_by_user_id, reviewed_at)
   VALUES (11, 'x', 'x', 1, 1, NOW())");
CALL t_expect_errno('web: CHECK - nobody reviews their own proposal', 3819,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, status, reviewed_by_user_id, reviewed_at)
   VALUES (1, 'x', 'x', 1, 'APPROVED', 1, NOW())");
CALL t_expect_errno('web: CHECK - a rejected proposal has a note', 3819,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, status, reviewed_by_user_id, reviewed_at)
   VALUES (11, 'x', 'x', 1, 'REJECTED', 1, NOW())");
CALL t_expect_errno('web: CHECK - review time is not before submission', 3819,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, submitted_at, status, reviewed_by_user_id, reviewed_at)
   VALUES (11, 'x', 'x', 1, '2026-12-20', 'APPROVED', 1, '2026-12-19')");
CALL t_expect_errno('web: FK - the reviewer must be an existing user', 1452,
  "INSERT INTO campaign_request (user_id, title, description, target_amount, status, reviewed_by_user_id, reviewed_at)
   VALUES (11, 'x', 'x', 1, 'APPROVED', 999999, NOW())");

-- ─── A rejection reason exists only while unverified (D-042) ───
CALL t_expect_errno('web: CHECK - a verified organization has no rejection reason', 3819,
  "UPDATE organization SET rejection_reason = 'x' WHERE party_id = 25");
CALL t_expect_errno('web: CHECK - a verified bank account has no rejection reason', 3819,
  "UPDATE monitored_bank_account SET rejection_reason = 'x' WHERE account_id = 1");

CALL t_expect_ok('web: admin rejects the unverified bank account 13 with a reason',
  "CALL sp_reject_verification(1, 'BANK', 13, 'Holder name does not match')");
CALL t_expect_errno('web: a rejected item cannot be rejected again', 1644,
  "CALL sp_reject_verification(1, 'BANK', 13, 'Again')");
CALL t_expect_ok('web: the rejected account can still be verified later',
  'CALL sp_verify_bank_account(1, 13)');
CALL t_assert('web: verifying clears the rejection reason',
  (SELECT verified_at IS NOT NULL AND rejection_reason IS NULL FROM monitored_bank_account WHERE account_id = 13));
CALL t_expect_errno('web: a verified account cannot be rejected (C-20)', 1644,
  "CALL sp_reject_verification(1, 'BANK', 13, 'Too late')");

CALL t_expect_ok('web: admin rejects the unverified organization 28 with a reason',
  "CALL sp_reject_verification(1, 'ORGANIZATION', 28, 'Registration number not found')");
CALL t_assert('web: the organization keeps its reason and stays unverified',
  (SELECT verified_at IS NULL AND rejection_reason = 'Registration number not found'
   FROM organization WHERE party_id = 28));
CALL t_expect_errno('web: only an admin can reject a verification', 1644,
  "CALL sp_reject_verification(2, 'ORGANIZATION', 28, 'x')");
