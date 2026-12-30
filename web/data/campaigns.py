"""Database access for the web app. No ORM; every value is a bound parameter (conventions.md §5).

Reads use B's public views (v_campaign_balance, v_public_statement); writes call B's procedures.
One pool per MySQL user (D-026): PUBLIC = web_public for guests, USER = web_user for logged-in users.
"""
import os
import random
import time
from contextlib import contextmanager
from datetime import datetime
from functools import lru_cache

from mysql.connector import Error
from mysql.connector.pooling import MySQLConnectionPool

RETRYABLE = (1205, 1213)  # lock wait timeout, deadlock: retry the whole call (D-039 L5)


@lru_cache(maxsize=8)  # one pool per role (D-026)
def pool(role):
    return MySQLConnectionPool(
        pool_name=f"donation_{role}",
        pool_size=3,
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "donation_statement"),
        user=os.environ[f"DB_{role}_USER"],
        password=os.environ[f"DB_{role}_PASSWORD"],
        connection_timeout=5,
        charset="utf8mb4",
        autocommit=True,
    )


@contextmanager
def cursor(role="PUBLIC", actor=None, procedure=None):
    connection = pool(role).get_connection()
    try:
        with connection.cursor(dictionary=True) as cur:
            # @app_user_id lets B's audit triggers record which person made the change (B2)
            cur.execute("SET time_zone = '+07:00', innodb_lock_wait_timeout = 5, @app_user_id = %s", (actor,))
            if role == "WEBHOOK" or procedure in ("sp_submit_kyc", "sp_get_kyc_detail"):
                cur.execute("SET @aes_key = UNHEX(SHA2(%s, 256))", (os.environ["AES_KEY"],))
            if procedure == "sp_submit_kyc":
                cur.execute("SET @hash_pepper = %s", (os.environ["ID_HASH_PEPPER"],))
            yield cur
    finally:
        connection.close()


def call_procedure(name, args, role="USER", out=False, multiple=False):
    """CALL a procedure. Returns its first result set, or with out=True the arguments with OUT values filled in.
    The actor (first argument of every write procedure) is also set as @app_user_id."""
    actor = args[0] if role in ("USER", "ADMIN", "AUDITOR") and args else None
    for attempt in range(4):
        try:
            with cursor(role, actor, name) as cur:
                result = cur.callproc(name, args)
                if out:
                    for extra in cur.stored_results():
                        extra.fetchall()
                    # a dictionary cursor returns {'sp_x_arg1': ...}; give callers a plain list, in argument order
                    return list(result.values()) if isinstance(result, dict) else list(result)
                sets = list(cur.stored_results())
                if multiple:
                    return [result.fetchall() for result in sets]
                return sets[0].fetchall() if sets else []
        except Error as error:
            if error.errno not in RETRYABLE or attempt == 3:
                raise
            time.sleep(random.uniform(0.05, 0.2))


def list_campaigns():
    with cursor() as cur:
        cur.execute("""
            SELECT b.campaign_id AS id, b.title, b.description, b.owner_name AS owner, b.status,
                   (b.status = 'ACTIVE' AND CURDATE() BETWEEN b.collect_start AND b.collect_end) AS collecting,
                   (b.status IN ('ACTIVE', 'CLOSED') AND b.collect_start <= CURDATE()) AS has_opened,
                   DATE_FORMAT(b.collect_start, '%Y-%m-%d') AS start_date,
                   DATE_FORMAT(b.collect_end, '%d/%m/%Y') AS deadline,
                   b.target_amount AS target, COALESCE(d.donations, 0) AS donations,
                   b.received AS incoming, b.total_out AS outgoing, b.held AS balance,
                   b.owner_type, b.bank_bin, b.account_number, b.holder_name,
                   b.extension_count, b.open_flag_count, b.disbursed, b.refunded, b.disburse_deadline
            FROM v_campaign_balance b
            LEFT JOIN (SELECT campaign_id, SUM(amount) AS donations
                       FROM v_public_statement
                       WHERE txn_type IN ('DONATION', 'ANONYMOUS_IN')
                       GROUP BY campaign_id) d ON d.campaign_id = b.campaign_id
            WHERE b.status <> 'DRAFT' AND b.is_account_verified
            ORDER BY collecting DESC, b.campaign_id
        """)
        return cur.fetchall()


def public_entry(row):
    if row["txn_type"] in ("DONATION", "ANONYMOUS_IN"):
        return {"donor": row["donor"] or "Anonymous", "amount": row["amount"]}
    return {key: row[key] for key in ("txn_id", "txn_type", "direction", "occurred", "amount", "is_fully_explained")}


def statement(campaign_id, page, kind=None, start=None, end=None, txn=None, *, detailed=False):
    limit = 20
    with cursor() as cur:
        cur.execute("""
            SELECT DATE_FORMAT(s.occurred_at, '%d/%m/%Y %H:%i') AS occurred,
                   s.txn_id, s.txn_type, s.direction, s.amount, s.donor_display AS donor,
                   s.is_fully_explained, s.allocated_amount, s.evidence_count
            FROM v_public_statement s
            JOIN v_campaign_balance b ON b.campaign_id = s.campaign_id
            WHERE s.campaign_id = %s AND b.status <> 'DRAFT' AND b.is_account_verified
              AND (%s IS NULL OR s.txn_type = %s)
              AND (%s IS NULL OR s.occurred_at >= %s)
              AND (%s IS NULL OR s.occurred_at < DATE_ADD(%s, INTERVAL 1 DAY))
              AND (%s IS NULL OR (s.txn_id = %s AND (%s OR s.txn_type NOT IN ('DONATION','ANONYMOUS_IN'))))
            ORDER BY s.occurred_at DESC, s.txn_id DESC
            LIMIT %s OFFSET %s
        """, (campaign_id, kind, kind, start, start, end, end, txn, txn, detailed,
              limit + 1 if page else 18446744073709551615, (page - 1) * limit if page else 0))
        rows = cur.fetchall()
    if not detailed:
        # Use the same public fields for JSON and CSV.
        rows = [public_entry(row) for row in rows]
    if not page:
        return rows
    return {"entries": rows[:limit], "more": len(rows) > limit}


def create_intent(user_id, campaign_id, amount, anonymous):
    out = call_procedure("sp_create_payment_intent", (user_id, campaign_id, amount, anonymous, None, None, None),
                         out=True)
    expires = out[6]
    if isinstance(expires, str):  # the connector may return an OUT DATETIME as text
        expires = datetime.fromisoformat(expires)
    return {"intent_id": out[4], "ref_code": out[5], "expires_at": expires.strftime("%d/%m/%Y %H:%M:%S")}


def ingest_bank_event(args):
    """Record one bank notification (web_webhook may only run this procedure, BR-22). Idempotent (D-005)."""
    out = call_procedure("sp_ingest_bank_event", (*args, None, None), role="WEBHOOK", out=True)
    return {"result": out[10], "txn_id": out[11]}


# Campaign proposals (D-040, proposed)
def request_campaign(user_id, title, description, target, organization, registration, document):
    return call_procedure("sp_request_campaign", (
        user_id, title, description, target, organization, registration, document
    ))[0]


def my_requests(user_id):
    return call_procedure("sp_my_campaign_requests", (user_id,))
