"""Plans, the credit ledger and the rules for charging an AI job (SPEC 4.6).

Every function takes an open transaction. Anything that reads a balance and then writes
first locks the paying user's row, so two Macs can't spend the same credit.
"""

from calendar import monthrange
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException

from config import plan, prices
from db import one, rows

# A failed renewal keeps the plan this long while the provider retries.
GRACE = timedelta(days=7)
# A job still "running" after this long is taken to have died, and holds no credit.
STALE = timedelta(minutes=10)
LECTURES_PER_DAY = 10
ATTEMPTS_PER_DAY = 40


def now() -> datetime:
    return datetime.now(timezone.utc)


def add_months(date: datetime, months: int) -> datetime:
    year, month = divmod(date.month - 1 + months, 12)
    year += date.year
    return date.replace(year=year, month=month + 1, day=min(date.day, monthrange(year, month + 1)[1]))


def refuse(status: int, code: str, message: str, **extra):
    raise HTTPException(status, {"code": code, "message": message, **extra})


def lock(db, user_id) -> None:
    db.execute("select 1 from users where id = %s for update", (user_id,))


# MARK: Which plan

def live_subscription(db, user_id, at: datetime) -> dict | None:
    """The user's own subscription that is paid for now, or still within its grace period."""
    found = rows(db, "select * from subscriptions where user_id = %s", user_id)
    live = [
        s for s in found
        if s["paid_until"] > at or (s["status"] == "payment_failed" and s["paid_until"] + GRACE > at)
    ]
    live.sort(key=lambda s: (s["plan"] == "institute", s["paid_until"]), reverse=True)
    return live[0] if live else None


def entitlement(db, user: dict, at: datetime) -> dict:
    """The plan in force, who pays for its credits and the subscription behind it."""
    own = live_subscription(db, user["id"], at)
    if own:
        return {"plan": own["plan"], "account": user["id"], "subscription": own}
    for membership in rows(db, "select owner_id from members where email = %s order by created_at", user["email"]):
        theirs = live_subscription(db, membership["owner_id"], at)
        if theirs and theirs["plan"] == "institute":
            return {"plan": "institute", "account": membership["owner_id"], "subscription": theirs}
    if one(db, "select 1 from licenses where user_id = %s and status = 'active'", user["id"]):
        return {"plan": "creator", "account": user["id"], "subscription": None}
    return {"plan": "free", "account": user["id"], "subscription": None}


# MARK: Grants

def grant(db, user_id, delta: int, source: str, key: str, expires_at=None, device_id=None) -> None:
    """Adds credits once: the same key never grants twice."""
    db.execute(
        "insert into credit_ledger (user_id, delta, source, key, expires_at, device_id) "
        "values (%s, %s, %s, %s, %s, %s) on conflict (key) do nothing",
        (user_id, delta, source, key, expires_at, device_id),
    )


def grant_subscription_month(db, subscription: dict, at: datetime) -> None:
    """The credits of the current month of a subscription, only if that month is paid for."""
    anchor = subscription["anchor_at"]
    number = (at.year - anchor.year) * 12 + at.month - anchor.month
    while number > 0 and add_months(anchor, number) > at:
        number -= 1
    # A provider's period can end a little after the calendar month does. That sliver is not
    # a new month: one only counts when at least two days of it are paid for.
    if number < 0 or add_months(anchor, number) + timedelta(days=2) > subscription["paid_until"]:
        return
    grant(db, subscription["user_id"], plan(subscription["plan"])["credits"], "plan",
          f"plan:{subscription['id']}:{number}", add_months(anchor, number + 1))


def grant_due(db, user: dict, device_id, at: datetime) -> dict:
    """Makes any grant that has fallen due and returns the entitlement."""
    entitled = entitlement(db, user, at)
    lock(db, entitled["account"])
    if entitled["subscription"]:
        grant_subscription_month(db, entitled["subscription"], at)
    elif entitled["plan"] == "free":
        month = at.strftime("%Y-%m")
        # One free month per Mac as well as per account, so new addresses don't bring new credits.
        taken = device_id and one(
            db, "select 1 from credit_ledger where source = 'free' and device_id = %s and user_id <> %s "
                "and key like %s", device_id, user["id"], f"free:%:{month}")
        if not taken:
            following = add_months(at.replace(day=1, hour=0, minute=0, second=0, microsecond=0), 1)
            grant(db, user["id"], plan("free")["credits"], "free", f"free:{user['id']}:{month}", following, device_id)
    return entitled


# MARK: Balance and spending

def open_grants(db, account_id, plan_id: str, at: datetime) -> list[dict]:
    """Unexpired grants with what is left of each, the soonest to expire first.

    The month's free credits only count while the plan is Free, so a paid plan shows its own number."""
    return rows(db, """
        select g.id, g.delta, g.source, g.key, g.expires_at,
               g.delta + coalesce(sum(s.delta), 0) as remaining
        from credit_ledger g left join credit_ledger s on s.grant_id = g.id
        where g.user_id = %s and g.grant_id is null and (g.expires_at is null or g.expires_at > %s)
          and (g.source <> 'free' or %s)
        group by g.id
        order by g.expires_at asc nulls last, g.id
    """, account_id, at, plan_id == "free")


def held(db, account_id, at: datetime) -> int:
    """Credits promised to jobs that are still running."""
    return one(db, "select coalesce(sum(units), 0) as n from ai_jobs where account_id = %s "
                   "and status = 'running' and created_at > %s", account_id, at - STALE)["n"]


def available(db, account_id, plan_id: str, at: datetime) -> int:
    left = sum(g["remaining"] for g in open_grants(db, account_id, plan_id, at))
    return max(0, left - held(db, account_id, at))


def spend(db, account_id, plan_id: str, units: int, job_id: int, at: datetime) -> None:
    for g in open_grants(db, account_id, plan_id, at):
        taken = min(units, g["remaining"])
        if taken <= 0:
            continue
        db.execute(
            "insert into credit_ledger (user_id, delta, source, grant_id, job_id) values (%s, %s, 'job', %s, %s)",
            (account_id, -taken, g["id"], job_id))
        units -= taken
        if units == 0:
            return


def revoke(db, key: str) -> None:
    """Takes back whatever is left of a grant, after a refund."""
    g = one(db, "select g.id, g.user_id, g.delta + coalesce(sum(s.delta), 0) as remaining "
                "from credit_ledger g left join credit_ledger s on s.grant_id = g.id "
                "where g.key = %s group by g.id", key)
    if g and g["remaining"] > 0:
        db.execute("insert into credit_ledger (user_id, delta, source, grant_id) values (%s, %s, 'refund', %s)",
                   (g["user_id"], -g["remaining"], g["id"]))


# MARK: Jobs

def units_for(seconds: float) -> int:
    return 2 if seconds > prices()["longLectureMinutes"] * 60 else 1


def price_of_run(db, account_id, lecture_id, kind: str, seconds: float) -> int:
    """One credit covers a class's notes and reels. Each can then be redone twice for nothing."""
    done = rows(db, "select kind, seconds from ai_jobs where account_id = %s and lecture_id = %s "
                    "and status = 'done' order by id", account_id, lecture_id)
    # The same identifier with a clearly different length is another class.
    if not done or abs(done[0]["seconds"] - seconds) > max(60, 0.05 * seconds):
        return units_for(seconds)
    before = sum(1 for job in done if job["kind"] == kind)
    if before <= prices()["regenerationsFreePerLecture"]:
        return 0
    return 1


def start_job(db, user: dict, device_id, lecture_id, kind: str, seconds: float) -> dict:
    """Checks the plan, the limits and the credits, and holds what the job will cost."""
    at = now()
    entitled = grant_due(db, user, device_id, at)
    account = entitled["account"]
    if one(db, "select 1 from ai_jobs where account_id = %s and lecture_id = %s and status = 'running' "
               "and created_at > %s", account, lecture_id, at - STALE):
        refuse(409, "busy", "AI is already working on this class.")

    today = at.replace(hour=0, minute=0, second=0, microsecond=0)
    for column, value in (("user_id", user["id"]), ("device_id", device_id)):
        used = one(db, f"select count(*) as attempts, count(distinct lecture_id) as lectures, "
                       f"coalesce(bool_or(lecture_id = %s), false) as known from ai_jobs "
                       f"where {column} = %s and created_at >= %s", lecture_id, value, today)
        if used["attempts"] >= ATTEMPTS_PER_DAY or (used["lectures"] >= LECTURES_PER_DAY and not used["known"]):
            refuse(429, "rate_limited", "That's the limit of AI classes for today. Try again tomorrow.")

    units = price_of_run(db, account, lecture_id, kind, seconds)
    if units > available(db, account, entitled["plan"], at):
        refuse(402, "no_credits", "You're out of AI credits.")
    job = one(db, "insert into ai_jobs (user_id, account_id, device_id, lecture_id, kind, units, plan, seconds) "
                  "values (%s, %s, %s, %s, %s, %s, %s, %s) returning *",
              user["id"], account, device_id, lecture_id, kind, units, entitled["plan"], seconds)
    return job


def finish_job(db, job: dict, succeeded: bool, input_tokens: int, output_tokens: int, cost: float) -> None:
    """A credit is only taken when the job succeeds; its cost is recorded either way."""
    lock(db, job["account_id"])
    db.execute("update ai_jobs set status = %s, input_tokens = %s, output_tokens = %s, cost_usd = %s where id = %s",
               ("done" if succeeded else "failed", input_tokens, output_tokens, cost, job["id"]))
    if succeeded and job["units"]:
        spend(db, job["account_id"], job["plan"], job["units"], job["id"], now())


def spent_today(db) -> float:
    today = now().replace(hour=0, minute=0, second=0, microsecond=0)
    return float(one(db, "select coalesce(sum(cost_usd), 0) as n from ai_jobs where created_at >= %s", today)["n"])


# MARK: What the app is told

def summary(db, user: dict, device_id) -> dict:
    at = now()
    entitled = grant_due(db, user, device_id, at)
    subscription, account = entitled["subscription"], entitled["account"]
    grants = open_grants(db, account, entitled["plan"], at)
    current = [g for g in grants if g["remaining"] > 0 or g["source"] in ("plan", "free")]
    status = "active"
    if subscription and subscription["status"] == "payment_failed":
        status = "paymentFailed"
    elif not subscription and one(db, "select 1 from subscriptions where user_id = %s", user["id"]):
        status = "expired"

    renews = None
    if subscription and not subscription["cancel_at_period_end"] and subscription["status"] != "cancelled":
        renews = subscription["paid_until"]
    ends = subscription["paid_until"] if subscription and renews is None else None
    owner = account == user["id"]
    team = []
    if entitled["plan"] == "institute" and owner:
        team = [m["email"] for m in rows(db, "select email from members where owner_id = %s order by email", user["id"])]
    return {
        "email": user["email"],
        "name": user["name"],
        "plan": entitled["plan"],
        "status": status,
        "creditsLeft": max(0, sum(g["remaining"] for g in grants) - held(db, account, at)),
        "creditsTotal": sum(g["delta"] for g in current),
        "packCredits": sum(g["remaining"] for g in grants if g["source"] == "pack"),
        "renewsAt": renews.isoformat() if renews else None,
        "endsAt": ends.isoformat() if ends else None,
        "period": subscription["period"] if subscription else None,
        "owner": owner,
        "members": team,
        "seatsUsed": len(team) + 1,
        # Only the person paying can change or cancel the subscription.
        "billing": subscription["provider"] if subscription and owner else None,
    }
