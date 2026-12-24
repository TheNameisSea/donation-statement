"""Accounts: registration, login and profile through B's procedures.

Passwords are sent to the database, which salts and hashes them (B3: sp_register_user / sp_login,
SHA2(salt + password, 256)). They are never logged or stored by the app.
"""
from .campaigns import call_procedure


def register(name, email, password):
    # full name and public display name start out the same; the user can change the display name later
    out = call_procedure("sp_register_user", (name, name, email, password, None, None), "PUBLIC", out=True)
    return profile(out[4])


def login(email, password):
    """The logged-in user's profile, or None when the email/password is wrong or the account is not active."""
    from mysql.connector import Error
    try:
        out = call_procedure("sp_login", (email, password, None, None, None, None), "PUBLIC", out=True)
    except Error as error:
        if error.sqlstate == "45000":
            return None
        raise
    return profile(out[2])


def profile(user_id):
    rows = call_procedure("sp_get_my_profile", (user_id,))
    return rows[0] if rows else None
