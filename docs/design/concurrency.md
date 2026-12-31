# Concurrency control: Donation Statement

Task **A3/A7** (design) · Owner: Do Chi Hai · Implemented by B (B1 procedures, B2 triggers), C (retry in the web layer) · Decision: **D-039**

Several things write to the database at the same time: the bank's webhook (which retries, and can deliver two
events at once), several managers of one campaign, admins, auditors, and the scheduled events. This document lists
**every situation where concurrent requests can break a business rule**, and the lock or constraint that prevents it.
The key cases were reproduced on MySQL 8.0.46 with two sessions; the scripts are in
[`tests/concurrency/`](../../tests/concurrency/).

## 1. Model

- **Engine and isolation:** InnoDB, default isolation **REPEATABLE READ**. We do not change it.
- **Readers never lock.** Public statements, dashboards and views use plain `SELECT`, which reads a consistent snapshot
  (MVCC). Readers never block the webhook and the webhook never blocks readers.
- **Writers lock rows.** Every write procedure (B1) runs in one transaction and takes row locks with **locking reads**
  (`SELECT ... FOR UPDATE`) before it checks a rule. A row lock is held until `COMMIT` / `ROLLBACK`.
- **Uniqueness races are settled by UNIQUE constraints**, never by "SELECT to check, then INSERT". Two inserts of
  the same key: the second waits for the first, then fails with error 1062, which the procedure handles.
- **Scheduled events** use a named lock (`GET_LOCK`) so that a run never overlaps with the previous one.

## 2. Lock rules

| # | Rule | Why |
|---|---|---|
| **L1** | **Money lock.** Any transaction that reads or changes a campaign's money (ingest, allocate, refund, correct, close, cancel) first locks that campaign's `monitored_bank_account` row: `SELECT ... FROM monitored_bank_account WHERE account_id = ? FOR UPDATE`. | The account row is 1:1 with the campaign, exists for its whole life and never changes, so it is a natural per-campaign mutex. It serializes all money operations of one campaign while leaving other campaigns fully parallel. |
| **L2** | **Decide on locked data.** Any value a rule is checked against (a sum, a status, "is this intent already matched?") is read with a locking read (`FOR UPDATE` / `FOR SHARE`) *after* the lock is taken. | Under REPEATABLE READ, a plain `SELECT` reads the snapshot taken at the transaction's first plain read. If that happened before the lock was granted, the value is stale even though we hold the lock (verified: §5, demo 3). |
| **L3** | **Fixed lock order:** `monitored_bank_account` (ascending `account_id`) → `campaign` → `bank_transaction` (ascending `txn_id`) → `project` → `organization` → `kyc_request`. When two accounts are needed (a transfer), lock both in **one** statement: `... WHERE account_id IN (?, ?) ORDER BY account_id FOR UPDATE`. | Two transactions that lock the same rows in opposite order deadlock (verified: demo 4). A single global order makes that impossible. |
| **L4** | **Short transactions.** No user interaction or external call inside a transaction. Web sessions set `innodb_lock_wait_timeout = 5`. | Locks are held until commit; a stuck transaction would block a whole campaign. |
| **L5** | **Deadlock / timeout handling.** On error 1213 (deadlock) or 1205 (lock wait timeout) the procedure's `EXIT HANDLER` rolls back and `RESIGNAL`s (conventions.md §3). The web layer retries the **whole call** up to 3 times with a short random delay, then shows "busy, try again". | InnoDB resolves a deadlock by rolling back one transaction; the correct reaction is to run it again. |
| **L6** | **Triggers lock too.** B2's cross-row triggers (BR-30, BR-33) take `FOR UPDATE` on the **parent** row (the outflow / refunded `bank_transaction`) before re-checking the totals. | Defence in depth, same as the triggers themselves (D-006). **Limit:** MySQL forbids a locking read of the trigger's *own* table (error 1442), so the trigger sums `outflow_allocation` with a plain read. If a transaction made a plain read *before* the lock (rule L2), that sum can be stale: two direct inserts can still over-allocate (demo 3). The guarantee therefore rests on the procedures, which follow L1-L2, plus B3's grants: no application account can insert into `outflow_allocation` directly. |

## 3. Situations that need concurrency control

Each row is one concrete race. "Without control" is what goes wrong if two requests run at the same moment.

### 3.1 Money (bank ingestion, allocations, refunds, corrections)

| # | Situation | Without control | Control | Where | BR |
|---|---|---|---|---|---|
| **C-01** | The bank delivers the **same webhook twice at once** (retry) | The donation is recorded twice; the campaign looks richer than it is | `UNIQUE (account_id, bank_txn_id)`. The second insert waits on the first's index lock, then gets 1062; the `CONTINUE HANDLER FOR 1062` returns `'DUPLICATE'`. No lock needed. *(verified, demo 1)* | `sp_ingest_bank_event` | BR-23 |
| **C-02** | **Two payments carry the same ref code** at once (donor pays twice, or someone copies a QR) | Both match one intent; one donation is "claimed" twice | Both are for the same campaign, so the **money lock** (L1) serializes them. The second reads the intent with a locking read (L2), sees it is already matched, and records `ANONYMOUS_IN`. `UNIQUE (intent_id)` is the backstop. | `sp_ingest_bank_event` | BR-20, BR-21 |
| **C-03** | **The two halves of a transfer** (`TRANSFER_OUT` on campaign A, `TRANSFER_IN` on B) **arrive at the same time** | Each looks for its partner, sees none, both stay unpaired: a false `TRANSFER_MISMATCH` flag. Or two `TRANSFER_IN`s pair with one `TRANSFER_OUT`. | Lock **both** accounts in ascending order in one statement (L1 + L3), then look for the partner with a locking read. Whichever half commits second finds the first. `UNIQUE (paired_txn_id)` stops double pairing. *(deadlock with opposite order verified, demo 4)* | `sp_ingest_bank_event` | BR-27 |
| **C-04** | **Two managers explain the same outflow** at once | Each sees 0 allocated, each allocates 2,000,000 of a 3,000,000 outflow: 4,000,000 explained (over-allocation) | Money lock (L1), then the sum is read with a locking read (L2). The BEFORE INSERT/UPDATE trigger also locks the outflow row `FOR UPDATE` and re-sums (L6). *(race reproduced and fix verified, demos 2-3)* | `sp_allocate_outflow`, `sp_update_allocation`, trigger on `outflow_allocation` | BR-30 |
| **C-05** | **Two refunds of the same donation** at once | Total refunded exceeds the donation | The refund and the donation belong to the same campaign (BR-33), so the money lock serializes them; the trigger locks the refunded transaction row `FOR UPDATE` before summing refunds. | `sp_allocate_outflow`, trigger | BR-33 |
| **C-06** | **Closing a campaign while a payment arrives** | Close reads balance 0, a payment commits, the campaign is closed with money in it and nobody notices | Close takes the money lock, recomputes the balance with a locking read, then sets `CLOSED`. Ingestion takes the same lock, so either the payment lands first (close fails: balance ≠ 0) or after (it is recorded and raises `MONEY_AFTER_CLOSE`). | `sp_close_campaign`, `sp_cancel_campaign`, `sp_ingest_bank_event` | BR-14, BR-28 |
| **C-07** | **An auditor corrects a transaction while ingestion is matching** the same intent | Two transactions end up linked to one intent, or the correction is lost | Money lock, then lock the transaction row(s) `FOR UPDATE` in ascending `txn_id`; re-check the intent with a locking read; `UNIQUE (intent_id)` as backstop. | `sp_correct_transaction` | BR-24 |
| **C-08** | **Two donors create payment intents** and the random ref codes collide | Two intents with one code | `UNIQUE (ref_code)`; on 1062 generate a new code and retry (optimistic, no lock). | `sp_create_payment_intent` | BR-20 |

### 3.2 Campaigns, projects, organizations, identity

| # | Situation | Without control | Control | Where | BR |
|---|---|---|---|---|---|
| **C-09** | **Two status changes at once** (e.g. a manager cancels while an admin activates) | An invalid transition, e.g. `CANCELLED` then overwritten by `ACTIVE` | Money lock (for close/cancel), then `campaign` row `FOR UPDATE`; re-check the current status after the lock. The forward-only trigger (BR-12) is the backstop. | `sp_activate_campaign`, `sp_close_campaign`, `sp_cancel_campaign` | BR-11, BR-12 |
| **C-10** | **Two period extensions at once** | Both write the same `old_*` dates; history is wrong and an extension can vanish (lost update) | `campaign` row `FOR UPDATE`, read the current dates after the lock, then update + insert history. | `sp_extend_period` | BR-13 |
| **C-11** | **Two managers revise the same project budget** at once | Both write `old_budget = 50M`; one revision silently overrides the other (lost update in the history) | `project` row `FOR UPDATE`, read the current budget (latest revision) after the lock. | `sp_revise_budget` | BR-17 |
| **C-12** | **Two managers remove or demote each other** at once | Each sees another manager left; both succeed; the organization has **no** manager | `organization` row `FOR UPDATE`, then count managers with a locking read; refuse if it would reach 0. | `sp_remove_org_member` (and demotion in `sp_add_org_member`) | BR-07 |
| **C-13** | **Two admins decide the same KYC request** at once | It is approved by one and rejected by the other; the last write wins silently | `kyc_request` row `FOR UPDATE`, check `status = 'PENDING'` after the lock (or `UPDATE ... WHERE status = 'PENDING'` and require `ROW_COUNT() = 1`). | `sp_review_kyc`, `sp_revoke_kyc` | BR-05 |
| **C-14** | **A person submits two KYC requests at once** | Two pending requests | `UNIQUE (pending_person_id)` (generated column): the second gets 1062. No lock needed. | `sp_submit_kyc` | BR-04 |
| **C-15** | **Two sign-ups with the same email** at once | Two accounts with one email | `UNIQUE (email)`: the second gets 1062 → friendly error. | `sp_register_user` | BR-02 |
| **C-18** | **Two admins decide the same campaign proposal** at once (D-042) | Approved by one and rejected by the other; the reviewer and note of the first are overwritten | `UPDATE ... WHERE status = 'PENDING'` and require `ROW_COUNT() = 1`: the second waits on the row lock, then sees a decided row and fails with *Only another user's pending proposal can be reviewed*. | `sp_review_campaign_request` | D-042 |
| **C-19** | **A user submits the same proposal twice** at once (double click) | Two identical pending proposals | `UNIQUE (user_id, pending_title)` on a generated column that is NULL once decided: the second gets 1062 → `REQUEST_PENDING`. No lock needed. | `sp_request_campaign` | D-040 |
| **C-20** | **An admin rejects a bank account or organization while another verifies it** | A verified account that still shows a rejection reason | Verify locks the row `FOR UPDATE`, re-checks `verified_at`, sets it and clears the reason; reject changes the row only `WHERE verified_at IS NULL AND rejection_reason IS NULL`. `CHECK (verified_at IS NULL OR rejection_reason IS NULL)` is the backstop. | `sp_reject_verification`, `sp_verify_bank_account`, `sp_verify_organization` | D-042 |

### 3.3 Scheduled jobs

| # | Situation | Without control | Control | Where | BR |
|---|---|---|---|---|---|
| **C-16** | **Flag detection runs while the previous run is still going**, or while an auditor resolves a flag | Duplicate open flags; a flag reopened right after being resolved | `GET_LOCK('ev_detect_flags', 0)`: if not acquired, skip this run. Inserts rely on `UNIQUE (open_key)` and handle 1062 (an open flag already exists). | `ev_detect_flags` / A5 procedure | BR-37 |
| **C-17** | **The report refresh overlaps itself** | Double-counted rows in `report_daily_campaign` | `GET_LOCK('ev_refresh_reports', 0)`; the refresh deletes and rebuilds the last 2 days in one transaction. | `ev_refresh_reports` (B4) | - |

### 3.4 What needs no lock

- **Reading** anything (public statement, trace, dashboards, flex checker): snapshot reads (§1).
- **Inserting audit rows:** `audit_log` is append-only with an auto-increment key; concurrent inserts never conflict.
- **Bank facts:** never updated (BR-24), so there is no lost-update risk on them.

## 4. Lock order, illustrated

```
sp_ingest_bank_event (transfer A → B, A.account_id = 7, B.account_id = 3)
  1. SELECT ... FROM monitored_bank_account WHERE account_id IN (3, 7) ORDER BY account_id FOR UPDATE
                                                   -- locks 3 then 7, whatever the direction
  2. SELECT ... FROM bank_transaction WHERE ... FOR UPDATE     -- find the unpaired partner
  3. INSERT bank_transaction (... paired_txn_id = partner ...)
  COMMIT

sp_allocate_outflow (outflow 42 on campaign with account 3)
  1. SELECT ... FROM monitored_bank_account WHERE account_id = 3 FOR UPDATE   -- money lock
  2. SELECT amount FROM bank_transaction WHERE txn_id = 42 FOR UPDATE
  3. SELECT SUM(amount) FROM outflow_allocation WHERE txn_id = 42 FOR UPDATE
  4. INSERT outflow_allocation ...   (trigger repeats 2-3 as a backstop)
  COMMIT
```

## 5. Verified behaviour (MySQL 8.0.46, two sessions)

Scripts: [`tests/concurrency/run_demo.sh`](../../tests/concurrency/run_demo.sh). Each case runs two sessions at the same time.

| Demo | Sessions do | Result |
|---|---|---|
| 1. Duplicate webhook | both insert the same `(account_id, bank_txn_id)`; the first holds its transaction 2 s | second **waits**, then gets **1062**; exactly 1 row stored |
| 2. Allocation, no lock | both read the sum (0), sleep, insert 2,000,000 against a 3,000,000 outflow | **4,000,000 allocated**: BR-30 broken |
| 2b. Allocation, money lock first | same, but `FOR UPDATE` on the account row first | 2,000,000 allocated: second session saw the first's row and refused |
| 3. Plain read *before* the lock | a plain `SELECT` runs before the `FOR UPDATE`, then the sum is read normally | **4,000,000**: the stale snapshot hides the other session's row, even with the lock (rule L2) |
| 3b. Same, sum read with `FOR UPDATE` | | 2,000,000: correct |
| 4. Two accounts, opposite order | session A locks 9001 then 9002, B locks 9002 then 9001 | **deadlock (1213)**, one is rolled back (rule L3) |
| 4b. Two accounts, same order | both lock 9001 then 9002 | both commit, one after the other |

## 6. Who does what

- **B1:** every write procedure follows L1-L5; each procedure's header comment names its C-xx situations.
- **B2:** the BR-30 / BR-33 triggers lock the parent row (L6).
- **C:** set `innodb_lock_wait_timeout = 5` on web connections; retry on 1213/1205 (L5); never hold a transaction open across a request.
- **C5 / S2:** a live two-session demo of C-04 (over-allocation prevented) in the presentation.
- **A:** reviews B1/B2 against this table; keeps it up to date when a procedure is added.
