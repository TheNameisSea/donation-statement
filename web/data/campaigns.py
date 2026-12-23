import os
import random
import time
from contextlib import contextmanager
from functools import lru_cache

from mysql.connector import Error
from mysql.connector.pooling import MySQLConnectionPool


@lru_cache(maxsize=2)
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
def cursor(role="PUBLIC"):
    connection = pool(role).get_connection()
    try:
        with connection.cursor(dictionary=True) as cur:
            cur.execute("SET time_zone = '+07:00', innodb_lock_wait_timeout = 5")
            yield cur
    finally:
        connection.close()


def list_campaigns():
    with cursor() as cur:
        cur.execute("""
            SELECT campaign_id AS id, title, description, owner, status, collecting,
                   has_opened, DATE_FORMAT(collect_start, '%Y-%m-%d') AS start_date,
                   DATE_FORMAT(collect_end, '%d/%m/%Y') AS deadline,
                   target_amount AS target, donations, incoming, outgoing,
                   incoming - outgoing AS balance
            FROM v_web_campaigns
            ORDER BY collecting DESC, campaign_id
        """)
        return cur.fetchall()


def statement(campaign_id, page):
    limit = 20
    with cursor() as cur:
        cur.execute("""
            SELECT DATE_FORMAT(occurred_at, '%d/%m/%Y %H:%i') AS occurred,
                   txn_type, direction, amount, donor
            FROM v_web_statement
            WHERE campaign_id = %s
            ORDER BY occurred_at DESC, txn_id DESC
            LIMIT %s OFFSET %s
        """, (campaign_id, limit + 1, (page - 1) * limit))
        rows = cur.fetchall()
    return {"entries": rows[:limit], "more": len(rows) > limit}


def call_procedure(name, args, role="USER"):
    for attempt in range(4):
        try:
            with cursor(role) as cur:
                cur.callproc(name, args)
                result = next(cur.stored_results())
                return result.fetchall()
        except Error as error:
            if error.errno not in (1205, 1213) or attempt == 3:
                raise
            time.sleep(random.uniform(0.05, 0.2))


def create_intent(user_id, campaign_id, amount, anonymous):
    return call_procedure("sp_web_create_intent", (user_id, campaign_id, amount, anonymous))[0]


def request_campaign(user_id, title, description, target, organization, registration, document):
    return call_procedure("sp_web_request_campaign", (
        user_id, title, description, target, organization, registration, document
    ))[0]


def my_requests(user_id):
    return call_procedure("sp_web_my_requests", (user_id,))
