import os
import re
import time
from datetime import date
from functools import wraps
from pathlib import Path
from urllib.parse import urlsplit

from dotenv import load_dotenv
from flask import Flask, jsonify, request, send_from_directory, session
from flask_wtf.csrf import CSRFError, CSRFProtect, generate_csrf
from mysql.connector import Error

from . import webhook
from .data import accounts, campaigns
from .dashboard import dashboard, statement_response


# SIGNAL messages from B's procedures (docs/design/interface-contract.md, error catalog) -> Vietnamese UI text.
BUSINESS_ERRORS = {
    "Email is already registered": "Địa chỉ email này đã được đăng ký.",
    "LOGIN_FAILED": "Email hoặc mật khẩu không đúng, hoặc tài khoản đã bị khóa.",
    "Only an active user can create a payment intent": "Vui lòng dùng tài khoản đang hoạt động để ủng hộ.",
    "Campaign is not accepting donations": "Chiến dịch này hiện không nhận ủng hộ.",
    "Campaign collection period is not open": "Chiến dịch này hiện không nhận ủng hộ.",
    "Campaign not found": "Không tìm thấy chiến dịch.",
    "Only draft campaigns can be deleted; close or cancel active campaigns instead":
        "Chỉ có thể xóa chiến dịch ở trạng thái bản nháp.",
    "Cannot delete a campaign that has bank transactions": "Chiến dịch đã có giao dịch nên không thể xóa.",
    "Cannot delete a campaign that has payment intents": "Chiến dịch đã có yêu cầu thanh toán nên không thể xóa.",
    "Cannot delete a campaign that has budget revisions or period history":
        "Không thể xóa chiến dịch có cảnh báo, lịch sử gia hạn hoặc điều chỉnh ngân sách.",
    "Campaign can only be cancelled when the held balance is 0": "Chỉ có thể hủy chiến dịch khi số dư bằng 0.",
    "Amount must be positive": "Vui lòng nhập số tiền ủng hộ là số nguyên dương (VNĐ).",
    "Could not generate a unique reference code; please try again": "Tạm thời không thể tạo mã ủng hộ. Vui lòng thử lại.",
    "Password must be at least 8 characters": "Mật khẩu cần có từ 8 đến 255 ký tự.",
    "Valid email address is required": "Vui lòng nhập địa chỉ email hợp lệ.",
    "REQUEST_PENDING": "Bạn đã có yêu cầu đang chờ duyệt với tên chiến dịch này.",
    "A rejection reason is required": "Vui lòng nhập lý do từ chối.",
    "Verification is no longer pending": "Hồ sơ này đã được xử lý. Vui lòng tải lại trang.",
}


def current_user():
    if "user_id" not in session:
        return None
    user = accounts.profile(session["user_id"])
    if not user:
        session.clear()
    return user


def login_required(view):
    @wraps(view)
    def protected(*args, **kwargs):
        user = current_user()
        if not user:
            return jsonify(error="Vui lòng đăng nhập để tiếp tục."), 401
        return view(user, *args, **kwargs)

    return protected


def session_response(user):
    session.clear()
    if user:
        session["user_id"] = user["id"]
        session.permanent = "remember" in request.form
    return jsonify(user=user, csrf=generate_csrf())


def create_app():
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    app = Flask(__name__)
    default_json = app.json.default
    app.json.default = lambda value: value.isoformat() if isinstance(value, date) else default_json(value)
    app.config.update(SECRET_KEY=os.environ["FLASK_SECRET_KEY"], SESSION_COOKIE_SAMESITE="Lax")
    csrf = CSRFProtect(app)
    app.register_blueprint(dashboard(login_required, current_user))

    @app.after_request
    def private_api(response):
        if request.path.startswith("/api/"):
            response.cache_control.no_store = True
        return response

    @app.get("/")
    def index():
        return send_from_directory(app.root_path, "index.html")

    @app.get("/api/campaigns")
    def campaign_list():
        return jsonify(campaigns=campaigns.list_campaigns(), user=current_user(), csrf=generate_csrf())

    @app.post("/api/register")
    def register():
        name = request.form.get("name", "").strip()
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")
        if not 1 <= len(name) <= 150:
            return jsonify(error="Vui lòng nhập họ và tên, tối đa 150 ký tự."), 400
        if len(email) > 254 or not re.fullmatch(r"[^@\s]+@[^@\s.]+(?:\.[^@\s.]+)+", email):
            return jsonify(error="Vui lòng nhập địa chỉ email hợp lệ."), 400
        if not 8 <= len(password) <= 255 or not password.strip():
            return jsonify(error="Mật khẩu cần có từ 8 đến 255 ký tự."), 400
        if password != request.form.get("confirm"):
            return jsonify(error="Mật khẩu xác nhận không khớp."), 400
        return session_response(accounts.register(name, email, password)), 201

    @app.post("/api/login")
    def login():
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")
        if not 1 <= len(email) <= 254 or not 1 <= len(password) <= 255:
            return jsonify(error="Vui lòng nhập địa chỉ email và mật khẩu."), 400
        user = accounts.login(email, password)
        if not user:
            return jsonify(error=BUSINESS_ERRORS["LOGIN_FAILED"]), 400
        return session_response(user)

    @app.post("/api/logout")
    def logout():
        return session_response(None)

    @app.get("/api/campaign-requests")
    @login_required
    def my_requests(user):
        return jsonify(requests=campaigns.my_requests(user["id"]))

    @app.post("/api/campaign-requests")
    @login_required
    def request_campaign(user):
        title = request.form.get("title", "").strip()
        description = request.form.get("description", "").strip()
        target = request.form.get("target", type=int)
        organization = request.form.get("organization", "").strip()
        registration = request.form.get("registration", "").strip()
        document = request.form.get("document", "").strip()
        if not 1 <= len(title) <= 200 or not 1 <= len(description) <= 5000:
            return jsonify(error="Vui lòng nhập tên và mô tả chiến dịch hợp lệ."), 400
        if not target or not 1 <= target < 10**15:
            return jsonify(error="Mục tiêu phải là số nguyên dương, tối đa 15 chữ số."), 400
        if len(organization) > 200 or len(registration) > 50 or bool(organization) != bool(registration):
            return jsonify(error="Vui lòng nhập cả tên và số đăng ký của tổ chức."), 400
        if document:
            try:
                url = urlsplit(document)
                if len(document) > 500 or url.scheme not in ("http", "https") or not url.hostname:
                    raise ValueError
            except ValueError:
                return jsonify(error="Liên kết tài liệu không hợp lệ."), 400
        proposal = campaigns.request_campaign(
            user["id"], title, description, target, organization or None,
            registration or None, document or None,
        )
        return jsonify(proposal), 201

    @app.get("/api/campaigns/<int:campaign_id>/statement")
    def campaign_statement(campaign_id):
        page = request.args.get("page", 1, type=int)
        if not 1 <= page <= 1_000_000 or campaign_id > 2**64 - 1:
            return jsonify(error="Trang sao kê không hợp lệ."), 400
        return statement_response(campaign_id, page, current_user())

    @app.post("/api/campaigns/<int:campaign_id>/intents")
    @login_required
    def create_intent(user, campaign_id):
        amount = request.form.get("amount", type=int)
        if not 0 < campaign_id < 2**64 or not amount or not 1 <= amount < 10**15:
            return jsonify(error="Vui lòng nhập số tiền ủng hộ là số nguyên dương (VNĐ)."), 400
        intent = campaigns.create_intent(user["id"], campaign_id, amount, "anonymous" in request.form)
        return jsonify(intent), 201

    @app.post("/webhook/bank")
    @csrf.exempt  # server-to-server: the HMAC signature replaces the CSRF token
    def bank_webhook():
        body = request.get_data(cache=False)
        try:
            webhook.verify(os.getenv("WEBHOOK_SECRET", ""), request.headers.get("X-Webhook-Timestamp"),
                           request.headers.get("X-Webhook-Signature"), body, int(time.time()))
            args = webhook.parse(body)
        except webhook.Rejected as rejected:
            if rejected.status != 400:
                app.logger.warning("Webhook rejected from %s: %s", request.remote_addr, rejected.message)
            return jsonify(error=rejected.message), rejected.status
        try:
            return jsonify(campaigns.ingest_bank_event(args))
        except Error as error:
            if error.sqlstate == "45000":  # e.g. 'Unknown monitored bank account': retrying will not help
                return jsonify(error=error.msg), 400
            app.logger.error("MySQL error %s on webhook", error.errno)
            return jsonify(error="Database error; please retry"), 500

    @app.errorhandler(CSRFError)
    def expired_form(error):
        return jsonify(error="Phiên đã hết hạn. Vui lòng tải lại trang."), 400

    @app.errorhandler(Error)
    def database_error(error):
        if error.msg == "SESSION_EXPIRED":
            session.clear()
            return jsonify(error="Vui lòng đăng nhập lại."), 401
        if error.sqlstate == "45000":
            return jsonify(error=BUSINESS_ERRORS.get(error.msg, error.msg)), 400
        if error.errno in (1205, 1213):
            return jsonify(error="Hệ thống đang bận. Vui lòng thử lại."), 503
        if error.errno in (1062, 1264, 1292, 1366, 1406, 3819):
            return jsonify(error="Vui lòng kiểm tra giá trị, độ dài và dữ liệu trùng lặp."), 400
        app.logger.error("MySQL error %s on %s", error.errno, request.path)
        return jsonify(error="Tạm thời không thể tải dữ liệu chiến dịch. Vui lòng thử lại."), 503

    return app
