"""The Boardlight backend (SPEC 4.6): sign-in, plans, credits, payments and the two AI jobs.

The Anthropic key and every payment secret live only here. The transcript of a class is sent
to Claude and never stored.
"""

import html
import json
import logging
import uuid
from contextlib import asynccontextmanager
from typing import Annotated

import anthropic
import psycopg
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import HTMLResponse, JSONResponse
from pydantic import BaseModel, EmailStr, Field, StringConstraints
from starlette.middleware.trustedhost import TrustedHostMiddleware

import accounts
import ai
import credits
import dashboard
import payments
from config import allowed_hosts, base_url, daily_spend_cap, env, prices
from db import connect, migrate, one, rows

log = logging.getLogger("boardlight")
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")


@asynccontextmanager
async def lifespan(_):
    # A new Vercel project has no database yet: the prices still load, the rest answers 503.
    if env("DATABASE_URL") or not env("VERCEL"):
        migrate()
    yield


app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None, lifespan=lifespan)
# Stops a web page from reaching the server by pointing its own domain at it.
app.add_middleware(TrustedHostMiddleware, allowed_hosts=allowed_hosts())
app.include_router(dashboard.router)


@app.exception_handler(psycopg.OperationalError)
def database_unreachable(_, error):
    log.error("database unreachable: %s", error)
    return JSONResponse({"detail": {"code": "unavailable",
                                    "message": "Boardlight's server isn't ready. Try again later."}}, 503)


def json_only(http: Request) -> None:
    # A web page cannot send this content type across sites without permission, which is never given.
    if http.headers.get("content-type", "").split(";")[0] != "application/json":
        raise HTTPException(415, "Send JSON.")


@app.get("/v1/prices")
def price_list():
    return prices()


# MARK: Sign-in and account

# One line of text, as it will appear on notes.
Name = Annotated[str, StringConstraints(strip_whitespace=True, max_length=60, pattern=r"^[^\x00-\x1f\x7f]*$")]


class LinkRequest(BaseModel):
    email: EmailStr = Field(max_length=254)
    deviceId: uuid.UUID
    name: Name = ""


class Exchange(BaseModel):
    token: str = Field(max_length=200)
    deviceId: uuid.UUID
    deviceName: str = Field(max_length=100)
    replaceDeviceId: uuid.UUID | None = None


@app.post("/v1/auth/request", dependencies=[Depends(json_only)])
def request_link(body: LinkRequest):
    accounts.request_link(body.email.lower(), body.deviceId, body.name)
    return {"sent": True}


@app.post("/v1/auth/exchange", dependencies=[Depends(json_only)])
def exchange(body: Exchange):
    session, user = accounts.exchange(body.token, body.deviceId, body.deviceName, body.replaceDeviceId)
    with connect() as db:
        return {"session": session, "account": credits.summary(db, user, body.deviceId)}


@app.post("/v1/auth/signout")
def sign_out(user: dict = Depends(accounts.signed_in)):
    with connect() as db:
        accounts.sign_out(db, user["id"], user["device_id"])
    return {}


@app.get("/v1/account")
def account(user: dict = Depends(accounts.signed_in)):
    with connect() as db:
        return credits.summary(db, user, user["device_id"])


class Profile(BaseModel):
    name: Name


@app.post("/v1/profile", dependencies=[Depends(json_only)])
def profile(body: Profile, user: dict = Depends(accounts.signed_in)):
    with connect() as db:
        db.execute("update users set name = %s where id = %s", (body.name, user["id"]))
        return credits.summary(db, {**user, "name": body.name}, user["device_id"])


class Member(BaseModel):
    email: EmailStr = Field(max_length=254)
    remove: bool = False


@app.post("/v1/members", dependencies=[Depends(json_only)])
def members(body: Member, user: dict = Depends(accounts.signed_in)):
    """Adds or removes a teacher from an Institute subscription."""
    email = body.email.lower()
    with connect() as db:
        credits.lock(db, user["id"])
        own = credits.live_subscription(db, user["id"], credits.now())
        if not own or own["plan"] != "institute":
            credits.refuse(403, "not_allowed", "Only the owner of an Institute plan can change its teachers.")
        if body.remove:
            db.execute("delete from members where owner_id = %s and email = %s", (user["id"], email))
        elif email != user["email"]:
            seats = credits.plan("institute")["seats"]
            team = [m["email"] for m in rows(db, "select email from members where owner_id = %s", user["id"])]
            if email not in team and len(team) + 1 >= seats:
                credits.refuse(409, "seats_full", f"All {seats} seats are taken.")
            db.execute("insert into members (owner_id, email) values (%s, %s) on conflict do nothing",
                       (user["id"], email))
        return credits.summary(db, user, user["device_id"])


# MARK: Buying and billing

class Checkout(BaseModel):
    sku: str
    currency: str = Field(pattern="^(inr|usd)$")


@app.post("/v1/billing/checkout", dependencies=[Depends(json_only)])
def checkout(body: Checkout, user: dict = Depends(accounts.signed_in)):
    if body.sku not in payments.SKUS:
        raise HTTPException(422, "There is nothing by that name to buy.")
    with connect() as db:
        current = credits.live_subscription(db, user["id"], credits.now())
        owns_licence = one(db, "select 1 from licenses where user_id = %s and status = 'active'", user["id"])
    renewing = current and current["status"] != "cancelled" and not current["cancel_at_period_end"]
    if payments.is_subscription(body.sku) and renewing:
        credits.refuse(409, "already_subscribed", "You already have a subscription. Cancel it before choosing another.")
    if body.sku == "creator" and owns_licence:
        credits.refuse(409, "already_owned", "You already have the Creator licence.")
    make = payments.razorpay_checkout if body.currency == "inr" else payments.paddle_checkout
    return {"url": make(user, body.sku)}


def own_subscription(user: dict) -> dict:
    with connect() as db:
        subscription = credits.live_subscription(db, user["id"], credits.now())
    if not subscription:
        credits.refuse(404, "no_subscription", "There is no subscription on this account.")
    return subscription


@app.post("/v1/billing/cancel")
def cancel(user: dict = Depends(accounts.signed_in)):
    subscription = own_subscription(user)
    payments.cancel(subscription)
    with connect() as db:
        db.execute("update subscriptions set cancel_at_period_end = true where id = %s", (subscription["id"],))
        return credits.summary(db, user, user["device_id"])


@app.post("/v1/billing/portal")
def portal(user: dict = Depends(accounts.signed_in)):
    return {"url": payments.portal(own_subscription(user))}


# MARK: Webhooks

async def raw_body(http: Request) -> bytes:
    return await http.body()


def parsed(body: bytes) -> dict:
    try:
        return json.loads(body)
    except ValueError:
        raise HTTPException(400, "Not JSON.") from None


@app.post("/webhooks/razorpay")
def razorpay_webhook(http: Request, body: bytes = Depends(raw_body)):
    if not payments.verify_razorpay(body, http.headers.get("x-razorpay-signature", "")):
        raise HTTPException(401, "Bad signature.")
    content = parsed(body)
    event_id = http.headers.get("x-razorpay-event-id")
    if not event_id:
        raise HTTPException(400, "No event identifier.")
    payments.handle("razorpay", event_id, content.get("event", ""), content.get("payload") or {})
    return {}


@app.post("/webhooks/paddle")
def paddle_webhook(http: Request, body: bytes = Depends(raw_body)):
    if not payments.verify_paddle(body, http.headers.get("paddle-signature", "")):
        raise HTTPException(401, "Bad signature.")
    content = parsed(body)
    payments.handle("paddle", content["event_id"], content.get("event_type", ""), content.get("data") or {})
    return {}


# MARK: AI jobs

class NotesRequest(BaseModel):
    lectureId: uuid.UUID
    title: str = Field(max_length=300)
    script: str = Field(pattern="^(hinglish|hindi|english)$")
    sections: list[ai.Section] = Field(min_length=1, max_length=40)


class ReelsRequest(BaseModel):
    lectureId: uuid.UUID
    title: str = Field(max_length=300)
    script: str = Field(pattern="^(hinglish|hindi|english)$")
    count: int = Field(ge=1, le=8)
    sentences: list[ai.Line] = Field(min_length=1, max_length=5000)


def alert_owner(spent: float) -> None:
    """At most one email a day when the spending cap is reached."""
    with connect() as db:
        first = one(db, "insert into alerts (day) values (%s) on conflict do nothing returning day",
                    credits.now().date())
    if first and env("OWNER_EMAIL"):
        try:
            accounts.send_mail(env("OWNER_EMAIL"), "Boardlight: AI spending cap reached",
                               f"AI spending today is ${spent:.2f}, at the cap of ${daily_spend_cap():.2f}. "
                               f"New AI jobs wait until tomorrow (UTC). Dashboard: {base_url()}/owner")
        except Exception:
            log.exception("the spending alert could not be sent")


def run_job(user: dict, lecture_id: uuid.UUID, kind: str, texts: list[str], seconds: float, client, work):
    """Checks everything that protects the owner's money, then does the work and charges for it."""
    chars = sum(map(len, texts))
    if chars > ai.MOST_CHARS * credits.units_for(seconds):
        credits.refuse(413, "too_long", "That transcript is too long.")
    with connect() as db:
        spent = credits.spent_today(db)
    if spent >= daily_spend_cap():
        alert_owner(spent)
        credits.refuse(503, "queued", "AI notes are paused until tomorrow.")
    with connect() as db:
        job = credits.start_job(db, user, user["device_id"], lecture_id, kind, seconds)
    meter, succeeded = ai.Meter(), False
    try:
        answer = work(client(), meter)
        succeeded = True
        return answer
    finally:
        with connect() as db:
            credits.finish_job(db, job, succeeded, meter.input_tokens, meter.output_tokens, meter.cost)


def claude_client():
    """Made only once a job is allowed, so a missing key doesn't hide "no credits"."""
    return ai.claude


@app.post("/v1/notes", dependencies=[Depends(json_only)])
def notes(request: NotesRequest, user: dict = Depends(accounts.signed_in), client=Depends(claude_client)):
    written = run_job(
        user, request.lectureId, "notes", [s.text for s in request.sections], max(s.end for s in request.sections),
        client, lambda claude, meter: ai.write_notes(claude, request.title, request.script, request.sections, meter))
    return {"sections": written}


@app.post("/v1/reels", dependencies=[Depends(json_only)])
def reels(request: ReelsRequest, user: dict = Depends(accounts.signed_in), client=Depends(claude_client)):
    clips = run_job(
        user, request.lectureId, "reels", [s.text for s in request.sentences], max(s.end for s in request.sentences),
        client, lambda claude, meter: ai.pick_reels(claude, request.title, request.script, request.count,
                                                    request.sentences, meter))
    return {"clips": clips}


# MARK: The few web pages

def page(title: str, body: str) -> HTMLResponse:
    return HTMLResponse(f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>{html.escape(title)}</title>
<style>body{{font:16px/1.5 -apple-system,system-ui,sans-serif;background:#FFFBF0;color:#161616;
max-width:28rem;margin:4rem auto;padding:0 1rem}}a.button{{display:inline-block;background:#FFD43B;color:#161616;
border:2px solid #161616;border-radius:999px;padding:.6rem 1.4rem;font-weight:700;text-decoration:none}}</style>
</head><body><h1>{html.escape(title)}</h1>{body}</body></html>""")


@app.get("/signin", response_class=HTMLResponse)
def signin_page(token: str = ""):
    if not token.replace("-", "").replace("_", "").isalnum():
        raise HTTPException(400, "That link is incomplete.")
    return page("Sign in to Boardlight",
                f'<p><a class="button" href="boardlight://signin?token={token}">Open Boardlight</a></p>'
                "<p>Open this on the Mac where you asked to sign in.</p>")


@app.get("/paid", response_class=HTMLResponse)
def paid_page():
    return page("Thank you", "<p>Go back to Boardlight. Your plan updates there in a few seconds.</p>")


@app.get("/pay", response_class=HTMLResponse)
def pay_page():
    """Paddle's checkout opens on this page; set it as the default payment link in Paddle."""
    token = env("PADDLE_CLIENT_TOKEN")
    if not token.replace("_", "").isalnum():
        raise HTTPException(503, "Payments aren't set up on the server yet.")
    sandbox = "" if env("PADDLE_ENVIRONMENT") == "live" else 'Paddle.Environment.set("sandbox");'
    return page("Boardlight checkout",
                '<p>Your payment window opens here.</p>'
                '<script src="https://cdn.paddle.com/paddle/v2/paddle.js"></script>'
                f'<script>{sandbox}Paddle.Initialize({{token:"{token}"}});</script>')
