# Database Security Provisioning (B3)

No passwords, AES keys, or hash peppers are committed to this repository.

## Files

| File | Purpose |
|---|---|
| `01_roles.sql` | Creates MySQL roles (`r_public`, `r_user`, `r_auditor`, `r_admin`, `r_webhook`, `r_readonly`) and grants least-privilege `SELECT` on views / `EXECUTE` on procedures. |
| `02_users.sql` | Creates local login accounts (`web_public`, `web_user`, `web_auditor`, `web_admin`, `web_webhook`, `analyst`) from session variables and sets their default roles. |

## Provisioning with passwords

Passwords are passed as session variables when you run the build. `--init-command` runs plain SQL on the server, so
use `SET` statements there (the mysql client's `SOURCE` command does not work inside `--init-command`). Use the same
values as in your git-ignored `.env`:

```bash
# Git Bash / macOS / Linux
mysql -u root -p --init-command="SET @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @pw_web_auditor='<DB_AUDITOR_PASSWORD>', @pw_web_admin='<DB_ADMIN_PASSWORD>', @pw_web_webhook='<DB_WEBHOOK_PASSWORD>', @pw_analyst='<ANALYST_PASSWORD>', @aes_key=UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper='<ID_HASH_PEPPER>'" < db/build.sql
```

```powershell
# Windows PowerShell (no `<` redirection)
mysql -u root -p --init-command="SET @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @pw_web_auditor='<DB_AUDITOR_PASSWORD>', @pw_web_admin='<DB_ADMIN_PASSWORD>', @pw_web_webhook='<DB_WEBHOOK_PASSWORD>', @pw_analyst='<ANALYST_PASSWORD>', @aes_key=UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper='<ID_HASH_PEPPER>'" -e "source db/build.sql"
```

Alternatively, run the build interactively: `mysql -u root -p`, then type the `SET ...;` line and `source db/build.sql`
in the same session. The variables live only in that session, so nothing is written to disk.

Put the matching credentials in your local `.env` (see `.env.example`).

## Verifying privileges

```bash
python tests/security/test_privileges.py
```

Note: If your Flask app connects via `127.0.0.1` instead of `localhost` on TCP, MySQL treats `'user'@'127.0.0.1'` and `'user'@'localhost'` separately on some platforms; adjust `p_host` in a local copy or connect with `DB_HOST=localhost`.
