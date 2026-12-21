-- tests/sql/test_seed.sql : the sample data (db/seed/02_sample_entities.sql) obeys the business rules that the
-- schema alone can't check, so the demo never shows an impossible state. Read-only.

CALL t_assert('seed: 24 persons, 4 organizations, 14 campaigns',
  (SELECT COUNT(*) FROM person WHERE party_id <= 24) = 24 AND
  (SELECT COUNT(*) FROM organization WHERE party_id BETWEEN 25 AND 28) = 4 AND
  (SELECT COUNT(*) FROM campaign WHERE campaign_id <= 14) = 14);

CALL t_assert('seed: every demo account has the documented password',
  (SELECT COUNT(*) FROM user_account WHERE user_id <= 24
     AND password_hash = SHA2(CONCAT(password_salt, 'Demo@2026'), 256)) = 24);

-- BR-06: authorized = latest decided KYC request is APPROVED
CALL t_assert('BR-06 exactly persons 3-7 are authorized (5 has a rejected then approved history)',
  (SELECT GROUP_CONCAT(k.person_party_id ORDER BY k.person_party_id)
   FROM kyc_request k
   WHERE k.status = 'APPROVED'
     AND k.reviewed_at = (SELECT MAX(k2.reviewed_at) FROM kyc_request k2
                          WHERE k2.person_party_id = k.person_party_id AND k2.status <> 'PENDING')) = '3,4,5,6,7');
CALL t_assert('BR-04 persons 8 and 9 each have one pending request',
  (SELECT GROUP_CONCAT(person_party_id ORDER BY person_party_id) FROM kyc_request WHERE status = 'PENDING') = '8,9');

-- BR-07: every organization has at least one manager
CALL t_assert('BR-07 every organization has a manager',
  NOT EXISTS (SELECT 1 FROM organization o
              WHERE NOT EXISTS (SELECT 1 FROM org_member m
                                WHERE m.org_party_id = o.party_id AND m.member_role = 'MANAGER')));

-- BR-08: owners of non-draft campaigns are authorized persons or verified organizations
CALL t_assert('BR-08 every campaign owner is an authorized person or a verified organization',
  NOT EXISTS (
    SELECT 1 FROM campaign c JOIN party p ON p.party_id = c.owner_party_id
    WHERE (p.party_type = 'ORGANIZATION' AND NOT EXISTS
             (SELECT 1 FROM organization o WHERE o.party_id = p.party_id AND o.verified_at IS NOT NULL))
       OR (p.party_type = 'PERSON' AND NOT EXISTS
             (SELECT 1 FROM kyc_request k WHERE k.person_party_id = p.party_id AND k.status = 'APPROVED'))));

-- BR-10 / BR-11
CALL t_assert('BR-10 every campaign has exactly one monitored account',
  (SELECT COUNT(*) FROM campaign c JOIN monitored_bank_account a ON a.campaign_id = c.campaign_id) =
  (SELECT COUNT(*) FROM campaign));
CALL t_assert('BR-11 every activated campaign had its account verified before activation',
  NOT EXISTS (SELECT 1 FROM campaign c JOIN monitored_bank_account a ON a.campaign_id = c.campaign_id
              WHERE c.activated_at IS NOT NULL AND (a.verified_at IS NULL OR a.verified_at > c.activated_at)));

-- BR-13: extension history chains end at the current dates, each change made before the old date passed
CALL t_assert('BR-13 the latest extension of each campaign equals its current dates',
  NOT EXISTS (
    SELECT 1 FROM campaign c
    JOIN campaign_period_history h ON h.campaign_id = c.campaign_id
    WHERE h.changed_at = (SELECT MAX(changed_at) FROM campaign_period_history WHERE campaign_id = c.campaign_id)
      AND (h.new_collect_end <> c.collect_end OR h.new_disburse_deadline <> c.disburse_deadline)));
CALL t_assert('BR-13 no date was moved after it had already passed',
  NOT EXISTS (SELECT 1 FROM campaign_period_history WHERE DATE(changed_at) > old_disburse_deadline));
CALL t_assert('scenario: campaign 3 has 4 extensions (REPEATED_EXTENSION)',
  (SELECT COUNT(*) FROM campaign_period_history WHERE campaign_id = 3) = 4);

-- BR-17: a revision starts from the project's budget at that time
CALL t_assert('BR-17 each first revision starts from the original budget',
  NOT EXISTS (
    SELECT 1 FROM budget_revision r JOIN project p ON p.project_id = r.project_id
    WHERE r.revised_at = (SELECT MIN(revised_at) FROM budget_revision WHERE project_id = r.project_id)
      AND r.old_budget <> p.original_budget));

-- Scenario dates that part 2 / A5 rely on
CALL t_assert('scenario: campaigns 2, 8, 9 are past deadline + grace (retention can be evaluated)',
  (SELECT COUNT(*) FROM campaign WHERE campaign_id IN (2, 8, 9)
     AND disburse_deadline + INTERVAL 30 DAY < CURDATE()) = 3);
CALL t_assert('scenario: campaigns 1, 4, 5, 7, 10, 11 are collecting today',
  (SELECT COUNT(*) FROM campaign WHERE campaign_id IN (1, 4, 5, 7, 10, 11)
     AND CURDATE() BETWEEN collect_start AND collect_end) = 6);
CALL t_assert('seed: nothing was created in the future',
  NOT EXISTS (SELECT 1 FROM campaign WHERE created_at > NOW()) AND
  NOT EXISTS (SELECT 1 FROM party WHERE created_at > NOW()));
