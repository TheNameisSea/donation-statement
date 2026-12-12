# GitHub Workflow Guide

How the 3 of us work in one repository without breaking each other's work.

## 1. One-time setup

1. **The member who has the local repo with the initial commit** creates an **empty, public** GitHub repo named `VinUni-database-project-<teamname>` (course naming rule; don't let GitHub add a README), then:
   ```bash
   git remote add origin https://github.com/<owner>/VinUni-database-project-<teamname>.git
   git push -u origin main
   ```
   and adds the other two as collaborators (Settings → Collaborators). C then creates the issues and board (member-c guide, T0).
2. Repo owner protects `main` (Settings → Branches → Add rule):
   - Require a pull request before merging, **1 approval**
   - Dismiss stale approvals when new commits are pushed
   - Do not allow force pushes / deletions
3. Every member:
   ```bash
   git clone https://github.com/<owner>/VinUni-database-project-<teamname>.git
   cd VinUni-database-project-<teamname>
   git config user.name  "Your Name"
   git config user.email "your-github-email"
   ```
4. Install the tools and MySQL settings in [conventions.md §1](conventions.md) (MySQL **8.0.16+**, `event_scheduler = ON`, Python 3.11+).
5. Once A3 adds `.env.example`, copy it to `.env` and fill in your local MySQL credentials. `.env` is git-ignored, so **never commit passwords**.
6. (Optional) create your own `CLAUDE.md` in the root for your AI assistant. It is git-ignored on purpose — team-wide rules belong in `DECISION.md` and these guides, not in CLAUDE.md.

## 2. Repository layout

```
README.md                 Project overview (milestone 1 deliverable)
DECISION.md               Shared decision log — source of truth
docs/
  idea.md                 Idea & design narrative
  guide/                  This guide, conventions, per-member task guides
  design/                 requirements, ERD, data dictionary, interface contract, security, red flags, performance
  demo-script.md          Live demo click path
db/
  schema/                 01_tables.sql, 02_indexes.sql, 03_partitions.sql
  procedures/             fn_*.sql helpers, one file per procedure (sp_*.sql)
  triggers/               trg_*.sql
  views/                  v_*.sql
  events/                 scheduled jobs (ev_*.sql)
  security/               roles, users, grants (no passwords committed)
  seed/                   reference data, sample data, bulk generator (generated/ is git-ignored)
  perf/                   benchmark queries, before/after EXPLAIN outputs
  build.sql               runs everything in order on an empty server
web/                      Flask app (see web/README.md)
tests/
  sql/                    00_helpers.sql, test_*.sql, run_all.sql
  security/               privilege tests (connect as each MySQL user)
  web/                    pytest: routes, RBAC, webhook, scenarios
```

**Reproducibility rule (graded):** `db/build.sql` must rebuild the whole database from nothing in this order: `DROP DATABASE IF EXISTS` → schema → functions → procedures → triggers → views → events → security → reference + sample data. Every SQL file must be re-runnable (`DROP ... IF EXISTS` / `CREATE OR REPLACE`). The bulk data for performance tests is loaded separately (it's too slow for every build).

**`db/build.sql` ownership:** A owns the file. Others add their `SOURCE` lines in the marked `[B]` / `[A]` sections **in the same PR as the files they add**, so `main` always builds.

## 3. Daily workflow

```bash
git switch main
git pull                                  # always start from fresh main
git switch -c feat/A3-ddl-core-tables     # one branch per task
# ... work, commit small and often ...
git push -u origin feat/A3-ddl-core-tables
# open a Pull Request on GitHub, assign the reviewer from your guide
```

Before opening the PR, update from main and re-test:
```bash
git fetch origin
git rebase origin/main            # or: git merge origin/main (simpler if you're unsure)
mysql -u root -p < db/build.sql   # Git Bash. PowerShell: mysql -u root -p -e "source db/build.sql"
mysql -u root -p donation_statement < tests/sql/run_all.sql   # no FAIL lines allowed
```
If you rebased a branch you had already pushed, push with `git push --force-with-lease` (only ever on **your own** branch).

Want early feedback, or need others to build on unfinished work (e.g. A3's schema)? Open a **Draft PR**. It shows the code without asking for a review yet.

### Branch names
`<type>/<task-id>-<short-description>`

| type | for |
|---|---|
| `feat` | new feature / DB object |
| `fix` | bug fix |
| `docs` | documentation only |
| `perf` | performance work |
| `test` | tests only |
| `decision` | a change to DECISION.md |

Examples: `feat/B1-sp-ingest-bank-event`, `docs/A7-design-document`, `decision/D-031-flag-thresholds`.

### Commit messages
`<type>(<task-id>): <what changed, imperative>`

```
feat(B2): add trigger blocking UPDATE/DELETE on ledger_entry
fix(C3): handle duplicate webhook delivery
docs(A2): add data dictionary for campaign tables
```

## 4. Pull requests

- **One task (or one clear part of a task) per PR.** Small PRs get reviewed fast.
- PR title = `[<task-id>] <title>`. Fill in the PR template (it appears automatically).
- **Reviewer** = the person named for that task in the member guides (summary table in [README.md](README.md)). If they cannot review within **24 h**, the third member may review instead.
- **How to review:** check out the branch (`git fetch && git switch <branch>`), run the build and tests yourself, and then check:
  - it meets the task's "Done when" list in the member guide
  - it follows DECISION.md and [conventions.md](conventions.md)
  - it has no secrets and no string-concatenated SQL
  - it does what *you* need from it, since you're usually the one who depends on it

  Use "Request changes" with concrete comments, or "Approve".
- Use **"Squash and merge"**. Delete the branch after merging.
- The author merges after approval (not the reviewer), so the author owns any fallout.
- If a PR **changes a procedure signature or a view's columns**, the author must update `docs/design/interface-contract.md` in the same PR and tag the member who consumes it.

## 5. Decisions

- Any change to an agreed design goes through `DECISION.md` (see the instructions at its top). Needs **all 3 approvals**.
- Discussions can happen in chat, but if it's not in DECISION.md, it isn't decided.

## 6. Issues & board

- One GitHub Issue per task ID (e.g. "A3 — DDL for core tables"), assigned to its owner, with its due date in the title or a milestone.
- Use a GitHub Project board with columns: `Todo → In progress → In review → Done`.
- Link PRs to issues with `Closes #12` in the PR description.
- Blocked? Comment on the issue and @-mention the person you are waiting for.

## 7. Conflict handling

- Conflicts most likely in `db/build.sql` and `README.md`: keep **both** sides' lines, keep the build order correct, re-run the build.
- Never `git push --force` to `main`. On your own branch, use `git push --force-with-lease` only after a rebase.
- Unsure? Ask before resolving — don't delete someone else's work.

## 8. Definition of Done (every task)

- [ ] Meets the acceptance criteria in the member guide
- [ ] `db/build.sql` runs cleanly on an empty MySQL 8.0.16+ server
- [ ] Tests for the task added and passing
- [ ] Docs updated (data dictionary / interface contract / README if relevant)
- [ ] Reviewed and approved by the assigned reviewer, merged to `main`
- [ ] Issue closed
