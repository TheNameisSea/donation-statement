# Member C — Web & Integration

**You own:** GitHub repo setup, the Flask web app, authentication & role-based access, entity management UI, the VietQR donation flow with the mock bank, public transparency pages & dashboards, end-to-end tests, the live demo.
**Rubric areas you drive:** 5. End-to-End Testing & Web Integration (4 pts), demo part of 6.
**Your main reviewer:** Member B (you call their procedures and views). A reviews auth and tests.

Read first: [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md).

---

## T0 — GitHub repository setup (shared) · due Sun Dec 13
- **Requirements:** public repo `VinUni-database-project-<teamname>`; push the local repo; add A and B as collaborators; protect `main` (github-workflow.md §1); create Issues for every task ID + a Project board.
- **Hand to:** all members confirm they can push a branch and open a PR.

## C1 — Flask skeleton, auth, RBAC · due Thu Dec 17
- **Depends on:** T0 (works with stubs before A3; real DB after A3; app DB user from B5)
- **Blocks:** C2, C3, C4, C5
- **Hand to (reviewer):** **A**
- **Deliverables:** `web/` app, `web/requirements.txt`, `web/README.md` (how to run), `.env.example` entries
- **Requirements:**
  - Config from `.env` (no credentials in code). One DB access module; **every query parameterized** (`cursor.execute(sql, params)`), writes via `CALLPROC` to B's procedures.
  - Register / login / logout with sessions; password check via B's procedure (D-024: no ORM).
  - Role-based access: decorator such as `@require_role("ADMIN")`; menus differ per role (public, donor, authorized person, org manager, auditor, admin).
  - Base layout + navigation; Vietnamese text renders correctly (utf8mb4).
  - CSRF protection on forms (Flask-WTF or equivalent).

## C2 — Entity management pages · due Mon Dec 21
- **Depends on:** C1, B1
- **Blocks:** C5
- **Hand to:** **B**
- **Requirements (course "Entities Management"):**
  - Add / edit / delete (or deactivate) / search for: organizations, campaigns, projects, users (admin), KYC review (admin), system config (admin).
  - Lists support **filter and sort** by meaningful criteria (status, date range, owner, amount), with pagination.
  - Ledger data is **read-only** in the UI (D-006) — there is no edit/delete button for money rows.
  - Show DB errors from `SIGNAL` as friendly messages.

## C3 — Donation flow: VietQR + mock bank · due Tue Dec 22
- **Depends on:** C1, B1
- **Blocks:** C5
- **Hand to:** **B**
- **Requirements:**
  - Donor picks campaign + amount (+ anonymous checkbox) → `sp_create_payment_intent` → show a real VietQR image (`https://img.vietqr.io/image/<bank>-<account>-compact2.png?amount=…&addInfo=<ref>&accountName=…`) and the ref code.
  - **Mock bank page** (admin/demo only): simulate an incoming transfer (amount and message editable — to demo wrong amount / missing ref code) and an outgoing transfer (to a vendor, a donor refund, or another campaign).
  - **Webhook endpoint** `POST /webhook/bank`: verifies a shared secret header, accepts the same JSON shape as Casso/SePay, calls `sp_ingest_bank_event`. Sending the same event twice must not double-count (D-005).
  - Donor's page polls/refreshes to show "payment confirmed".
  - Owner page: list of unexplained outflows → form to explain (project, category, invoice no., evidence link).

## C4 — Public transparency pages & dashboards · due Wed Dec 23
- **Depends on:** B3, B4, A4
- **Blocks:** C5
- **Hand to:** **B**
- **Requirements (course "Analytics & Reporting"):**
  - Public campaign statement (every in/out, filter, CSV export).
  - Flex checker: search by ref code or donor name.
  - Donation trace view (from B's recursive CTE).
  - Budget vs actual per project, with revision and period-extension history.
  - Dashboards (Chart.js): daily/monthly/yearly in/out, running balance, top campaigns, retention ranking, open red flags.
  - Auditor page: list flags, resolve/dismiss.

## C5 — E2E tests & demo script · due Sat Dec 26
- **Depends on:** C2–C4, B2, B5
- **Blocks:** S2
- **Hand to:** **A**
- **Deliverables:** `tests/web/` (pytest + Flask test client, optional Playwright), `docs/demo-script.md`
- **Requirements:**
  - Tests per role: allowed pages work, forbidden pages return 403.
  - Full scenario test: register → KYC approve → create campaign → donate → webhook → statement shows it → outflow → explain → flags.
  - Security tests: SQL injection attempts in search/login fail safely; duplicate webhook ignored; webhook without secret rejected.
  - `docs/demo-script.md`: the exact click path for the 10–15 min demo, with the seed accounts to use.

## S1 / S2 — Report, slides, presentation (shared)
- Your report sections: web architecture, features, testing.
- You **drive the live demo** (≈ 5 min); prepare a backup screen recording in case something fails.

---

### Things others need from you
| Who | Needs | By |
|---|---|---|
| A, B | Repo + collaborators + board | Dec 13 |
| B | Feedback on interface contract (you are its consumer) | Dec 15 |
| A | Feedback on seed data usefulness for the demo | Dec 19 |
| All | Feature freeze build to rehearse with | Dec 26 noon |
