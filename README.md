# 📌 Donation Statement — Charity Cash-Flow Transparency Platform

COMP3030 Database Systems · Final Group Project · Fall 2026 · Repository: <https://github.com/TheNameisSea/donation-statement>

## 📄 Brief Description

In Vietnam, donating to charity often means transferring money to an influencer's personal account or to a newly created fund, and then trusting them. Three problems keep recurring:

1. **Influencers / KOLs keep donations.** When questioned, they publish a hand-made "statement" on A4 paper that nobody can verify.
2. **Funds collect but don't spend as promised**, or hold the money for months.
3. **Fake donation flexing**: people claim large donations they never made, or inflate the amount.

**Donation Statement** turns these unverifiable claims into checkable data. Every campaign registers a **dedicated bank account** that the platform monitors read-only; it never holds money. Donations are made through **VietQR** codes with a unique reference, and confirmed by the bank's transaction notification. Every incoming and outgoing transaction becomes an entry in an **append-only public ledger**. Owners must explain each outflow (project, invoice, evidence). The system automatically raises **red flags** for idle money, unexplained spending, repeated deadline extensions and mismatched transfers.

Anyone can open a campaign's statement, look up whether a claimed donation really happened, and trace a donation to the project it funded.

> Full idea & design: [`docs/idea.md`](docs/idea.md) · Decisions: [`DECISION.md`](DECISION.md)

## 🎯 Requirements

### Functional
- **Accounts & access:** register/login. Each account stores **one system role**, `USER`, `AUDITOR` or `ADMIN` (D-027). What else a user may do is **derived from data, not stored as a role**, so one person can be all of these at once (see *Who can do what* below).
- **Entity management:** create/edit/delete/search with filtering and sorting for organizations, campaigns, projects (sub-budgets), users and KYC requests.
- **Donation:** create a payment intent and show a VietQR code with a unique ref code; confirm automatically through the bank webhook (mocked for the demo); support anonymous donations.
- **Ledger:** record incoming/outgoing transactions from the bank feed: donations, anonymous income, spending, inter-campaign transfers and refunds. Bank facts are immutable; an auditor can only correct how a transaction was interpreted.
- **Accountability:** outflow explanations with evidence; budget revisions and campaign period extensions kept as public history.
- **Transparency:** public campaign statement, donation lookup ("flex checker"), donation trace, budget vs. actual.
- **Analytics & reporting:** daily/monthly/yearly in/out statistics, running balances and rankings (GROUP BY + window functions), dashboards.
- **Red flags:** high retention after the disbursement deadline, unexplained outflows, repeated extensions, transfer mismatches, overspend patched by budget increases, high overhead.

### Scope: must-have vs. stretch

| Must-have (the graded MVP) | Stretch (only if time allows) |
|---|---|
| Schema with full constraints, triggers, procedures, views, roles, encryption, concurrency control | Real bank integration (today: signed mock webhook, D-003) |
| Donation flow: payment intent → bank webhook → ledger, with idempotent ingestion | Admin and auditor dashboards (implemented) |
| Public statement, flex checker, donation trace, budget vs. actual | Inflow, outflow and balance charts (implemented) |
| Outflow explanations, budget and period history | Campaign proposal review (implemented) |
| Red flags (scheduled event) and analytics with GROUP BY + window functions | Monthly/yearly partition maintenance automation |
| Performance evidence on ≥ 1M transactions | |

### Non-functional
- **Integrity:** append-only ledger enforced by triggers; full constraint set (PK/FK/UNIQUE/CHECK); idempotent webhook ingestion.
- **Security:** least-privilege MySQL roles; AES-encrypted sensitive fields (national ID, phone, bank account numbers); hashed passwords; prepared statements only.
- **Auditability:** trigger-based audit log of every change to mutable data.
- **Performance:** indexing and partitioning, with before/after evidence on ≥ 1M transactions ([`docs/design/performance.md`](docs/design/performance.md): e.g. the public statement 353 ms → 1.4 ms, reproducible with `db/perf/`).
- **Privacy:** only dedicated campaign accounts are monitored; donors may stay anonymous publicly.
- **Reproducibility:** one script rebuilds the database with sample data from scratch.

## 🔑 Who can do what

Only the **system role** is stored (`user_account.role`, one value per account). Being *KYC-approved* is a **status** of the person, and *organization manager* is a **membership**, so both are derived from their own tables. That is how one person can be a donor, an authorized person and the manager of two organizations at the same time.

| Access level | How the system knows | Stored in |
|---|---|---|
| Public | not logged in | — |
| Donor | any logged-in account (`role = USER`) | `user_account.role` |
| Authorized person (may open campaigns) | the person's latest decided KYC request is `APPROVED` | `kyc_request` (history; can be revoked) |
| Organization manager | `member_role = MANAGER` for that organization | `org_member` (per organization) |
| Auditor | `role = AUDITOR` | `user_account.role` |
| Admin | `role = ADMIN` | `user_account.role` |

The web app connects to MySQL as a different least-privilege user per system role (D-026); campaign ownership and org management are checked inside each stored procedure.

## 🧱 Core Entities

| Entity | Purpose |
|---|---|
| `party` → `person`, `organization` | Who owns campaigns (specialization) |
| `user_account` | Login and one system role: `USER`, `AUDITOR` or `ADMIN` |
| `kyc_request` | Identity verification requests and admin decisions |
| `org_member` | People belonging to / managing an organization |
| `campaign` | Call for donations / fund; the unit of accountability |
| `bank`, `monitored_bank_account` | Dedicated bank account, 1:1 with a campaign, never reused |
| `project` | Sub-budget inside a campaign |
| `budget_revision` | History of budget changes |
| `campaign_period_history` | History of deadline extensions |
| `payment_intent` | Donation request with a unique ref code (VietQR) |
| `bank_transaction` | One bank transaction: immutable bank facts + our classification |
| `outflow_allocation` | How each outgoing payment is split (project, operating cost, refund) |
| `evidence` | Invoices, receipts, photos supporting an outgoing payment |
| `flag` | Automatically detected red flags on campaigns and owners |
| `audit_log` | Change history |
| `system_config` | Thresholds for red flags |

### Schema

![ERD](docs/design/erd.png)

- ERD with every relationship and the reasoning: [`docs/design/erd.md`](docs/design/erd.md) (source: [`erd.dbml`](docs/design/erd.dbml))
- DDL: [`db/schema/01_tables.sql`](db/schema/01_tables.sql) (19 tables, named PK/FK/UNIQUE/CHECK constraints) and [`02_indexes.sql`](db/schema/02_indexes.sql)
- Every column, type and constraint: [`docs/design/data-dictionary.md`](docs/design/data-dictionary.md); 3NF argument: [`normalization.md`](docs/design/normalization.md)
- Requirements and business rules: [`docs/design/requirements.md`](docs/design/requirements.md); design document: [`docs/design/design-document.pdf`](docs/design/design-document.pdf)

## 🔐 Security Details

| What | How |
|---|---|
| National ID, phone, counterparty account | `AES_ENCRYPT` in `aes-256-cbc` mode with a **random 16-byte IV per value**, stored as IV + ciphertext (`fn_encrypt` / `fn_decrypt`). The key is derived from `AES_KEY` in `.env` and passed per session as `@aes_key`; it is never stored in the database or the repository. Only the admin's KYC review (`sp_get_kyc_detail`) decrypts; public views never expose these fields. |
| Duplicate national IDs | A random IV makes equal values encrypt differently, so a **keyed hash** `SHA2(pepper + normalized ID)` with `UNIQUE` detects duplicates without revealing the ID (D-029). |
| Passwords | Salted SHA-256 (random 16-byte salt per account), checked only inside `sp_login`, which gives the same error for a wrong email or password and refuses `LOCKED` or `DEACTIVATED` accounts. |
| Database access | One MySQL user per system role (D-026). Application users have only `EXECUTE` on their procedures and `SELECT` on views, never direct table writes. |
| Bank webhook | Each call is signed with **HMAC-SHA256** over a timestamp and the raw body using `WEBHOOK_SECRET`; a wrong signature, changed body or timestamp older than 5 minutes is rejected before the database is touched (D-041). Only `web_webhook` may run `sp_ingest_bank_event`. |
| Audit | Triggers write every change of mutable data to `audit_log` with old/new values as JSON, the MySQL user **and the logged-in person** (`app_user_id`), plus the auditor's reason for corrections. |

## 🔄 Campaign Lifecycle and Closing

`DRAFT` → `ACTIVE` → `CLOSED`, or `DRAFT`/`ACTIVE` → `CANCELLED`.

- Only a KYC-approved person, or a manager of a verified organization, can create a campaign. It is activated only after an admin verifies its dedicated bank account.
- The collection period can be extended; every extension, with its reason, is kept in `campaign_period_history`, and too many extensions raise `REPEATED_EXTENSION`.
- **Closing requires a held balance of 0** (D-038). Leftover money must first leave the account in a way that is explained: spent on a project, refunded to the donor (a `REFUND` allocation), or transferred to another campaign (a paired transfer). Money still held after the disbursement deadline raises `HIGH_RETENTION`.
- Money that arrives after closing or cancellation is still recorded, because it is a bank fact, and raises `MONEY_AFTER_CLOSE`.
- A closed campaign's statement, history and flags stay public.

The [eight flag rules](docs/design/red-flags.md) run at seed time and hourly when the MySQL event scheduler is enabled. Auditors can also trigger a check from the web dashboard.

## 🔧 Tech Stack

| Layer | Technology |
|---|---|
| Database | **MySQL 8** (stored procedures, triggers, views, events, partitioning, roles) |
| Backend | Python **Flask** with raw parameterized SQL (no ORM) |
| Frontend | Single HTML page with vanilla JavaScript, calling the Flask JSON API |
| Payments | **VietQR** image generation; mock bank webhook (Casso/SePay-style payload) |
| Testing | SQL test scripts, pytest + Flask test client |
| Tools | MySQL Workbench, Git/GitHub |

## 👥 Team Members and Roles

| Member | GitHub | Role | Responsibilities |
|---|---|---|---|
| Do Chi Hai | [TheNameisSea](https://github.com/TheNameisSea) | Database Architect | Requirements, ERD, normalization, DDL, sample data, red-flag detection, performance tuning, design document |
| Pham Duy Phat | [phamduyphat](https://github.com/phamduyphat) | DB Logic & Security | Interface contract, stored procedures, triggers, roles/grants, encryption, views & analytics |
| Nguyen Vu Nhat Minh | [garan1610](https://github.com/garan1610) | Web & Integration | Flask app, auth/RBAC, CRUD UI, VietQR + mock bank, dashboards, end-to-end testing |

Detailed task division: [`docs/guide/`](docs/guide/README.md)

## 📅 Project Timeline

| Date (2026) | Milestone |
|---|---|
| Dec 13 | Team registration, topic, repository and README |
| Dec 14–16 | Requirements, ERD, 3NF schema, interface contract |
| Dec 17 | Core DDL merged, web skeleton with authentication |
| Dec 18 | Peer review of other teams' proposals |
| Dec 19–21 | Sample data, stored procedures, triggers, security, CRUD UI |
| Dec 22–23 | Views & analytics, donation flow, red flags, dashboards |
| Dec 24 | Performance tuning evidence |
| Dec 25 | **Design document submitted** (ERD, DDL, task division) |
| Dec 26 | Feature freeze, end-to-end testing |
| Dec 27 | **Final submission**: report and slides (PDF), code on GitHub |
| Dec 28 | **Final presentation** |

## 🚀 Getting Started

For an isolated demo, install [the web dependencies](web/requirements.txt) and run `python -m web.demo` with MySQL 8 on PATH. Open [the local site](http://127.0.0.1:5000/) and follow the [role walkthrough](docs/demo-script.md). The admin menu appears under the account name after administrator login. See [web tests](tests/web/README.md) for fresh-database verification.

1. Copy `.env.example` to `.env` and fill in real secrets (never commit `.env`).
2. Rebuild the database, schema and sample data from an empty MySQL 8 server (passwords and keys are passed as session variables; see [`db/security/README.md`](db/security/README.md) for the full command):

   ```bash
   mysql -u root -p --init-command="SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>', @pw_web_public = '...', ..." < db/build.sql
   ```
3. Run the SQL tests: `mysql -u root -p donation_statement < tests/sql/run_all.sql` (every test prints PASS or FAIL).
4. Run the web app and the mock bank: see [`web/README.md`](web/README.md) (in Vietnamese; it is the run guide for the demo, this file is the project overview). Demo accounts are listed in [`db/seed/README.md`](db/seed/README.md).
