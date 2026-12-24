-- tests/sql/test_procedures.sql : tests for B1 helper functions and core stored procedures.
-- Expects a fresh db/build.sql (with seed data). Re-runnable after a fresh build.
-- Uses MYSQL_ERRNO = 1644 (ER_SIGNAL_EXCEPTION) for SQLSTATE '45000' business-rule errors,
-- so typos (e.g. 1064 / 1305) never masquerade as passing tests.

SET SESSION block_encryption_mode = 'aes-256-cbc';
SET @aes_key     = COALESCE(@aes_key, UNHEX(SHA2('test-only-local-key-not-a-secret', 256)));
SET @hash_pepper = COALESCE(@hash_pepper, 'test-only-local-pepper');

-- ───────────────────── 1. Crypto & helper functions ─────────────────────
SET @enc_sample = fn_encrypt('001200009999');
CALL t_assert('fn_encrypt produces non-plaintext ciphertext',
    @enc_sample IS NOT NULL AND @enc_sample <> '001200009999');
CALL t_assert('fn_encrypt uses random IV (two encryptions differ)',
    fn_encrypt('001200009999') <> @enc_sample);
CALL t_assert('fn_decrypt round-trips fn_encrypt',
    fn_decrypt(@enc_sample) = '001200009999');
CALL t_assert('fn_hash_id normalizes whitespace and hyphens',
    fn_hash_id(' 001-200 009999 ') = fn_hash_id('001200009999'));
CALL t_assert('fn_config_int reads intent_ttl_minutes',
    fn_config_int('intent_ttl_minutes') = 30);
CALL t_expect_errno('fn_config_int rejects missing key', 1644,
    'SELECT fn_config_int(''does_not_exist'')');
CALL t_assert('fn_is_admin true for seeded admin (user 1)', fn_is_admin(1));
CALL t_assert('fn_is_admin false for donor (user 10)', NOT fn_is_admin(10));
CALL t_assert('fn_is_auditor true for seeded auditor (user 2)', fn_is_auditor(2));
CALL t_assert('fn_is_authorized true for KOL 3', fn_is_authorized(3));
CALL t_assert('fn_is_authorized false for donor 10', NOT fn_is_authorized(10));
CALL t_assert('fn_can_manage_campaign true for org 25 manager (user 6) on campaign 1',
    fn_can_manage_campaign(6, 1));
CALL t_assert('fn_can_manage_campaign false for donor 10 on campaign 1',
    NOT fn_can_manage_campaign(10, 1));

-- ───────────────────── 2. Accounts ─────────────────────
CALL t_expect_ok('sp_register_user creates new account',
    'CALL sp_register_user(''Test Person One'', ''Test One'', ''b1.test1@example.com'', ''StrongPass!1'', @u1, @p1)');
CALL t_assert('sp_register_user returns user_id and party_id', @u1 IS NOT NULL AND @p1 IS NOT NULL);
CALL t_expect_errno('sp_register_user rejects duplicate email', 1644,
    'CALL sp_register_user(''Dup Person'', ''Dup'', ''B1.TEST1@example.com'', ''StrongPass!1'', @ux, @px)');
CALL t_expect_errno('sp_register_user rejects short password', 1644,
    'CALL sp_register_user(''Short Pw'', ''Short'', ''b1.short@example.com'', ''1234'', @ux, @px)');

CALL t_expect_ok('sp_login succeeds for new account',
    'CALL sp_login(''b1.test1@example.com'', ''StrongPass!1'', @lu, @lp, @lr, @la)');
CALL t_assert('sp_login returns expected role and not yet authorized',
    @lu = @u1 AND @lr = 'USER' AND @la = FALSE);
CALL t_expect_errno('sp_login rejects wrong password', 1644,
    'CALL sp_login(''b1.test1@example.com'', ''WrongPass!1'', @lu2, @lp2, @lr2, @la2)');
CALL t_expect_errno('sp_login rejects locked seeded user 24', 1644,
    'CALL sp_login(''huy.ta@example.com'', ''Demo@2026'', @lu2, @lp2, @lr2, @la2)');

CALL t_expect_errno('sp_update_user rejects non-admin caller', 1644,
    'CALL sp_update_user(@u1, 10, ''AUDITOR'', ''ACTIVE'')');
CALL t_expect_errno('sp_update_user blocks admin self-lockout', 1644,
    'CALL sp_update_user(1, 1, ''ADMIN'', ''LOCKED'')');
CALL t_expect_ok('sp_update_user locks and re-activates user',
    'CALL sp_update_user(1, @u1, ''USER'', ''LOCKED'')');
CALL t_expect_errno('sp_login rejects newly locked account', 1644,
    'CALL sp_login(''b1.test1@example.com'', ''StrongPass!1'', @lu2, @lp2, @lr2, @la2)');
CALL sp_update_user(1, @u1, 'USER', 'ACTIVE');

-- ───────────────────── 3. KYC ─────────────────────
CALL t_expect_ok('sp_submit_kyc succeeds with encrypted ID',
    'CALL sp_submit_kyc(@u1, DATE ''1996-01-15'', ''0909111222'', ''079096009999'', ''https://files.example.com/kyc/b1-1.jpg'', @k1)');
CALL t_assert('sp_submit_kyc stores encrypted national_id and hash',
    (SELECT national_id_enc IS NOT NULL AND national_id_hash = fn_hash_id('079096009999')
     FROM person WHERE party_id = @p1));
CALL t_expect_errno('sp_submit_kyc rejects second pending KYC request', 1644,
    'CALL sp_submit_kyc(@u1, DATE ''1996-01-15'', ''0909111222'', ''079096009999'', ''https://files.example.com/kyc/b1-2.jpg'', @k2)');

CALL t_expect_errno('sp_review_kyc rejects non-admin', 1644,
    'CALL sp_review_kyc(@u1, @k1, ''APPROVED'', NULL)');
CALL t_expect_errno('sp_review_kyc requires note when rejecting', 1644,
    'CALL sp_review_kyc(1, @k1, ''REJECTED'', ''   '')');
CALL t_expect_ok('sp_review_kyc approves request',
    'CALL sp_review_kyc(1, @k1, ''APPROVED'', ''Verified OK'')');
CALL t_assert('user becomes authorized after KYC approval', fn_is_authorized(@u1));
CALL t_expect_errno('sp_review_kyc rejects already decided request', 1644,
    'CALL sp_review_kyc(1, @k1, ''REJECTED'', ''Too late'')');

CALL t_expect_errno('sp_revoke_kyc requires reason', 1644,
    'CALL sp_revoke_kyc(1, @k1, '''')');
CALL t_expect_ok('sp_revoke_kyc revokes approved KYC',
    'CALL sp_revoke_kyc(1, @k1, ''Document expired'')');
CALL t_assert('user no longer authorized after revocation', NOT fn_is_authorized(@u1));

-- Re-submit and re-approve so @u1 can test organizations & campaigns
CALL sp_submit_kyc(@u1, DATE '1996-01-15', '0909111222', '079096009999', 'https://files.example.com/kyc/b1-3.jpg', @k_re);
CALL sp_review_kyc(1, @k_re, 'APPROVED', 'Renewed');

-- Register second user to test org membership and duplicate national ID
CALL sp_register_user('Test Person Two', 'Test Two', 'b1.test2@example.com', 'StrongPass!2', @u2, @p2);
CALL t_expect_errno('sp_submit_kyc rejects duplicate national ID belonging to another person', 1644,
    'CALL sp_submit_kyc(@u2, DATE ''1997-02-02'', ''0909111333'', ''079-096-009999'', ''https://files.example.com/kyc/b1-dup.jpg'', @kdup)');

-- ───────────────────── 4. Organizations ─────────────────────
CALL t_expect_errno('sp_create_organization rejects unauthorized user', 1644,
    'CALL sp_create_organization(@u2, ''Unauthorized Org'', ''REG-B1-UNAUTH'', NULL, NULL, @ox)');
CALL t_expect_ok('sp_create_organization succeeds for authorized user',
    'CALL sp_create_organization(@u1, ''B1 Test Foundation'', ''REG-B1-0001'', ''123 Test St'', ''org@example.com'', @org1)');
CALL t_assert('creator becomes first MANAGER',
    (SELECT member_role = 'MANAGER' FROM org_member WHERE org_party_id = @org1 AND person_party_id = @p1));
CALL t_expect_errno('sp_remove_org_member blocks removing last manager', 1644,
    'CALL sp_remove_org_member(@u1, @org1, @p1)');
CALL t_expect_errno('sp_add_org_member blocks demoting last manager', 1644,
    'CALL sp_add_org_member(@u1, @org1, @p1, ''MEMBER'')');
CALL t_expect_ok('sp_add_org_member adds MEMBER',
    'CALL sp_add_org_member(@u1, @org1, @p2, ''MEMBER'')');
CALL t_expect_ok('sp_remove_org_member removes non-manager',
    'CALL sp_remove_org_member(@u1, @org1, @p2)');
CALL t_expect_errno('sp_verify_organization rejects non-admin', 1644,
    'CALL sp_verify_organization(@u1, @org1)');
CALL t_expect_ok('sp_verify_organization succeeds for admin',
    'CALL sp_verify_organization(1, @org1)');

-- ───────────────────── 5. Campaigns & projects ─────────────────────
SET @d_start = CURDATE() - INTERVAL 1 DAY;
SET @d_end   = CURDATE() + INTERVAL 30 DAY;
SET @d_disb  = CURDATE() + INTERVAL 60 DAY;

CALL t_expect_errno('sp_create_campaign rejects reused bank account', 1644,
    'CALL sp_create_campaign(@u1, @p1, ''Bad Acct'', NULL, 1000000, @d_start, @d_end, @d_disb, ''970436'', ''1031000001'', ''TEST'', @cx, @ax)');
CALL t_expect_ok('sp_create_campaign creates DRAFT campaign A and account',
    'CALL sp_create_campaign(@u1, @org1, ''B1 Campaign A'', ''Desc A'', 10000000, @d_start, @d_end, @d_disb, ''970436'', ''9900000001'', ''B1 CAMP A'', @campA, @acctA)');
CALL t_expect_ok('sp_create_campaign creates DRAFT campaign B and account',
    'CALL sp_create_campaign(@u1, @p1, ''B1 Campaign B'', ''Desc B'', 10000000, @d_start, @d_end, @d_disb, ''970422'', ''9900000002'', ''B1 CAMP B'', @campB, @acctB)');
CALL t_expect_ok('sp_create_campaign creates disposable DRAFT campaign C',
    'CALL sp_create_campaign(@u1, @p1, ''B1 Campaign C'', ''Delete me'', 5000000, @d_start, @d_end, @d_disb, ''970407'', ''9900000003'', ''B1 CAMP C'', @campC, @acctC)');

CALL t_expect_errno('sp_activate_campaign fails before bank account verification', 1644,
    'CALL sp_activate_campaign(@u1, @campA)');
CALL t_expect_ok('sp_verify_bank_account verifies account A',
    'CALL sp_verify_bank_account(1, @acctA)');
CALL t_expect_ok('sp_verify_bank_account verifies account B',
    'CALL sp_verify_bank_account(1, @acctB)');
CALL t_expect_ok('sp_activate_campaign activates campaign A',
    'CALL sp_activate_campaign(@u1, @campA)');
CALL t_expect_ok('sp_activate_campaign activates campaign B',
    'CALL sp_activate_campaign(@u1, @campB)');
CALL t_expect_ok('sp_update_campaign updates title and description',
    'CALL sp_update_campaign(@u1, @campA, ''B1 Campaign A Updated'', ''New Desc'', 12000000)');
CALL t_expect_errno('sp_extend_period rejects blank reason', 1644,
    'CALL sp_extend_period(@u1, @campA, @d_end + INTERVAL 5 DAY, @d_disb + INTERVAL 5 DAY, '''', @h1)');
CALL t_expect_ok('sp_extend_period extends dates and appends history',
    'CALL sp_extend_period(@u1, @campA, @d_end + INTERVAL 5 DAY, @d_disb + INTERVAL 5 DAY, ''Need more time'', @h1)');
CALL t_assert('campaign_period_history row inserted',
    (SELECT COUNT(*) = 1 FROM campaign_period_history WHERE history_id = @h1 AND campaign_id = @campA));
CALL t_expect_ok('sp_delete_campaign deletes unused DRAFT campaign C',
    'CALL sp_delete_campaign(@u1, @campC)');
CALL t_assert('campaign C removed', (SELECT COUNT(*) = 0 FROM campaign WHERE campaign_id = @campC));
CALL t_expect_errno('sp_delete_campaign rejects ACTIVE campaign A', 1644,
    'CALL sp_delete_campaign(@u1, @campA)');

-- Projects
CALL t_expect_ok('sp_create_project creates project 1',
    'CALL sp_create_project(@u1, @campA, ''Clean Water'', ''Wells'', 4000000, @projA1)');
CALL t_expect_ok('sp_create_project creates disposable project 2',
    'CALL sp_create_project(@u1, @campA, ''Temp Project'', NULL, 1000000, @projA2)');
CALL t_expect_ok('sp_create_project creates project in campaign B',
    'CALL sp_create_project(@u1, @campB, ''Books B'', NULL, 3000000, @projB1)');
CALL t_expect_errno('sp_create_project rejects duplicate name in same campaign', 1644,
    'CALL sp_create_project(@u1, @campA, ''Clean Water'', NULL, 500000, @px)');
CALL t_expect_ok('sp_update_project updates status',
    'CALL sp_update_project(@u1, @projA1, ''Clean Water'', ''Wells v2'', ''IN_PROGRESS'')');
CALL t_expect_ok('sp_revise_budget appends revision',
    'CALL sp_revise_budget(@u1, @projA1, 5000000, ''Material price increased'', @rev1)');
CALL t_assert('budget_revision records old and new budget',
    (SELECT old_budget = 4000000 AND new_budget = 5000000 FROM budget_revision WHERE revision_id = @rev1));
CALL t_expect_errno('sp_delete_project blocks project with budget revision history', 1644,
    'CALL sp_delete_project(@u1, @projA1)');
CALL t_expect_ok('sp_delete_project deletes clean project 2',
    'CALL sp_delete_project(@u1, @projA2)');

-- ───────────────────── 6. Intents & bank ingestion ─────────────────────
CALL t_expect_ok('sp_create_payment_intent creates valid intent',
    'CALL sp_create_payment_intent(@u2, @campA, 500000, FALSE, @int1, @ref1, @exp1)');
CALL t_assert('ref_code matches DN + 8 hex chars', REGEXP_LIKE(@ref1, '^DN[0-9A-F]{8}$', 'c'));

SET @now_ts = NOW();
-- 6a. DONATION with wrong (higher) bank amount (D-004)
CALL sp_ingest_bank_event('B1FT001', '970436', '9900000001', 'IN', 750000,
    CONCAT('Ung ho ', @ref1, ' cam on'), '970415', '1111222233', 'DONOR TWO', @now_ts, @res1, @txn1);
CALL t_assert('ingest DONATION creates row at bank amount',
    @res1 = 'CREATED' AND (SELECT txn_type = 'DONATION' AND amount = 750000 AND intent_id = @int1 FROM bank_transaction WHERE txn_id = @txn1));

-- 6b. Duplicate webhook delivery (C-01, D-005)
CALL sp_ingest_bank_event('B1FT001', '970436', '9900000001', 'IN', 750000,
    CONCAT('Ung ho ', @ref1, ' cam on'), '970415', '1111222233', 'DONOR TWO', @now_ts, @res1_dup, @txn1_dup);
CALL t_assert('ingest duplicate returns DUPLICATE with same txn_id',
    @res1_dup = 'DUPLICATE' AND @txn1_dup = @txn1);

-- 6c. Missing ref code -> ANONYMOUS_IN
CALL sp_ingest_bank_event('B1FT002', '970436', '9900000001', 'IN', 250000,
    'Chuyen tien ung ho quen ghi ma', '970418', '2222333344', 'ANON GUEST', @now_ts, @res2, @txn2);
CALL t_assert('ingest missing ref code becomes ANONYMOUS_IN',
    @res2 = 'CREATED' AND (SELECT txn_type = 'ANONYMOUS_IN' AND intent_id IS NULL FROM bank_transaction WHERE txn_id = @txn2));

-- 6d. Expired intent -> ANONYMOUS_IN, intent unmatched
CALL sp_create_payment_intent(@u2, @campA, 300000, FALSE, @int_exp, @ref_exp, @exp_dummy);
CALL sp_ingest_bank_event('B1FT003', '970436', '9900000001', 'IN', 300000,
    CONCAT('Late ', @ref_exp), '970418', '2222333344', 'LATE DONOR', @exp_dummy + INTERVAL 10 MINUTE, @res3, @txn3);
CALL t_assert('ingest expired intent becomes ANONYMOUS_IN',
    @res3 = 'CREATED' AND (SELECT txn_type = 'ANONYMOUS_IN' AND intent_id IS NULL FROM bank_transaction WHERE txn_id = @txn3));

-- 6e. Transfer pair order 1: OUT arrives first, IN arrives second (pairs IN -> OUT)
CALL sp_ingest_bank_event('B1FT004', '970436', '9900000001', 'OUT', 200000,
    'Transfer A to B', '970422', '9900000002', 'B1 CAMP B', @now_ts, @res4, @txn4);
CALL sp_ingest_bank_event('B1FT005', '970422', '9900000002', 'IN', 200000,
    'Transfer A to B', '970436', '9900000001', 'B1 CAMP A', @now_ts + INTERVAL 2 MINUTE, @res5, @txn5);
CALL t_assert('transfer OUT->IN classified and paired',
    (SELECT txn_type = 'TRANSFER_OUT' AND counterparty_account_id = @acctB FROM bank_transaction WHERE txn_id = @txn4)
    AND (SELECT txn_type = 'TRANSFER_IN' AND counterparty_account_id = @acctA AND paired_txn_id = @txn4 FROM bank_transaction WHERE txn_id = @txn5));

-- 6f. Transfer pair order 2: IN arrives first, OUT arrives second (pairs OUT -> IN)
CALL sp_ingest_bank_event('B1FT006', '970436', '9900000001', 'IN', 100000,
    'Transfer B to A', '970422', '9900000002', 'B1 CAMP B', @now_ts + INTERVAL 5 MINUTE, @res6, @txn6);
CALL sp_ingest_bank_event('B1FT007', '970422', '9900000002', 'OUT', 100000,
    'Transfer B to A', '970436', '9900000001', 'B1 CAMP A', @now_ts + INTERVAL 4 MINUTE, @res7, @txn7);
CALL t_assert('transfer IN->OUT classified and paired',
    (SELECT txn_type = 'TRANSFER_IN' AND paired_txn_id IS NULL FROM bank_transaction WHERE txn_id = @txn6)
    AND (SELECT txn_type = 'TRANSFER_OUT' AND paired_txn_id = @txn6 FROM bank_transaction WHERE txn_id = @txn7));

-- 6g. OUTFLOW on campaign A
CALL sp_ingest_bank_event('B1FT008', '970436', '9900000001', 'OUT', 1200000,
    'Spend + refund batch', '970407', '5555666677', 'WATER VENDOR', @now_ts + INTERVAL 10 MINUTE, @res8, @txn8);
CALL t_assert('ingest outflow classified as OUTFLOW',
    @res8 = 'CREATED' AND (SELECT txn_type = 'OUTFLOW' FROM bank_transaction WHERE txn_id = @txn8));

-- 6h. Unknown monitored account rejected
CALL t_expect_errno('sp_ingest_bank_event rejects unknown account', 1644,
    'CALL sp_ingest_bank_event(''B1FTBAD'', ''970436'', ''0000000000'', ''IN'', 100000, ''x'', NULL, NULL, NULL, NOW(), @rx, @tx)');

-- ───────────────────── 7. Allocations, evidence & close ─────────────────────
CALL t_expect_ok('sp_allocate_outflow PROJECT_SPEND succeeds',
    'CALL sp_allocate_outflow(@u1, @txn8, ''PROJECT_SPEND'', @projA1, NULL, 600000, ''Pipes'', @al1)');
CALL t_expect_errno('sp_allocate_outflow rejects cross-campaign project', 1644,
    'CALL sp_allocate_outflow(@u1, @txn8, ''PROJECT_SPEND'', @projB1, NULL, 100000, ''Wrong'', @alx)');
CALL t_expect_errno('sp_allocate_outflow rejects non-OUTFLOW txn', 1644,
    'CALL sp_allocate_outflow(@u1, @txn1, ''OPERATING_COST'', NULL, NULL, 100000, ''Bad'', @alx)');
CALL t_expect_ok('sp_allocate_outflow REFUND succeeds within donation amount',
    'CALL sp_allocate_outflow(@u1, @txn8, ''REFUND'', NULL, @txn1, 500000, ''Partial refund'', @al2)');
CALL t_expect_errno('sp_allocate_outflow rejects over-refund', 1644,
    'CALL sp_allocate_outflow(@u1, @txn8, ''REFUND'', NULL, @txn1, 300000, ''Too much'', @alx)');
CALL t_expect_errno('sp_allocate_outflow rejects total exceeding outflow', 1644,
    'CALL sp_allocate_outflow(@u1, @txn8, ''OPERATING_COST'', NULL, NULL, 200000, ''Over'', @alx)');
CALL t_expect_ok('sp_update_allocation updates amount cleanly',
    'CALL sp_update_allocation(@u1, @al2, ''REFUND'', NULL, @txn1, 400000, ''Revised refund'')');
CALL t_expect_ok('sp_delete_allocation deletes allocation',
    'CALL sp_delete_allocation(@u1, @al2)');

CALL t_expect_ok('sp_add_evidence attaches invoice to outflow',
    'CALL sp_add_evidence(@u1, @txn8, ''INVOICE'', ''HD-B1-01'', ''https://files.example.com/inv/b1.pdf'', ''Invoice'', @ev1)');
CALL t_expect_errno('sp_add_evidence rejects non-OUTFLOW txn', 1644,
    'CALL sp_add_evidence(@u1, @txn2, ''INVOICE'', ''HD-BAD'', ''https://files.example.com/inv/bad.pdf'', NULL, @evx)');
CALL t_expect_ok('sp_delete_evidence deletes evidence',
    'CALL sp_delete_evidence(@u1, @ev1)');

-- ───────────────────── 8. Auditor correction ─────────────────────
CALL t_expect_errno('sp_correct_transaction rejects non-auditor', 1644,
    'CALL sp_correct_transaction(@u1, @txn3, ''LINK_INTENT'', @int_exp, NULL, ''Trying'')');
CALL t_expect_ok('sp_correct_transaction links ANONYMOUS_IN to intent',
    'CALL sp_correct_transaction(2, @txn3, ''LINK_INTENT'', @int_exp, NULL, ''Matched manually'')');
CALL t_assert('corrected txn is now DONATION referencing intent',
    (SELECT txn_type = 'DONATION' AND intent_id = @int_exp FROM bank_transaction WHERE txn_id = @txn3));
CALL t_expect_ok('sp_correct_transaction unlinks DONATION back to ANONYMOUS_IN',
    'CALL sp_correct_transaction(2, @txn3, ''UNLINK_INTENT'', NULL, NULL, ''Revert link'')');
CALL t_assert('unlinked txn is now ANONYMOUS_IN',
    (SELECT txn_type = 'ANONYMOUS_IN' AND intent_id IS NULL FROM bank_transaction WHERE txn_id = @txn3));

-- ───────────────────── 9. Close campaign & money after close (BR-14, BR-28) ─────────────────────
-- Campaign A currently has: +750k +250k +300k -200k +100k -1200k = 0 held!
CALL t_expect_ok('sp_close_campaign succeeds when held balance is 0',
    'CALL sp_close_campaign(@u1, @campA)');
CALL t_expect_errno('sp_close_campaign rejects campaign B with non-zero balance', 1644,
    'CALL sp_close_campaign(@u1, @campB)');
CALL sp_ingest_bank_event('B1FT009', '970436', '9900000001', 'IN', 50000,
    'Money after close', '970418', '7777888899', 'LATE STRANGER', @now_ts + INTERVAL 20 MINUTE, @res9, @txn9);
CALL t_assert('money after close is recorded and raises MONEY_AFTER_CLOSE flag',
    @res9 = 'CREATED'
    AND (SELECT COUNT(*) = 1 FROM flag WHERE campaign_id = @campA AND flag_type = 'MONEY_AFTER_CLOSE' AND status = 'OPEN'));
