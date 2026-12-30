# Red flags (task A5)

Red flags turn the ledger into accountability: they point at campaigns and owners that hold money, hide spending or bend
their own rules. They are computed by the database from bank facts, never typed by a person.

- Code: [`db/procedures/sp_detect_flags.sql`](../../db/procedures/sp_detect_flags.sql),
  [`sp_resolve_flag.sql`](../../db/procedures/sp_resolve_flag.sql), [`db/events/ev_detect_flags.sql`](../../db/events/ev_detect_flags.sql)
- Tests: [`tests/sql/test_flags.sql`](../../tests/sql/test_flags.sql) (33 cases); two-session demo 5 in [`tests/concurrency/`](../../tests/concurrency/)
- Decisions: D-013, D-014, D-016, D-017, D-019, D-036, D-038. Rules: BR-36 (one target), BR-37 (one open flag per target and type), BR-38 (never deleted, note required).

## 1. Terms

| Term | Formula (per campaign, from `v_campaign_balance`) |
|---|---|
| Received | sum of `IN` transactions (`DONATION` + `ANONYMOUS_IN` + `TRANSFER_IN`) |
| Refunded | sum of `REFUND` allocations |
| Disbursed | sum of `OUT` transactions (`OUTFLOW` + `TRANSFER_OUT`) − refunded |
| Held | received − all `OUT` transactions (what is still in the account) |
| Spending | `PROJECT_SPEND` + `OPERATING_COST` allocations (refunds give money back; they are not spending) |
| Internal transfer | a `TRANSFER_IN`/`TRANSFER_OUT` whose counterparty account belongs to a campaign of the **same owner** |

## 2. The eight flags

Every threshold is a row in `system_config`, which an admin can change with `sp_update_config`. There are no magic numbers in the SQL.

| # | Flag | Target | Severity | Rule | `system_config` keys (default) |
|---|---|---|---|---|---|
| F1 | `HIGH_RETENTION` | campaign | HIGH | An `ACTIVE` campaign holds more than X% of what it received, N days after its **own** disbursement deadline (D-013). | `retention_max_pct` (30), `retention_grace_days` (30) |
| F2 | `OWNER_HIGH_RETENTION` | owner (party) | HIGH | Same test over all of an owner's campaigns past deadline + grace, **ignoring internal transfers** (D-036). Raised only if internal transfers happened (see below). | same as F1 |
| F3 | `REPEATED_EXTENSION` | campaign | MEDIUM | The disbursement deadline was pushed later more than K times (D-014). | `extension_max_count` (2) |
| F4 | `UNEXPLAINED_OUTFLOW` | campaign | MEDIUM | An `OUTFLOW` older than N days is not fully explained: allocations ≠ amount, or no evidence (BR-30, BR-34). One flag lists all such payments. | `unexplained_outflow_days` (7) |
| F5 | `TRANSFER_MISMATCH` | sending campaign | HIGH | A `TRANSFER_OUT` older than N days has no matching `TRANSFER_IN` (D-016). | `transfer_unpaired_days` (3) |
| F6 | `BUDGET_PATCHED` | campaign | MEDIUM | A project's budget was **raised** after the money already spent on it exceeded the old budget (D-017). | — |
| F7 | `HIGH_OVERHEAD` | campaign | LOW | Operating cost is more than Y% of spending (D-019). | `overhead_max_pct` (15) |
| F8 | `MONEY_AFTER_CLOSE` | campaign | HIGH | Money arrived at a `CLOSED` or `CANCELLED` campaign (D-038). | — |

### Why the rules are written this way

- **F1 uses each campaign's own deadline** (D-013), so a young campaign that is still collecting is never punished for holding money.
- **F2 closes the "move it to a newer campaign" loophole.** An owner can transfer money from an old campaign to a new one, so the old one looks spent and the new one isn't past its deadline yet. F2 ignores those internal transfers, so the money still counts as held by the old campaigns.
  - **Raised only when internal transfers exist.** Without them, an owner's ratio is a weighted average of its campaigns' ratios, so it can never exceed the worst campaign's, and F1 already reports that campaign. Requiring an internal transfer keeps every F2 flag meaningful and avoids double-flagging (owner 3 in the sample data).
  - **Capped by what the owner really holds.** "Held" is limited to the owner's current balance across all campaigns. If the newer campaign then really spends the money, the flag clears.
- **F4 groups by campaign.** BR-37 allows one open flag per target and type, so one flag lists every unexplained payment. It stays useful: the owner sees a single to-do.
- **F5 checks both ends of the pair link.** Ingestion stores `paired_txn_id` on the half that arrives second, so a `TRANSFER_OUT` is unmatched only if it has no link and no `TRANSFER_IN` points at it.
- **F6 counts spending from when the money left the account** (`occurred_at` of the outflow), not from when it was explained, so explaining late can't hide the overspend.
- **F7 measures operating cost against spending,** not against the raw outflow total. Refunds aren't spending, and unexplained money is F4's job.
- **F8 is raised by two paths.** `sp_ingest_bank_event` raises it at once; the detector raises it too, for data loaded without the procedure (the A6 bulk load).

## 3. Expected flags on the sample data

`db/build.sql` runs the detector once (`db/seed/04_detect_flags.sql`). Sample dates are relative to the build day, so every rebuild gives this list:

| Target | Flag | Details (as generated) |
|---|---|---|
| Campaign 2 | `HIGH_RETENTION` | Holds 95% of received money (398,000,000 of 418,000,000 VND) 60 days after the disbursement deadline |
| Owner 5 (KOL "Khánh Thiện Nguyện") | `OWNER_HIGH_RETENTION` | Still holds 98% of donor money (602,000,000 of 617,000,000 VND); 850,000,000 VND was moved to the owner's own campaigns |
| Campaign 3 | `REPEATED_EXTENSION` | Disbursement deadline extended 4 times (limit 2) |
| Campaign 4 | `UNEXPLAINED_OUTFLOW` | 3 outgoing payments totalling 45,000,000 VND not fully explained after 7 days |
| Campaign 5 | `TRANSFER_MISMATCH` | 1 transfer out of 50,000,000 VND never arrived at the receiving campaign |
| Campaign 6 | `BUDGET_PATCHED` | Project budget raised from 60,000,000 to 75,000,000 VND after 70,000,000 VND had been spent |
| Campaign 7 | `HIGH_OVERHEAD` | Operating cost is 40% of spending |
| Campaign 12 | `MONEY_AFTER_CLOSE` | 2,000,000 VND arrived while the campaign was closed |

There are no flags on the healthy campaign 1 (completed transfer, refund, 1% overhead), on campaigns 8 and 9 (they look spent; the owner flag catches them), or on campaigns 10, 11, 13 and 14.

## 4. Lifecycle of a flag

```
           sp_detect_flags (hourly)                       sp_resolve_flag (auditor, note required)
condition true ───────────────▶ OPEN ──────────────────────────────────────▶ RESOLVED / DISMISSED
                                  ▲                                                   │
                                  └──── raised again only if still true ◀─────────────┘
                                        after flag_reopen_days (30)
```

- **No duplicates.** The detector skips a target that already has an `OPEN` flag of that type, and `UNIQUE (open_key)` enforces it in the table too (BR-37).
- **Only an auditor closes a flag.** Auditors are independent of the platform operator, so an admin can't. `RESOLVED` means the owner fixed it; `DISMISSED` means it wasn't a real problem. A flag isn't closed automatically when the condition stops being true: an auditor confirms it, and the history stays.
- **Re-raise rule.** After a flag is closed, the same type for the same target isn't raised again for `flag_reopen_days`. Without that, a dismissed flag would come straight back on the next hourly run. If the condition is still true after the window, it is raised again as a new row.
- **Never deleted.** `trg_flag_before_delete` blocks deletes, and the audit trigger logs every insert and update (BR-38).

## 5. Running it

| How | What |
|---|---|
| Automatically | `ev_detect_flags` runs every hour (needs `event_scheduler = ON`). For the live demo: `ALTER EVENT ev_detect_flags ON SCHEDULE EVERY 1 MINUTE;` |
| On demand | `CALL sp_detect_flags();` (granted to `r_auditor` for a "check now" button). It returns `flags_raised`. |
| Resolve | `CALL sp_resolve_flag(p_actor_user_id, p_flag_id, 'RESOLVED' or 'DISMISSED', p_note);` |
| Read | `v_flags_open` (auditor, admin, analyst: full details); `v_flags_open_public` (everyone: type and campaign) |

## 6. Concurrency (C-16)

- **Runs never overlap.** `GET_LOCK('ev_detect_flags', 0)` returns at once; if another run holds the lock, this one returns `SKIPPED`. Two-session demo 5 shows the second run skipping and a later run raising nothing new.
- **Ingestion may raise the same flag at the same moment.** `sp_ingest_bank_event` can insert `MONEY_AFTER_CLOSE` between the detector's check and its insert. `UNIQUE (open_key)` then gives 1062, the detector's insert is undone, and it retries once; the retry skips the flag that now exists. After 3 conflicts it gives up and the next hourly run picks up the rest.
- **An auditor resolves at the same time.** `sp_resolve_flag` takes a locking read of the flag row, so a second auditor gets `'Flag is not open'`. Each detector statement reads a fresh snapshot, so a flag resolved a moment ago counts as recently closed and isn't reopened.
