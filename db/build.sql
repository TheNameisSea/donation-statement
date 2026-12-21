-- db/build.sql : rebuilds the whole database from an empty server. Owner: A (github-workflow.md §2).
-- Run from the repo root (to also encrypt the sample IDs, see db/seed/README.md):
--   Git Bash:   mysql -u root -p < db/build.sql
--   PowerShell: mysql -u root -p -e "source db/build.sql"
-- Others add their SOURCE lines in the marked sections in the same PR as the files they add.

DROP DATABASE IF EXISTS donation_statement;
CREATE DATABASE donation_statement CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE donation_statement;
SET NAMES utf8mb4;
SET time_zone = '+07:00';

-- [A] schema
SOURCE db/schema/01_tables.sql;
SOURCE db/schema/02_indexes.sql;

-- [B] functions (fn_*.sql)
-- [B] procedures (sp_*.sql)
-- [B] triggers (trg_*.sql)
-- [B] views (v_*.sql)
-- [B] events (ev_*.sql)
-- [B] security (roles, users, grants)

-- [A] seed data
SOURCE db/seed/01_reference.sql;
SOURCE db/seed/02_sample_entities.sql;     -- demo data; pass @aes_key/@hash_pepper to encrypt IDs (db/seed/README.md)
