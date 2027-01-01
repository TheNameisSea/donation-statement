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
- **Performance:** indexing and partitioning, with before/after evidence on ≥ 1M transactions ([`docs/design/performance.md`](docs/design/performance.md): e.g. the public statement 353 ms → 1.4 ms, the web statement page 1.38 s → 1.3 ms and the flex checker 2.5 s → 2.2 ms, reproducible with `db/perf/`).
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
| `campaign_request` | Campaign proposal from a user not yet verified, reviewed by an admin (D-040, D-042) |

### Schema

![ERD](docs/design/erd.png)

- ERD with every relationship and the reasoning: [`docs/design/erd.md`](docs/design/erd.md) (source: [`erd.dbml`](docs/design/erd.dbml))
- DDL: [`db/schema/01_tables.sql`](db/schema/01_tables.sql) (19 core tables, named PK/FK/UNIQUE/CHECK constraints), [`03_campaign_request.sql`](db/schema/03_campaign_request.sql) (campaign proposals, D-040) and [`02_indexes.sql`](db/schema/02_indexes.sql)
- Every column, type and constraint: [`docs/design/data-dictionary.md`](docs/design/data-dictionary.md); 3NF argument: [`normalization.md`](docs/design/normalization.md)
- Requirements and business rules: [`docs/design/requirements.md`](docs/design/requirements.md); design document: [`docs/report/design-report.pdf`](docs/report/design-report.pdf) (generated from [`design-document.src.md`](docs/design/design-document.src.md), see [`docs/report/README.md`](docs/report/README.md))

## 🔐 Security Details

| What | How |
|---|---|
| National ID, phone, counterparty account | `AES_ENCRYPT` in `aes-256-cbc` mode with a **random 16-byte IV per value**, stored as IV + ciphertext (`fn_encrypt` / `fn_decrypt`). The key is derived from `AES_KEY` in `.env` and passed per session as `@aes_key`; it is never stored in the database or the repository. Only the admin's KYC review (`sp_get_kyc_detail`) decrypts; public views never expose these fields. |
| Duplicate national IDs | A random IV makes equal values encrypt differently, so a **keyed hash** `SHA2(pepper + normalized ID)` with `UNIQUE` detects duplicates without revealing the ID (D-029). |
| Passwords | Salted SHA-256 (random 16-byte salt per account), checked only inside `sp_login`, which gives the same error for a wrong email or password and refuses `LOCKED` or `DEACTIVATED` accounts. |
| Database access | One MySQL user per system role (D-026). Application users have only `EXECUTE` on their procedures and `SELECT` on views, never direct table writes. |
| Bank webhook | Each call is signed with **HMAC-SHA256** over a timestamp and the raw body using `WEBHOOK_SECRET`; a wrong signature, changed body or timestamp older than 5 minutes is rejected before the database is touched (D-041). Only `web_webhook` may run `sp_ingest_bank_event`. |
| SQL injection | Every web query is parameterized and every write is a stored procedure call; sort columns come from a whitelist; the procedures use no dynamic SQL; the flex checker escapes `LIKE` wildcards. Checked statically and live by `tests/security/test_sqli.py`. |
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
| Testing | SQL test scripts, Python `unittest` + Flask test client |
| Tools | MySQL Workbench, Git/GitHub |

## 👥 Team Members and Roles

| Member | GitHub | Role | Responsibilities |
|---|---|---|---|
| Do Chi Hai | [TheNameisSea](https://github.com/TheNameisSea) | Database Architect | Requirements, ERD, normalization, DDL, sample data, red-flag detection, performance tuning, design document |
| Pham Duy Phat | [phamduyphat](https://github.com/phamduyphat) | DB Logic & Security | Interface contract, stored procedures, triggers, roles/grants, encryption, views & analytics |
| Nguyen Vu Nhat Minh | [garan1610](https://github.com/garan1610) | Web & Integration | Flask app, auth/RBAC, CRUD UI, VietQR + mock bank, dashboards, end-to-end testing |

Detailed task division: [`docs/guide/`](docs/guide/README.md)

## 📅 Project Timeline

| Date | Milestone |
|---|---|
| Dec 13, 2026 | Team registration, topic, repository and README |
| Dec 14–16 | Requirements, ERD, 3NF schema, interface contract |
| Dec 17 | Core DDL merged, web skeleton with authentication |
| Dec 18 | Peer review of other teams' proposals |
| Dec 19–21 | Sample data, stored procedures, triggers, security, concurrency control, CRUD UI |
| Dec 22–24 | Views & analytics, donation flow, signed webhook, red flags, dashboards |
| Dec 25 | **Design document submitted** (ERD, DDL, task division) |
| Dec 26–30 | Web integration, admin/auditor pages, performance tuning on 1M transactions |
| Jan 1, 2027 | **Final submission**: report and slides (PDF), code on GitHub |
| Jan 11 / Jan 15, 2027 | **Final presentation** and live demo |

## 📦 Final Submission

| Item | Where |
|---|---|
| Report summary (PDF) | [`docs/report/final-report.pdf`](docs/report/final-report.pdf) (LaTeX source next to it) |
| Presentation slides (PDF) | [`docs/slides/final-slides.pdf`](docs/slides/final-slides.pdf) (PowerPoint source next to it) |
| Design document | [`docs/report/design-report.pdf`](docs/report/design-report.pdf) |
| Demo walkthrough | [`docs/demo-script.md`](docs/demo-script.md) |
| Performance evidence | [`docs/design/performance.md`](docs/design/performance.md), raw results in [`db/perf/results/`](db/perf/results/) |
| Source code and commit history | this repository (<https://github.com/TheNameisSea/donation-statement>); setup and sample data below |

The live demo runs on the small sample data (`db/build.sql`) so every number on screen can be checked by hand; the
performance figures in the report and slides come from the separate 1M-transaction data set (see *Performance data* below).

## 🚀 Getting Started

Everything below runs on Windows, macOS or Linux. Commands are run from the repository root. Windows users can use
PowerShell or Git Bash; where they differ, both are shown.

### Prerequisites

- **MySQL 8.0** (tested on 8.0.46) with `mysql` and `mysqld` on `PATH`
- **Python 3.11+**
- Git

```bash
git clone https://github.com/TheNameisSea/donation-statement.git
cd donation-statement
python -m venv .venv
# PowerShell: .\.venv\Scripts\Activate.ps1      Git Bash: source .venv/Scripts/activate      macOS/Linux: source .venv/bin/activate
pip install -r web/requirements.txt
```

### Option A: one-command demo (recommended)

```bash
python -m web.demo
```

This starts a **private MySQL server** on port 3317 (data in `.mysql-demo/web`, git-ignored), generates random
secrets and MySQL passwords, builds the whole database with the sample data from `db/build.sql`, and runs the web app
at <http://127.0.0.1:5000/>. Your own MySQL server is not touched. The first start takes about a minute; later starts
reuse the data. Press Ctrl+C to stop. On Windows, `web\start.cmd` does the same.

Log in with any [demo account](db/seed/README.md#demo-accounts); every account uses the password `Demo@2026`
(for example `admin@example.com`, `auditor@example.com`, `lananh.vlog@example.com`, `an.nguyen@example.com`).
Then follow the [demo walkthrough](docs/demo-script.md). The web interface is in Vietnamese; the
[web guide](web/README.md) explains every page.

### Option B: your own MySQL server

1. **Configure.** Copy `.env.example` to `.env` (git-ignored) and replace every `change-me`. Generate secrets with
   `python -c "import secrets; print(secrets.token_hex(32))"`.
2. **Build the database and load the sample data.** `db/build.sql` drops and recreates the `donation_statement`
   database: schema, indexes, functions, procedures, triggers, views, events, roles, MySQL users and the sample data
   (24 people, 4 organizations, 14 campaigns covering every lifecycle state and red-flag scenario, 275 bank transactions). Keys and passwords
   are passed as session variables, so they are never written to a file. Use the same values as in `.env`:

   ```bash
   # Git Bash / macOS / Linux
   mysql -u root -p --init-command="SET @aes_key=UNHEX(SHA2('<AES_KEY>',256)), @hash_pepper='<ID_HASH_PEPPER>', @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @pw_web_auditor='<DB_AUDITOR_PASSWORD>', @pw_web_admin='<DB_ADMIN_PASSWORD>', @pw_web_webhook='<DB_WEBHOOK_PASSWORD>', @pw_analyst='<ANALYST_PASSWORD>'" < db/build.sql
   ```

   ```powershell
   # PowerShell (no `<` redirection)
   mysql -u root -p --init-command="SET @aes_key=UNHEX(SHA2('<AES_KEY>',256)), @hash_pepper='<ID_HASH_PEPPER>', @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @pw_web_auditor='<DB_AUDITOR_PASSWORD>', @pw_web_admin='<DB_ADMIN_PASSWORD>', @pw_web_webhook='<DB_WEBHOOK_PASSWORD>', @pw_analyst='<ANALYST_PASSWORD>'" -e "source db/build.sql"
   ```

   The build ends with the red-flag detector, so the sample campaigns already show their flags. To run the hourly
   detector and the report refresh, enable the event scheduler: `SET GLOBAL event_scheduler = ON;`.
3. **Run the web app:** `python -m flask --app web.app run --host 127.0.0.1 --port 5000`, then open
   <http://127.0.0.1:5000/>.
4. **Simulate the bank.** Create a donation in the web app to get its reference code, then send the signed bank
   notification (or use *Admin → Giả lập ngân hàng* in the web app):

   ```bash
   python -m web.mock_bank --bin 970436 --account 1031000001 --amount 500000 --content "<REF_CODE> ung ho"
   ```

   Sending the same `--txn-id` again returns `DUPLICATE`: a bank event is recorded only once (D-005).

### Running the tests

| What | Command | Expected |
|---|---|---|
| SQL tests (constraints, seed, flags, performance, procedures, triggers, views, admin review) | `mysql -u root -p donation_statement < tests/sql/run_all.sql` (PowerShell: `-e "source tests/sql/run_all.sql"`) | 348 PASS, 0 FAIL |
| Privileges of each MySQL user | `python tests/security/test_privileges.py` | 30 passed |
| SQL injection: static scan of `db/` and `web/`, then injection inputs against the live database | `python tests/security/test_sqli.py` | 15 passed (5 static only without DB settings) |
| Flex-checker procedure as `web_public` | `python tests/perf/test_flex_lookup.py` | 8 passed |
| Web unit tests (mocked database) | `python -m unittest discover -s tests -v` | 12 tests OK |
| Web end-to-end tests (own temporary MySQL on port 3319) | `python -m unittest discover -s tests/web -v` | 7 tests OK, about 2 minutes |
| Two-session concurrency demos (rebuilds the database) | `MYSQL="mysql -u root -p<pw>" bash tests/concurrency/run_demo.sh` (Git Bash) | each race prevented, see [`concurrency.md`](docs/design/concurrency.md) |

Run the SQL tests on a fresh build: some tests add data. The Python tests read the connection settings from `.env`.

### Performance data (optional, about 20 minutes)

The sample data is small on purpose, so the demo is readable. The performance evidence uses a separate data set of
**about 1,015,000 bank transactions** over 2024–2026 (500 campaigns, 20,000 donors), generated with a fixed seed.
Load it only into a throwaway server:

```bash
# after a fresh db/build.sql on a test server at port 3307 (Git Bash)
python db/perf/bulk_data.py --port 3307                                                       # generate and load ~1M rows
MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/run_all.sh  # every tuning step
MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/paired.sh   # headline before/after
```

The loader uses `LOAD DATA LOCAL INFILE` (it turns `local_infile` on if the user may). See
[`docs/design/performance.md`](docs/design/performance.md) §8 for details.
