# Sample data (DEMO ONLY)

Everything in this folder is **fictional demo data** for development, tests and the presentation. The people,
organizations, ID numbers, phone numbers and bank accounts are made up. The demo password is published below on
purpose. **Never load this into a real deployment.**

| File | What | Loaded by `db/build.sql` |
|---|---|---|
| `01_reference.sql` | Banks (NAPAS BIN) and `system_config` thresholds | yes |
| `02_sample_entities.sql` | People, organizations, KYC, campaigns, accounts, projects, revisions, extensions (A4 part 1) | yes |
| `03_sample_money.sql` | 275 bank transactions, 245 payment intents, allocations, evidence, a budget revision and a campaign close (A4 part 2). **Generated** by `tools/gen_sample_money.py` | yes |
| `04_detect_flags.sql` | First run of `sp_detect_flags` (A5): raises the 8 scenario flags | yes |
| `generate_bulk.py` + `bulk_load.sql` | ~1M transactions for performance tests (A6) | **no**, run separately |

## Building with encrypted sample IDs

National IDs and phones are encrypted with the key from your `.env` (D-029); the key is never committed. Pass the
same values as `AES_KEY` and `ID_HASH_PEPPER` in your `.env`, so the web app can decrypt them in the admin KYC page:

```bash
mysql -u root -p --init-command="SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>'" < db/build.sql
```

PowerShell (it has no `<` redirection):

```powershell
mysql -u root -p --init-command="SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>'" -e "source db/build.sql"
```

Without `--init-command` the build still works; persons just have no encrypted ID/phone, and the build prints a `NOTE`.

## Demo accounts

Password for **every** account: `Demo@2026`

| user_id | Email | Role | Who |
|---|---|---|---|
| 1 | admin@example.com | ADMIN | Trần Quốc Bảo, verifies KYC / organizations / accounts |
| 2 | auditor@example.com | AUDITOR | Lê Thị Thu Hà, resolves flags, corrects transactions |
| 3 | tuan.travel@example.com | USER, authorized | KOL "Tuấn Travel": campaigns 2, 3, 13 |
| 4 | lananh.vlog@example.com | USER, authorized | KOL "Lan Anh Vlog": campaigns 4, 7, 14; manager of unverified org 28 |
| 5 | khanh.thiennguyen@example.com | USER, authorized | KOL "Khánh Thiện Nguyện": campaigns 8, 9, 10. KYC rejected once, then approved |
| 6 | mai.vo@example.com | USER, authorized | Manager of org 25 (campaigns 1, 12), member of org 26 |
| 7 | long.hoang@example.com | USER, authorized | Manager of orgs 26 (campaigns 5, 11) and 27 (campaign 6) |
| 8, 9 | tam.bui@, trang.dang@example.com | USER, KYC pending | For the admin KYC review demo |
| 10-23 | an.nguyen@ ... yen.cao@example.com | USER | Donors |
| 24 | huy.ta@example.com | USER, **LOCKED** | For the admin user page |

## Organizations

| party_id | Name | State |
|---|---|---|
| 25 | Quỹ Từ thiện Ánh Dương | verified; manager 6 |
| 26 | Quỹ Vì Trẻ Em Vùng Cao | verified; manager 7, member 6 |
| 27 | Nhóm Thiện Nguyện Mái Ấm | verified; manager 7 |
| 28 | CLB Thiện Nguyện Hướng Dương | **not verified** (admin verification demo) |

## Campaigns and the scenario each one carries

The collection window runs from `collect_start` through `collect_end`, inclusive. Both dates use the build day (`D = @d0`) as their reference. For a build on 22/12/2026, D−60 is 23/10/2026 and D+20 is 11/01/2027. The disbursement deadline and the final accounting closure (`closed_at`) are separate milestones. Draft and cancelled campaigns show their scheduled dates.

`account_id` = `campaign_id`. Part 2 adds the money; `04_detect_flags.sql` then runs the red-flag detector once, so a fresh build already shows each scenario's flag (list and formulas: [`docs/design/red-flags.md`](../../docs/design/red-flags.md)).

| # | Campaign | Owner | Opens (collect_start) | Closes (collect_end) | Status | Scenario (part 2 money → expected result) |
|---|---|---|---|---|---|---|
| 1 | Lũ miền Trung 2026 | org 25 | D−60 | D+20 | ACTIVE | Healthy: donations, a 50M outflow split over projects 1 and 2 with invoice + photo, a partial refund; transfer **to campaign 11** completed (both halves paired) → no flags, fully explained |
| 2 | Áo ấm cho em vùng cao 2026 | KOL 3 | D−200 | D−120 | ACTIVE | Still holds ~90% → `HIGH_RETENTION` |
| 3 | Xây cầu dân sinh bản Nà Ngần | KOL 3 | D−160 | D+20 | ACTIVE | Extended four times → `REPEATED_EXTENSION` |
| 4 | Bữa cơm 0 đồng Sài Gòn | KOL 4 | D−90 | D+30 | ACTIVE | Outflows never explained → `UNEXPLAINED_OUTFLOW` |
| 5 | Trường học cho em Hà Giang | org 26 | D−100 | D+15 | ACTIVE | Transfer out to campaign 11 that never arrives → `TRANSFER_MISMATCH` |
| 6 | Tủ sách cộng đồng | org 27 | D−80 | D−20 | ACTIVE | Project 12 overspent, then its budget raised → `BUDGET_PATCHED` (revision made in part 2, after the spend) |
| 7 | Hỗ trợ bệnh nhi ung thư | KOL 4 | D−70 | D+30 | ACTIVE | 40% of outflow is operating cost → `HIGH_OVERHEAD` |
| 8 | Mùa đông ấm 2026 - Đợt 1 | KOL 5 | D−180 | D−120 | ACTIVE | Money moved 8 → 9 → 10 by transfers, so 8 and 9 look spent while ~90% of what the owner received from donors is still held → `OWNER_HIGH_RETENTION` on party 5 |
| 9 | Mùa đông ấm 2026 - Đợt 2 | KOL 5 | D−150 | D−100 | ACTIVE | Money moved 8 → 9 → 10 by transfers, so 8 and 9 look spent while ~90% of what the owner received from donors is still held → `OWNER_HIGH_RETENTION` on party 5 |
| 10 | Mùa đông ấm 2026 - Đợt 3 | KOL 5 | D−60 | D+60 | ACTIVE | Money moved 8 → 9 → 10 by transfers, so 8 and 9 look spent while ~90% of what the owner received from donors is still held → `OWNER_HIGH_RETENTION` on party 5 |
| 11 | Quỹ học bổng Ươm Mầm | org 26 | D−120 | D+45 | ACTIVE | Extended once. Receives the completed transfer from 1; target of 5's missing transfer |
| 12 | Nước sạch cho bản Phìn Hồ | org 25 | D−120 | D−60 | CLOSED | Fully spent, then **closed in part 2**, then a donation arrives → `MONEY_AFTER_CLOSE` |
| 13 | Tết ấm 2027 | KOL 3 | D+20 | D+60 | DRAFT | Account not verified yet (activation demo, can be deleted) |
| 14 | Mổ tim cho bé Na | KOL 4 | D−40 | D+20 | CANCELLED | Cancelled before activation, no money |

Also for part 2: a donation with the wrong amount (recorded at the bank amount), one with a missing ref code
(`ANONYMOUS_IN`), and a refund of an anonymous transfer.

## Sample money (A4 part 2)

`03_sample_money.sql` is **generated**: edit `tools/gen_sample_money.py` and run `python db/seed/tools/gen_sample_money.py`.
The generator uses a fixed random seed, so the output is identical on every run. Before writing, it checks that:
- no balance ever goes negative;
- allocations stay within their outflow, and refunds within the refunded transaction (same campaign);
- transfer pairs are consistent;
- campaign 12 is at 0 when it closes.

It also writes `tests/sql/test_sample_money.sql`, the expected outcome:
- the type, intent match and transfer pair of every bank transaction, compared by `bank_txn_id`;
- one check per scenario above.

The file has two parts:
1. **Scenario data**: what the bank reports (the webhook payload fields), the donors' payment intents, the managers'
   allocations and evidence, a budget revision and a campaign close.
2. **Replay through the real procedures**, in time order, with `SET TIMESTAMP` set to each step's time:
   `sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_allocate_outflow`, `sp_add_evidence`, `sp_revise_budget`
   and `sp_close_campaign`. Nothing is inserted directly, so the sample data can't break a business rule, and any
   failed step stops the build. `test_sample_money.sql` then checks the result, which makes it the acceptance test of
   B's ingestion (classification, intent matching, transfer pairing).

Ref codes are generated by `sp_create_payment_intent`, so they differ between builds; everything else is identical.
Ingestion encrypts counterparty account numbers with `@aes_key`. If you build without it, the seed uses a throwaway
key for that build (and prints a `NOTE`), so those values can't be decrypted later.

Edge cases included:
- an anonymous donor;
- a donation paid with less than promised (recorded at the bank amount);
- a payment without its ref code (`ANONYMOUS_IN`);
- a payment made after its intent expired (`ANONYMOUS_IN`, intent left unmatched);
- a money transfer sent by mistake and refunded in full;
- a partial refund of a donation;
- one outflow split over two projects plus operating cost.
