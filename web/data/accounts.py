import hashlib
import secrets

from .campaigns import call_procedure


def new_salt():
    # The prefix distinguishes scrypt from the 32 hexadecimal characters in the seed.
    return "s1$" + secrets.token_hex(14)


def password_hash(password, salt):
    if salt.startswith("s1$"):
        return hashlib.scrypt(
            password.encode(), salt=salt.encode(), n=32768, r=8, p=3,
            maxmem=64 * 1024 * 1024, dklen=32,
        ).hex()
    return hashlib.sha256((salt + password).encode()).hexdigest()


def register(name, email, password):
    salt = new_salt()
    args = (name, email, salt, password_hash(password, salt))
    return call_procedure("sp_web_register", args, "PUBLIC")[0]


def login(email, password):
    rows = call_procedure("sp_web_login_salt", (email,), "PUBLIC")
    salt = rows[0]["salt"] if rows else new_salt()
    args = (email, password_hash(password, salt))
    users = call_procedure("sp_web_login", args, "PUBLIC")
    return users[0] if users else None


def profile(user_id):
    users = call_procedure("sp_web_profile", (user_id,))
    return users[0] if users else None
