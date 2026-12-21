# Member C (Nguyen Vu Nhat Minh): Web & Integration

**You own:** the GitHub board, the Flask web app, login and role-based access, the entity management pages, the VietQR donation flow with the mock bank and webhook, the public transparency pages and dashboards, end-to-end tests, and the live demo.
**Rubric areas you drive:** 5. End-to-End Testing & Web Integration (4 pts), and the demo part of 6.
**Main reviewer of your work:** Member B (you call their procedures and views). A reviews the auth skeleton and the tests.

**Read first:** [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md), [conventions.md](conventions.md) (especially §5, Python rules).

## Your tasks at a glance

| ID | Task | Due | Depends on | Blocks | Reviewer |
|---|---|---|---|---|---|
| T0 | GitHub board & issues | Sun Dec 13 | repo pushed | — | all |
| C1 | Flask skeleton, DB layer, auth, RBAC | Thu Dec 17 | T0 (stubs until A3/B1) | C2–C5 | A |
| C2 | Entity management pages | Mon Dec 21 | C1, B0, B1 | C5 | B |
| C3 | Donation flow: VietQR, mock bank, webhook | Tue Dec 22 | C1, B0, B1 | C5 | B |
| C4 | Public transparency pages & dashboards | Wed Dec 23 | B4, A5, A4 | C5 | B |
| C5 | End-to-end tests & demo script | Sat Dec 26 | C2–C4, B2, B3 | S2 | A |
| S1/S2 | Report, slides, live demo | Dec 27 / 28 | — | — | all |

**How you avoid waiting:** the DB isn't ready until Dec 17–20, but B's interface contract (B0, Dec 16) tells you every procedure and view in advance. Build each page against **stub functions** that return fake rows in exactly the contract's shape, then replace the stub body with the real call. Pages don't change.

---

## T0 — GitHub board & issues · Sun Dec 13

The repo is at <https://github.com/TheNameisSea/donation-statement>. The owner (A) adds you and B as collaborators and protects `main` ([github-workflow.md §1](github-workflow.md)). Accept the invitation, then:
1. Create **one Issue per task ID** from the table in [README.md](README.md) (T0, A1…A7, B0…B4, C1…C5, S1, S2). Title `A3 — DDL & build script (due Dec 17)`, assigned to the owner, body = the task's "Done when" checklist copied from the member guide.
2. Create a **Project board** (`Todo → In progress → In review → Done`) and add all issues.
3. Ask A and B to open a test PR each, to confirm everyone can push and review.

**Done when:** every task has an issue on the board, and all three members have opened a PR.

---

## C1 — Flask skeleton, DB layer, auth, RBAC · Thu Dec 17

**Why:** Every other web task plugs into this. A good structure now saves days later. Security choices here (parameterization, sessions, CSRF) also count toward the security mark.

**Steps**
1. **Project structure**
   ```
   web/
     app.py              create_app(), registers blueprints
     config.py           reads .env (python-dotenv)
     db.py               connection pools, call_proc(), query(), error mapping
     auth.py             login_required / require_role decorators
     data/               one module per area (campaigns.py, donations.py …): ALL SQL lives here
     blueprints/         public.py, account.py, owner.py, admin.py, auditor.py, webhook.py, mockbank.py
     templates/          base.html + one folder per blueprint
     static/
     requirements.txt    flask, mysql-connector-python, python-dotenv, flask-wtf, requests, pytest
     README.md           how to install and run
   ```
   All SQL goes in `data/`. Blueprints call `data.campaigns.list_public(...)` and never write SQL themselves. Swapping stubs for real calls then touches only `data/`.
2. **DB layer with one pool per MySQL user (D-026)**
   - Pools from `mysql.connector.pooling.MySQLConnectionPool` for `web_public`, `web_user`, `web_auditor`, `web_admin` and `web_webhook`, with credentials from `.env`.
   - `get_conn()` picks the pool from the session: not logged in → public; `USER` → user; `AUDITOR` → auditor; `ADMIN` → admin. The webhook route always uses `web_webhook`.
   - On each checkout, run `SET time_zone = '+07:00'`, `SET @app_user_id = %s` (for B's audit trigger) and `SET @aes_key = …`, `@hash_pepper = …` (for B's encryption functions).
   - **Until B3 is merged (Dec 21)**, point all five `.env` entries at your local dev user. No code changes are needed when the real users arrive.
   - `call_proc(name, args)` wraps `cursor.callproc`, commits, and returns the OUT values. MySQL errors with SQLSTATE `45000` become a `BusinessError(message)` that pages show as a friendly alert; anything else is logged and shown as "Something went wrong".
   - **Concurrency (D-039, [concurrency.md](../design/concurrency.md) L4-L5):**
     - On checkout, also run `SET SESSION innodb_lock_wait_timeout = 5`.
     - If a call fails with error **1213** (deadlock) or **1205** (lock wait timeout), `call_proc` retries the whole call up to 3 times after a short random delay (50-200 ms). Only then does it show "The system is busy, please try again".
     - Never keep a transaction open across a request or while waiting for the user.
3. **Auth**
   - Register and login call `sp_register_user` / `sp_login`. Password hashing happens in the DB (B3); never log passwords.
   - After login, load the user's context (role, is_authorized, managed organizations) from B's procedure into the session, and clear the old session first (prevents session fixation).
   - `SECRET_KEY` from `.env`; cookies `HttpOnly`, `SameSite=Lax`.
   - CSRF protection on every form with Flask-WTF. The webhook route is exempt, because it's a JSON API protected by its secret.
4. **RBAC in the app**
   - `@login_required`, `@require_role("ADMIN")`, `@require_authorized` (KYC approved), with 403 pages.
   - The navigation menu changes per role (public / donor / authorized person / org manager / auditor / admin).
   - App checks are for **user experience**; the real enforcement is in the DB (procedure permission checks + MySQL grants). Say this in the report: it's defence in depth.
5. **Base layout:** Bootstrap 5 + Chart.js from CDN, a Vietnamese-friendly font, VND formatting helper (`500.000 ₫`), and a date helper in UTC+7.
6. **`web/README.md`:** venv, `pip install -r web/requirements.txt`, copy `.env.example`, build the DB, `flask --app web.app run`.

**Done when**
- [ ] Register, login, logout work against the real DB (after A3) or stubs (before)
- [ ] Each role sees its own menu; forbidden URLs return 403
- [ ] No SQL outside `web/data/`; every query parameterized
- [ ] CSRF tokens on all forms

**Hand-off:** PR `[C1] Web skeleton and auth` → **A** reviews. Tell **B** the `@app_user_id` / `@aes_key` session convention, so the audit trigger and encryption match.

---

## C2 — Entity management pages · Mon Dec 21

**Why:** This is the course's "Entities Management" requirement: add, edit, delete and search, with filtering and sorting, using parameterized SQL.

**Pages**
| Entity | Who | Operations |
|---|---|---|
| Organizations | authorized persons (create), org managers (edit, members), admin (verify) | create, edit, list/search, add/remove members (never the last manager), verify |
| Campaigns | authorized persons, org managers | create (with bank account), edit text, extend period (with reason), activate (after admin verified the account), close (only when nothing is held), cancel, delete if draft with no money |
| Bank accounts | admin | list unverified campaign accounts, verify |
| Projects | campaign managers | create, edit, delete if nothing spent, revise budget (with reason) |
| Users | admin | list/search/filter by role & status, lock, deactivate, change role |
| KYC requests | donors (submit), admin (review) | submit; list pending, view details (decrypted, admin only), approve / reject / revoke |
| System config | admin | edit thresholds |

**Lists: filter, sort, paginate, safely**
- Optional filters with parameters: `WHERE (%s IS NULL OR status = %s) AND (%s IS NULL OR created_at >= %s)`.
- Search: `name LIKE %s` with the parameter `f"%{term}%"`, never the term pasted into the SQL.
- **Sorting is an injection trap:** column names **can't** be parameters, so map the user's choice through a whitelist:
  ```python
  SORTS = {"newest": "created_at DESC", "name": "title ASC", "raised": "received DESC"}
  order_by = SORTS.get(request.args.get("sort"), SORTS["newest"])
  sql = f"SELECT ... FROM v_campaign_list WHERE ... ORDER BY {order_by} LIMIT %s OFFSET %s"
  ```
  This is the **only** f-string allowed in SQL, because its value comes from your own dictionary, not from the user.
- Pagination with `LIMIT %s OFFSET %s`, 20 per page, keeping filters in the URL query string so links are shareable.

**Forms**
- Validate in the browser (HTML `required`, `min`, `type=date`) **and** rely on the DB for the real rules. Show `BusinessError` messages next to the form.
- Bank transactions have **no** edit or delete buttons anywhere (D-006, D-031). The only correction is the auditor's "fix intent match / transfer pair" action (C4).
- Confirm destructive actions (delete, close campaign) with a confirmation dialog.

**Done when**
- [ ] Every entity in the table supports its listed operations
- [ ] Every list has search, at least 2 filters, sorting and pagination
- [ ] Each DB error message from the contract's error list shows correctly

**Hand-off:** PR `[C2] Entity management` → **B** reviews (correct procedure usage, error handling).

---

## C3 — Donation flow: VietQR, mock bank, webhook · Tue Dec 22

**Why:** This is the platform's core idea (D-002, D-003) and the centrepiece of the demo. It must look real: real QR codes and real HTTP webhooks, with only the bank simulated.

### 1. Donate page (donor)
- Choose campaign, amount, and an "anonymous" checkbox → `sp_create_payment_intent` → show:
  - the **VietQR image**: `https://img.vietqr.io/image/{bank_bin}-{account_number}-compact2.png?amount={amount}&addInfo={ref_code}&accountName={holder_name}`, with every value URL-encoded via `urllib.parse.quote`
  - the ref code in big text ("write this in the transfer message"), the amount, and an expiry countdown
- **Wait for confirmation:** the page polls `GET /donate/status/<intent_id>` (JSON) every 3 s. The intent has no stored status (D-035); B's read procedure derives it (matched = a transaction references it, expired = past `expires_at`). When it's matched, show "✓ Confirmed: 500.000 ₫ received at 14:03" with a link to the public statement entry. When expired, explain that a late payment will still be recorded, as anonymous.
- Guests who aren't logged in may still scan a campaign's static QR (no amount, no ref code), which becomes `ANONYMOUS_IN` (D-030).

### 2. Mock bank: "Bank simulator" (admin only, clearly labelled as demo)
Plays the role of the real bank plus Casso/SePay:
- **Pay an intent:** pick a pending intent and press "Pay". Amount and message are pre-filled but **editable**, so you can demo a wrong amount or a missing ref code.
- **Incoming transfer** to any campaign (e.g. an anonymous donor).
- **Outgoing transfer** from a campaign: to a vendor, back to a donor (refund), or to another campaign's account (transfer).
- **"Resend last event"**: sends the identical payload again to demo bank retries and idempotency.
- It generates a fresh `bank_txn_id` (e.g. `FT` + timestamp + random) and sends a **real HTTP POST** with `requests` to `/webhook/bank`, so the full path is exercised.

### 3. Webhook endpoint `POST /webhook/bank`
1. Check the `X-Webhook-Secret` header against `.env` with `hmac.compare_digest` (constant time). Wrong or missing → **401**.
2. Validate the JSON against the contract (B0): required fields, `amount` a positive integer, `direction` in `IN`/`OUT`, a parseable date. Invalid → **400**.
3. Call `sp_ingest_bank_event` with the `web_webhook` pool.
4. Return **200** `{"result": "CREATED"}` or `{"result": "DUPLICATE"}`. A duplicate also gets 200; otherwise the real bank would keep retrying forever.
5. Unexpected DB error → **500**, so a real bank would retry later. Log it.

### 4. Owner pages
- **My campaigns:** received / disbursed / held, deadlines, open flags.
- **Unexplained outflows:** list of outflows with "allocated X of Y ₫" and evidence count. Opening one shows two parts (D-032):
  - **Allocations:** add lines, each with a purpose (`PROJECT_SPEND` → choose a project of this campaign; `OPERATING_COST`; `REFUND` → choose the incoming donation or anonymous transaction being refunded), an amount and a description. Show the remaining unallocated amount live; the DB rejects a total above the outflow amount.
  - **Evidence:** add several items, each with a type (invoice, receipt, photo, contract, other), document number and link. (File upload is out of scope; a link to a photo or document is enough.)
  - The outflow shows as "fully explained" once allocations equal the amount and there is at least one evidence item.

**Done when**
- [ ] Donate → pay in simulator → donor page shows "Confirmed" without manually reloading
- [ ] Wrong amount, missing ref code, duplicate delivery and bad secret all behave as specified
- [ ] Outgoing transfer, refund and campaign-to-campaign transfer all work and can be explained

**Hand-off:** PR `[C3] Donation flow` → **B** reviews (webhook ↔ `sp_ingest_bank_event` contract).

---

## C4 — Public transparency pages & dashboards · Wed Dec 23

**Why:** This is the course's "Analytics & Reporting" requirement, and it's what a donor actually sees: the replacement for the A4 sheet.

**Pages**
1. **Campaign list:** search, filter (status, owner type, has open flags) and sort.
2. **Campaign page:**
   - Summary cards: target, received, disbursed, **held**, progress bar, deadlines with an "extended N times" badge, open flag badges.
   - **Statement** tab: every entry from `v_public_statement`, with filters (type, date range) and a **CSV export** (Python `csv` module, `Content-Disposition: attachment`).
   - **Projects** tab: budget vs actual (original / current / spent) with revision history.
   - **History** tab: period extensions and budget revisions timeline.
3. **Flex checker:** search a ref code or donor name → "Confirmed: 500.000 ₫ to campaign X on 20/12/2026", or "No confirmed donation found". This is the anti-flexing feature, so make it prominent on the home page.
4. **Donation trace:** from a donation, show the campaign → transfers → projects path (B4's recursive CTE), with a short note explaining that money is pooled, so the trace shows where the campaign's money went, not specific notes.
5. **Dashboards** (Chart.js):
   - monthly in/out (bar) with a year selector, from B4's monthly report
   - running balance of a campaign (line)
   - top campaigns by money raised, and retention ranking of owners (tables or horizontal bars)
   - daily / monthly / yearly switch, which the course explicitly asks for
6. **Auditor pages:** open flags on campaigns **and owners** (filter by type and severity) with resolve/dismiss + note (`sp_resolve_flag`); audit log viewer (paginated, filter by table and user); **correct a transaction's interpretation**: re-link a donation to the right intent (or unlink it to anonymous) or fix a transfer pair, with a mandatory reason (`sp_correct_transaction`, D-031).

**Tips:** fetch chart data from small JSON endpoints (`/api/stats/monthly?year=2026`) so pages load fast and the same endpoints are easy to test. Load the data from the data layer. Show numbers in VND format and dates as `dd/mm/yyyy`.

**Done when**
- [ ] Every page above works on the sample data, and every flagged scenario from A4 is visible
- [ ] Daily, monthly and yearly statistics are shown
- [ ] Anonymous donors never appear by name on any public page
- [ ] CSV export opens correctly in Excel, including Vietnamese characters (write UTF-8 with BOM: `utf-8-sig`)

**Hand-off:** PR `[C4] Transparency pages and dashboards` → **B** reviews (correct use of views and report queries).

---

## C5 — End-to-end tests & demo script · Sat Dec 26 (feature freeze at noon)

**Why:** "Testing" is part of the 4-point web category, and a demo that breaks live costs more than any missing feature.

**Steps**
1. **Test setup:** `pytest` + Flask test client against a **freshly built** DB (`db/build.sql` + sample data). Write in `tests/web/README.md` how to rebuild before running.
2. **Access-control matrix:** a parametrized test of (route × role) → expected status (200 / 302 to login / 403). It's short to write and covers a lot.
3. **Scenario test:** register → submit KYC → admin approves → create campaign + project → donor creates intent → POST to webhook → the statement shows the donation → outgoing event → explain it → run `sp_detect_flags` → the expected flags appear.
4. **Webhook tests:** bad secret → 401, invalid JSON → 400, duplicate → 200 `DUPLICATE` and only one `bank_transaction` row, wrong amount recorded at the bank amount.
5. **Security tests:** SQL-injection strings (`' OR '1'='1`, `'; DROP TABLE campaign; --`) in login, search and sort parameters fail safely; forms without a CSRF token are rejected; a public user can't reach `/admin/*`.
6. *(Optional)* one Playwright browser test of the donation flow.
7. **`docs/demo-script.md`:** the exact click path for the live demo (≈ 5 min of the 10–15), with the seed accounts, e.g.:
   1. Home → flex checker: search a fake claim → "no confirmed donation"
   2. Donor donates → QR → bank simulator pays → page turns "Confirmed"
   3. Public statement shows it (anonymous)
   4. Simulator: resend the event → still only one row
   5. Suspicious KOL campaign → red flags → auditor page
   6. Admin tries to change a bank transaction's amount in MySQL → rejected (with B)
   7. Dashboard: monthly chart, retention ranking
8. **Backup:** record a screen video of the full demo by Dec 27 (Windows: Win+Alt+R / Xbox Game Bar, or OBS) in case something fails live.

**Done when**
- [ ] All tests pass on a fresh build; the command to run them is documented
- [ ] The demo script has been rehearsed once end-to-end
- [ ] The backup video exists

**Hand-off:** PR `[C5] E2E tests and demo script` → **A** reviews. Everyone rehearses with the script on Dec 27.

---

## S1 / S2 — Report, slides, live demo

- Your report sections: web architecture (pools per role, data layer, blueprints), features with screenshots, testing approach and results.
- In the presentation you **drive the live demo** (≈ 5 min), following `docs/demo-script.md`.
- Q&A prep: how the app picks a MySQL user per role, why sorting uses a whitelist, how the webhook stays idempotent and authenticated.

---

### What others are waiting on from you

| Who | Needs | By |
|---|---|---|
| A, B | Issues + board | Dec 13 |
| B | Feedback on the interface contract (you are its consumer) | Dec 16 |
| B | `@app_user_id` / `@aes_key` session convention | Dec 17 |
| A | Feedback on whether sample data works for the demo | Dec 19 |
| all | Feature-freeze build to rehearse with | Dec 26 noon |
