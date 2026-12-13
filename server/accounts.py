"""Sign-in by emailed link, sessions, and the two Macs a licence may be active on."""

import hashlib
import logging
import secrets
import smtplib
import uuid
import webbrowser
from datetime import timedelta
from email.message import EmailMessage

from fastapi import Header

from config import base_url, env
from credits import now, refuse
from db import connect, one, rows

log = logging.getLogger("boardlight")

LINK_LIFETIME = timedelta(minutes=15)
# Counted from the last use, so only a Mac left idle this long has to sign in again.
SESSION_LIFETIME = timedelta(days=180)
MACS_PER_LICENCE = 2
LINKS_PER_HOUR = 5


def fingerprint(token: str) -> str:
    """Only hashes of tokens are stored, so a leaked database can't be used to sign in."""
    return hashlib.sha256(token.encode()).hexdigest()


def send_mail(to: str, subject: str, body: str) -> None:
    host = env("SMTP_HOST")
    if not host:
        if env("BOARDLIGHT_DEV") != "1":
            refuse(503, "no_email", "The server can't send email yet.")
        log.info("DEV mail to %s: %s\n%s", to, subject, body)
        return
    message = EmailMessage()
    message["From"], message["To"], message["Subject"] = env("SMTP_FROM"), to, subject
    message.set_content(body)
    with smtplib.SMTP(host, int(env("SMTP_PORT", "587")), timeout=20) as server:
        server.starttls()
        if env("SMTP_USER"):
            server.login(env("SMTP_USER"), env("SMTP_PASSWORD"))
        server.send_message(message)


def request_link(email: str, device_id: uuid.UUID, name: str = "") -> None:
    token = secrets.token_urlsafe(32)
    with connect() as db:
        recent = one(db, "select count(*) filter (where email = %s) as by_email, "
                         "count(*) filter (where device_id = %s) as by_device "
                         "from login_links where created_at > %s", email, device_id, now() - timedelta(hours=1))
        if recent["by_email"] >= LINKS_PER_HOUR or recent["by_device"] >= 2 * LINKS_PER_HOUR:
            refuse(429, "rate_limited", "Too many sign-in emails. Try again in an hour.")
        db.execute("insert into login_links (token_hash, email, device_id, name, expires_at) values (%s, %s, %s, %s, %s)",
                   (fingerprint(token), email, device_id, name, now() + LINK_LIFETIME))
        link = f"{base_url()}/signin?token={token}"
        send_mail(email, "Sign in to Boardlight",
                  f"Open this link on the Mac where you asked for it. It works once, for 15 minutes.\n\n"
                  f"{link}\n\nIf you didn't ask for this, ignore this email.")
    # Testing on one Mac without a mail service: show the "emailed" page straight away.
    if env("BOARDLIGHT_DEV") == "1" and env("BOARDLIGHT_DEV_OPEN_LINKS") == "1" and not env("SMTP_HOST"):
        webbrowser.open(link)


def exchange(token: str, device_id: uuid.UUID, device_name: str, replace: uuid.UUID | None) -> tuple[str, dict]:
    """Turns an emailed link into a session on the Mac that asked for it."""
    with connect() as db:
        link = one(db, "select * from login_links where token_hash = %s for update", fingerprint(token))
        if not link or link["used_at"] or link["expires_at"] < now():
            refuse(401, "bad_link", "That sign-in link has expired or was already used.")
        if link["device_id"] != device_id:
            refuse(401, "wrong_device", "Open the link on the Mac where you asked for it.")
        db.execute("insert into users (email) values (%s) on conflict (email) do nothing", (link["email"],))
        if link["name"]:
            db.execute("update users set name = %s where email = %s", (link["name"], link["email"]))
        user = one(db, "select * from users where email = %s for update", link["email"])
        if replace:
            sign_out(db, user["id"], replace)
        others = rows(db, "select id, name from devices where user_id = %s and id <> %s and deactivated_at is null "
                          "order by activated_at", user["id"], device_id)
        if len(others) >= MACS_PER_LICENCE:
            # The link stays usable, so the app can ask which Mac to sign out and try again.
            refuse(409, "device_limit", "You're already signed in on 2 Macs.",
                   devices=[{"id": str(d["id"]), "name": d["name"]} for d in others])
        db.execute("insert into devices (user_id, id, name) values (%s, %s, %s) on conflict (user_id, id) "
                   "do update set name = excluded.name, deactivated_at = null", (user["id"], device_id, device_name))
        db.execute("update login_links set used_at = now() where token_hash = %s", (link["token_hash"],))
        session = secrets.token_urlsafe(32)
        db.execute("insert into sessions (token_hash, user_id, device_id, expires_at) values (%s, %s, %s, %s)",
                   (fingerprint(session), user["id"], device_id, now() + SESSION_LIFETIME))
        return session, {**user, "device_id": device_id}


def sign_out(db, user_id, device_id) -> None:
    db.execute("update devices set deactivated_at = now() where user_id = %s and id = %s", (user_id, device_id))
    db.execute("delete from sessions where user_id = %s and device_id = %s", (user_id, device_id))


def signed_in(authorization: str = Header(default="")) -> dict:
    """The user behind the request, with the Mac they are on."""
    token = authorization.removeprefix("Bearer ").strip()
    with connect() as db:
        user = token and one(
            db, "update sessions s set expires_at = %s from users u "
                "where u.id = s.user_id and s.token_hash = %s and s.expires_at > %s returning u.*, s.device_id",
            now() + SESSION_LIFETIME, fingerprint(token), now())
    if not user:
        refuse(401, "signed_out", "Sign in to use AI notes.")
    return user
