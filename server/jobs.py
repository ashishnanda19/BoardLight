"""Run daily (cron or the host's scheduler): makes the month's credit grants that have fallen due.

    python jobs.py

The server also makes a grant when it next hears from that user, so a missed run loses nothing.
"""

from credits import grant_subscription_month, lock, now
from db import connect, rows


def monthly_grants() -> int:
    with connect() as db:
        at = now()
        due = rows(db, "select * from subscriptions where paid_until > %s", at)
        for subscription in due:
            lock(db, subscription["user_id"])
            grant_subscription_month(db, subscription, at)
        return len(due)


if __name__ == "__main__":
    print(f"checked {monthly_grants()} subscriptions")
