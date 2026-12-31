"""Public transparency, donor, manager, auditor and admin API routes."""
import csv
import io
import json
import os
import re
import uuid
from datetime import date, datetime
from functools import wraps
from urllib.error import HTTPError

from flask import Blueprint, Response, jsonify, request

from . import mock_bank, webhook
from .data import campaigns, workspace


def positive(value, maximum=2**64 - 1):
    if not re.fullmatch(r"[0-9]{1,20}", str(value)) or not 0 < int(value) <= maximum:
        raise ValueError("Giá trị số không hợp lệ.")
    return int(value)


def argument(field):
    name = field.rstrip("?")
    value = request.form.get(name, "").strip()
    if name == "review_note":
        if len(value) > 500:
            raise ValueError("Lý do không được vượt quá 500 ký tự.")
        if not value and (not field.endswith("?") or request.form.get("decision") == "REJECTED"):
            raise ValueError("Vui lòng nhập lý do.")
    if not value:
        if field.endswith("?"):
            return None
        raise ValueError("Vui lòng điền đủ thông tin.")
    if name.endswith("_id") and name != "national_id":
        return positive(value)
    if name in ("target_amount", "budget", "new_budget", "amount"):
        return positive(value, 10**15 - 1)
    if name in ("date_of_birth", "collect_start", "collect_end", "disburse_deadline",
                "new_collect_end", "new_disburse_deadline"):
        return date.fromisoformat(value)
    if name in ("document_url", "url") and not re.fullmatch(r"https?://[^\s/]+(?:/\S*)?", value):
        raise ValueError("Đường dẫn không hợp lệ.")
    if name == "config_value":
        key = request.form.get("config_key", "")
        if key.endswith("_pct"):
            if not re.fullmatch(r"\d{1,3}(\.\d{1,2})?", value) or float(value) > 100:
                raise ValueError("Tỷ lệ phải từ 0 đến 100%.")
        elif value != "0" or key == "intent_ttl_minutes":
            positive(value, 100000)
    return value


def statement_dates(args):
    try:
        start = date.fromisoformat(args["start"]) if args.get("start") else None
        end = date.fromisoformat(args["end"]) if args.get("end") else None
        if start and end and start > end:
            raise ValueError
        return start, end
    except ValueError:
        raise ValueError("Vui lòng kiểm tra khoảng ngày.") from None


def is_reviewer(user):
    return user is not None and user["role"] in ("ADMIN", "AUDITOR")


def statement_response(campaign_id, page, user):
    args = request.args
    export = args.get("format") == "csv"
    try:
        start, end = statement_dates(args)
        txn = positive(args["txn"]) if args.get("txn") else None
    except ValueError:
        return jsonify(error="Kiểm tra ngày và mã giao dịch."), 400
    result = campaigns.statement(campaign_id, None if export else page, args.get("kind") or None,
                                 start, end, txn, detailed=is_reviewer(user))
    if not export:
        return result
    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(["Giao dịch", "Ngày giờ", "Loại", "Chiều", "Số tiền (VND)", "Người ủng hộ", "Giải trình"])
    for row in result:
        donor = row.get("donor") or ""
        if donor == "Anonymous":
            donor = "Ẩn danh"
        if donor.lstrip().startswith(("=", "+", "-", "@")):
            donor = "'" + donor
        status = ""
        if row.get("txn_type") == "OUTFLOW":
            status = "Đã giải trình" if row["is_fully_explained"] else "Chưa giải trình đầy đủ"
        writer.writerow([row.get("txn_id"), row.get("occurred"), row.get("txn_type"),
                         row.get("direction"), row["amount"], donor, status])
    return Response(output.getvalue().encode("utf-8-sig"), mimetype="text/csv",
                    headers={"Content-Disposition": f"attachment; filename=campaign-{campaign_id}.csv"})


def dashboard(login_required, current_user):
    api = Blueprint("dashboard", __name__, url_prefix="/api")

    def restrict(*roles):
        def decorator(view):
            @login_required
            @wraps(view)
            def checked(user, **kwargs):
                if user["role"] not in roles:
                    return jsonify(error="Bạn không có quyền truy cập."), 403
                return view(user, **kwargs)
            return checked
        return decorator

    @api.errorhandler(ValueError)
    def invalid(error):
        return jsonify(error=str(error)), 400

    @api.get("/admin")
    @restrict("ADMIN")
    def admin(user):
        return workspace.administration(user["id"])

    @api.get("/review/campaigns")
    @restrict("ADMIN", "AUDITOR")
    def transaction_campaigns(user):
        return workspace.query("SELECT campaign_id, title FROM v_campaign_balance ORDER BY campaign_id",
                               role=user["role"], actor=user["id"])

    @api.get("/admin/transactions")
    @restrict("ADMIN", "AUDITOR")
    def transactions(user):
        args = request.args
        start, end = statement_dates(args)
        term = args.get("q", "").strip()
        kind = args.get("kind") or None
        direction = args.get("direction") or None
        if len(term) > 500 or direction not in (None, "IN", "OUT") or kind not in (
                None, "DONATION", "ANONYMOUS_IN", "OUTFLOW", "TRANSFER_IN", "TRANSFER_OUT"):
            raise ValueError("Vui lòng kiểm tra bộ lọc giao dịch.")
        campaign = positive(args["campaign"]) if args.get("campaign") else None
        page = positive(args.get("page", 1), 1000000)
        return workspace.transactions(user, term, campaign, kind, direction, start, end, page)

    @api.get("/admin/kyc/<int:request_id>")
    @restrict("ADMIN")
    def identity(user, request_id):
        return campaigns.call_procedure("sp_get_kyc_detail", (user["id"], positive(request_id)), "ADMIN")[0]

    @api.get("/auditor")
    @restrict("ADMIN", "AUDITOR")
    def auditor(user):
        filters = request.args
        actor = positive(filters["actor"]) if filters.get("actor") else None
        return workspace.audit(user, filters.get("table") or None, actor,
                               positive(filters.get("page", 1), 1000000))

    @api.post("/auditor/detect")
    @restrict("AUDITOR")
    def detect(user):
        return campaigns.call_procedure("sp_detect_flags", (), "AUDITOR")[0]

    @api.get("/me")
    @login_required
    def personal(user):
        return workspace.workspace(user["id"])

    @api.get("/intents/<int:intent_id>")
    @login_required
    def intent(user, intent_id):
        return campaigns.call_procedure("sp_get_intent_status", (user["id"], positive(intent_id)))[0]

    @api.get("/campaigns/<int:campaign_id>/details")
    def details(campaign_id):
        return workspace.public_details(positive(campaign_id))

    @api.get("/outflows/<int:txn_id>")
    @login_required
    def outflow(user, txn_id):
        row = workspace.outflow(positive(txn_id))
        if not row:
            return jsonify(error="Không tìm thấy khoản chi."), 404
        if not is_reviewer(user) and not workspace.manages(user["id"], row["campaign_id"]):
            return jsonify(error="Bạn không có quyền xem chứng từ này."), 403
        return workspace.outflow_details(row)

    @api.get("/me/refunds/<int:campaign_id>")
    @login_required
    def refunds(user, campaign_id):
        campaign_id = positive(campaign_id)
        if not is_reviewer(user) and not workspace.manages(user["id"], campaign_id):
            return jsonify(error="Bạn không quản lý chiến dịch này."), 403
        return jsonify(workspace.refundable(campaign_id))

    @api.get("/lookup")
    def lookup():
        term = request.args.get("q", "").strip()
        if len(term) > 150:
            return jsonify([])
        if len(term) < 2:  # sp_flex_lookup needs 2 characters, so one letter cannot list every donor
            return jsonify(error="Nhập ít nhất 2 ký tự."), 400
        return jsonify(workspace.lookup(term, detailed=is_reviewer(current_user())))

    @api.get("/reports")
    def reports():
        if not is_reviewer(current_user()):
            return jsonify(error="Không tìm thấy trang."), 404
        args = request.args
        year = positive(args["year"], 9999) if args.get("year") else None
        campaign = positive(args["campaign"]) if args.get("campaign") else None
        return workspace.reports(args.get("period", "MONTHLY"), year, campaign)

    @api.get("/trace/<int:campaign_id>")
    def trace(campaign_id):
        paths, projects = campaigns.call_procedure("sp_trace_donation", (positive(campaign_id),),
                                                  "PUBLIC", multiple=True)
        return dict(paths=paths, projects=projects)

    def apply_action(user, action, actions, role):
        if action not in actions:
            return jsonify(error="Thao tác không hợp lệ."), 404
        fields, outputs = actions[action]
        args = [user["id"], *(argument(field) for field in fields.split())]
        result = campaigns.call_procedure("sp_" + action, (*args, *([None] * len(outputs))),
                                          role, out=True)
        return jsonify(ok=True, **dict(zip(outputs, result[len(args):])))

    @api.post("/admin/<action>")
    @restrict("ADMIN")
    def admin_action(user, action):
        return apply_action(user, action, workspace.ADMIN, "ADMIN")

    @api.post("/auditor/<action>")
    @restrict("AUDITOR")
    def audit_action(user, action):
        return apply_action(user, action, workspace.AUDITOR, "AUDITOR")

    @api.post("/me/<action>")
    @login_required
    def personal_action(user, action):
        return apply_action(user, action, workspace.USER, "USER")

    @api.post("/admin/simulator")
    @restrict("ADMIN")
    def simulator(user):
        # Never derive the signed request destination from Host or form input.
        url = os.getenv("DEMO_WEBHOOK_URL", "http://127.0.0.1:5000/webhook/bank")
        payload = {key: request.form.get(key) for key in (
            "bank_bin", "account_number", "direction", "content", "counterparty_bank_bin",
            "counterparty_account", "counterparty_name")}
        payload.update(amount=argument("amount"),
                       bank_txn_id=request.form.get("bank_txn_id") or "FT" + uuid.uuid4().hex[:16],
                       occurred_at=request.form.get("occurred_at") or datetime.now(webhook.VN).isoformat(timespec="seconds"))
        try:
            webhook.parse(json.dumps(payload).encode())
            result = mock_bank.send_event(url, payload)
        except webhook.Rejected as error:
            return jsonify(error=error.message), error.status
        except HTTPError as error:
            return jsonify(error=error.read().decode()), error.code if error.code != 401 else 502
        except OSError:
            return jsonify(error="Không thể kết nối webhook. Gửi lại cùng mã giao dịch."), 502
        return jsonify(**result, event=payload)

    return api
