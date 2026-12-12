# GitHub Workflow Guide

How the 3 of us work in one repository without breaking each other's work.

## 1. One-time setup

1. **Repo owner** creates a **public** GitHub repo named `VinUni-database-project-<teamname>` (course naming rule), pushes the local repo, and adds the other two as collaborators (Settings → Collaborators).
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
4. Copy `.env.example` → `.env` and fill in your local MySQL credentials. `.env` is git-ignored — **never commit passwords**.
5. (Optional) create your own `CLAUDE.md` in the root for your AI assistant. It is git-ignored on purpose — team-wide rules belong in `DECISION.md` and these guides, not in CLAUDE.md.

## 2. Repository layout

```
README.md                 Project overview (milestone 1 deliverable)
DECISION.md               Shared decision log — source of truth
docs/
  idea.md                 Idea & design narrative
  guide/                  This guide + per-member task guides
  design/                 ERD, data dictionary, interface contract, perf report
db/
  schema/                 01_tables.sql, 02_indexes.sql, 03_partitions.sql ...
  procedures/             one file per procedure (sp_*.sql)
  triggers/               one file per trigger group (trg_*.sql)
  views/                  v_*.sql
  events/                 scheduled jobs (ev_*.sql)
  security/               roles, users, grants
  seed/                   sample data + bulk data generator
  perf/                   benchmark queries, EXPLAIN outputs
  build.sql               runs everything in order on an empty server
web/                      Flask app
tests/                    SQL tests + web/E2E tests
```

**Reproducibility rule (graded):** `db/build.sql` must rebuild the whole database from nothing — `DROP DATABASE IF EXISTS` → schema → procedures → triggers → views → security → seed. Every SQL file must be re-runnable (`DROP ... IF EXISTS` / `CREATE OR REPLACE`).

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
git rebase origin/main      # or: git merge origin/main
mysql -u root -p < db/build.sql   # the full build must still succeed
```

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

Examples: `feat/B1-sp-ingest-bank-event`, `docs/A6-design-document`, `decision/D-026-flag-thresholds`.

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
- **Reviewer** = the person named for that task in the member guides. If they cannot review within **24 h**, the third member may review instead.
- Reviewer checks: it builds from scratch (`db/build.sql`), meets the task's acceptance criteria, follows DECISION.md, no secrets, no string-concatenated SQL.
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
- [ ] `db/build.sql` runs cleanly on an empty MySQL 8 server
- [ ] Tests for the task added and passing
- [ ] Docs updated (data dictionary / interface contract / README if relevant)
- [ ] Reviewed and approved by the assigned reviewer, merged to `main`
- [ ] Issue closed
