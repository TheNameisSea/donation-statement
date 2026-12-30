"""Role-specific reads and the allowlist of web actions. No client-supplied SQL identifiers."""
from .campaigns import call_procedure, cursor


def query(sql, params=(), role="PUBLIC", actor=None):
    with cursor(role, actor) as cur:
        cur.execute(sql, params)
        return cur.fetchall()


def administration(user_id):
    def read(sql):
        return query(sql, role="ADMIN", actor=user_id)

    return dict(
        users=read("SELECT * FROM v_admin_users ORDER BY user_id DESC"),
        kyc=read("SELECT * FROM v_admin_kyc ORDER BY status='PENDING' DESC, request_id DESC"),
        proposals=read("SELECT * FROM v_admin_proposals ORDER BY request_id DESC"),
        organizations=read("SELECT * FROM v_admin_organizations ORDER BY is_verified, legal_name"),
        accounts=read("SELECT * FROM v_admin_accounts ORDER BY is_account_verified, campaign_id"),
        config=read("SELECT * FROM v_admin_config"),
        pending=read("SELECT * FROM v_pending_intents ORDER BY intent_id DESC"),
    )


def transactions(user, term, campaign, kind, direction, start, end, page):
    limit = 20
    params = dict(q=term, campaign=campaign, kind=kind, direction=direction, start=start, end=end,
                  limit=limit, offset=(page - 1) * limit)
    # Only the later half of a transfer stores the other transaction's ID.
    rows = query("""
        SELECT s.txn_id, s.bank_txn_id, s.campaign_id, c.title, c.account_number, c.bank_bin,
               c.holder_name, s.occurred_at, s.direction, s.txn_type, s.amount, s.content,
               s.donor_display, s.ref_code, s.counterparty_campaign_id,
               COALESCE(s.paired_txn_id, other.txn_id) AS paired_txn_id,
               COALESCE(other.txn_id, s.txn_id) AS pair_source_id,
               s.allocated_amount, s.evidence_count, s.is_fully_explained,
               COUNT(*) OVER () AS total
        FROM v_public_statement s
        JOIN v_campaign_balance c ON c.account_id = s.account_id
        LEFT JOIN v_public_statement other ON other.paired_txn_id = s.txn_id
        WHERE (%(campaign)s IS NULL OR s.campaign_id = %(campaign)s)
          AND (%(kind)s IS NULL OR s.txn_type = %(kind)s)
          AND (%(direction)s IS NULL OR s.direction = %(direction)s)
          AND (%(start)s IS NULL OR s.occurred_at >= %(start)s)
          AND (%(end)s IS NULL OR s.occurred_at < DATE_ADD(%(end)s, INTERVAL 1 DAY))
          AND (%(q)s = '' OR CONCAT('#', s.txn_id) = %(q)s OR CAST(s.txn_id AS CHAR) = %(q)s
               OR CAST(s.amount AS CHAR) = %(q)s OR LOCATE(%(q)s, s.bank_txn_id) > 0
               OR LOCATE(%(q)s, s.ref_code) > 0 OR LOCATE(%(q)s, s.content) > 0
               OR LOCATE(%(q)s, c.title) > 0 OR LOCATE(%(q)s, c.account_number) > 0
               OR LOCATE(%(q)s, CASE WHEN s.donor_display = 'Anonymous' THEN 'Ẩn danh'
                                     ELSE s.donor_display END) > 0)
        ORDER BY s.occurred_at DESC, s.txn_id DESC
        LIMIT %(limit)s OFFSET %(offset)s
    """, params, user["role"], user["id"])
    total = rows[0]["total"] if rows else 0
    for row in rows:
        del row["total"]
    return dict(entries=rows, total=total, more=page * limit < total)


def audit(user, table, actor, page):
    flags = query("SELECT * FROM v_flags_open ORDER BY created_at DESC", (), user["role"], user["id"])
    logs = query("""SELECT * FROM v_audit_log
                    WHERE (%s IS NULL OR table_name = %s) AND (%s IS NULL OR app_user_id = %s)
                    ORDER BY log_id DESC LIMIT 21 OFFSET %s""",
                 (table, table, actor, actor, (page - 1) * 20), user["role"], user["id"])
    return dict(flags=flags, logs=logs[:20], more=len(logs) > 20)


def workspace(user_id):
    kyc, organizations, members, campaigns = call_procedure("sp_my_workspace", (user_id,), multiple=True)
    return dict(kyc=kyc, organizations=organizations, members=members, campaigns=campaigns,
                banks=query("SELECT * FROM v_banks ORDER BY short_name", (), "USER", user_id),
                directory=query("SELECT * FROM v_organization_list ORDER BY legal_name"),
                donations=call_procedure("sp_my_donations", (user_id,)))


def public_details(campaign_id):
    params = (campaign_id,)
    return dict(
        projects=query("SELECT * FROM v_budget_vs_actual WHERE campaign_id = %s", params),
        history=query("SELECT * FROM v_campaign_history WHERE campaign_id = %s ORDER BY event_time DESC", params),
        flags=query("""SELECT f.* FROM v_flags_open_public f JOIN v_campaign_balance c
                       ON f.campaign_id = c.campaign_id OR f.party_id = c.owner_party_id
                       WHERE c.campaign_id = %s""", params),
        outflows=query("""SELECT txn_id, amount, allocated_amount, unallocated_amount, evidence_count,
                                 occurred_at, is_fully_explained FROM v_outflow_status
                          WHERE campaign_id = %s ORDER BY occurred_at DESC""", params),
    )


def manages(user_id, campaign_id):
    campaigns = call_procedure("sp_my_workspace", (user_id,), multiple=True)[3]
    return any(row["campaign_id"] == campaign_id for row in campaigns)


def outflow(txn_id):
    rows = query("""SELECT txn_id, campaign_id, amount, unallocated_amount, is_fully_explained
                    FROM v_outflow_status WHERE txn_id = %s""", (txn_id,))
    return rows[0] if rows else None


def outflow_details(row):
    txn_id = row["txn_id"]
    return dict(outflow=row,
                allocations=query("SELECT * FROM v_public_allocations WHERE txn_id = %s", (txn_id,)),
                evidence=query("SELECT * FROM v_public_evidence WHERE txn_id = %s", (txn_id,)))


def refundable(campaign_id):
    return query("""SELECT txn_id, amount, occurred_at FROM v_public_statement
                    WHERE campaign_id = %s AND txn_type IN ('DONATION','ANONYMOUS_IN')
                    ORDER BY txn_id DESC""", (campaign_id,))


def lookup(term, *, detailed=False):
    rows = query("""SELECT txn_id, ref_code, donor_display, campaign_id, campaign_title, amount, occurred_at
                    FROM v_flex_lookup
                    WHERE ref_code = %s OR (is_anonymous = 0 AND LOCATE(%s, donor_display) > 0)
                    ORDER BY occurred_at DESC, txn_id DESC""", (term, term))
    if detailed:
        return rows
    return [dict(donor_display=row["donor_display"], amount=row["amount"]) for row in rows]


def reports(granularity, year, campaign_id):
    totals = call_procedure("sp_report_totals", (granularity, year, campaign_id), "PUBLIC")
    ranking = call_procedure("sp_rankings", (year,), "PUBLIC")
    balances = call_procedure("sp_campaign_running_balance", (campaign_id,), "PUBLIC") if campaign_id else []
    return dict(totals=totals, ranking=[row for row in ranking if row["status"] != "DRAFT"],
                retention=query("SELECT * FROM v_owner_retention WHERE external_received > 0 ORDER BY retention_pct DESC"),
                balances=balances)


# Each entry specifies positional arguments and the names of any OUT parameters.
ADMIN = {
    "update_user": ("target_user_id role status", ()),
    "review_kyc": ("request_id decision review_note?", ()),
    "revoke_kyc": ("request_id review_note", ()),
    "review_campaign_request": ("request_id decision review_note?", ()),
    "reject_verification": ("kind target_id review_note", ()),
    "verify_bank_account": ("account_id", ()),
    "delete_campaign": ("campaign_id", ()),
    "cancel_campaign": ("campaign_id", ()),
    "verify_organization": ("org_party_id", ()),
    "update_config": ("config_key config_value", ()),
}
AUDITOR = {
    "resolve_flag": ("flag_id status note", ()),
    "correct_transaction": ("txn_id action intent_id? paired_txn_id? reason", ()),
}
USER = {
    "submit_kyc": ("date_of_birth? phone? national_id document_url", ("request_id",)),
    "create_organization": ("legal_name registration_no address? contact_email?", ("org_party_id",)),
    "update_organization": ("org_party_id address? contact_email?", ()),
    "add_org_member": ("org_party_id person_party_id member_role", ()),
    "remove_org_member": ("org_party_id person_party_id", ()),
    "create_campaign": ("owner_party_id title description? target_amount? collect_start collect_end "
                        "disburse_deadline bank_bin account_number holder_name", ("campaign_id", "account_id")),
    "update_campaign": ("campaign_id title description? target_amount?", ()),
    "extend_period": ("campaign_id new_collect_end new_disburse_deadline reason", ("history_id",)),
    "activate_campaign": ("campaign_id", ()),
    "close_campaign": ("campaign_id", ()),
    "cancel_campaign": ("campaign_id", ()),
    "delete_campaign": ("campaign_id", ()),
    "create_project": ("campaign_id name description? budget", ("project_id",)),
    "update_project": ("project_id name description? status", ()),
    "delete_project": ("project_id", ()),
    "revise_budget": ("project_id new_budget reason", ("revision_id",)),
    "allocate_outflow": ("txn_id purpose project_id? refunded_txn_id? amount description?", ("allocation_id",)),
    "update_allocation": ("allocation_id purpose project_id? refunded_txn_id? amount description?", ()),
    "delete_allocation": ("allocation_id", ()),
    "add_evidence": ("txn_id evidence_type document_no? url description?", ("evidence_id",)),
    "delete_evidence": ("evidence_id", ()),
}
