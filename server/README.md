# Boardlight server

Sign-in, plans, credits, payments, the owner dashboard and the two AI jobs
(`POST /v1/notes` and `POST /v1/reels`, both on Claude Haiku 5.5). FastAPI and PostgreSQL.

**Test mode only so far.** Nothing here has run against a real payment account.

## Run it on this Mac

```sh
cd server
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m pytest -q          # no keys needed; starts its own PostgreSQL (brew install postgresql)

createdb boardlight                     # with PostgreSQL running
ant auth login                          # browser sign-in to the Claude Console, or:
export ANTHROPIC_API_KEY=...            # a key from the Claude Console
BOARDLIGHT_DEV=1 OWNER_PASSWORD=choose-one .venv/bin/uvicorn app:app --host 127.0.0.1 --port 8787
```

With `BOARDLIGHT_DEV=1` and no SMTP settings, sign-in links are printed in this window instead of
emailed; with `BOARDLIGHT_DEV_OPEN_LINKS=1` as well, they open in the browser. Both let anyone who
can reach the server sign in as any address, so never set them on a public server.

The short way, for trying sign-in on this Mac: double-click `start-local.command`. It starts its own
PostgreSQL in `server/.local/`, points the app at `127.0.0.1:8787` and opens each sign-in link in the
browser. Closing its window stops everything. It reads keys and email settings from `server/.env`
if there is one; with SMTP set there, sign-in links are emailed instead.

To point the app at it (a release build would have the address built in):

```sh
defaults write app.boardlight.mac serverURL http://127.0.0.1:8787
defaults delete app.boardlight.mac serverURL   # to stop
```

Owner dashboard: <http://127.0.0.1:8787/owner> (user `owner`, the password you chose).

## Payments in test mode

The names of all settings are in `.env.example`. Keys go in the environment, never in the repo.

**Razorpay (rupees).** Create a test account, then: API keys; four subscription plans (Pro and
Institute, monthly and yearly, at the prices in `price_config.json`); a webhook to
`<public address>/webhooks/razorpay` with your own secret, for `payment_link.paid`,
`subscription.charged`, `subscription.pending`, `subscription.halted`, `subscription.cancelled` and
`refund.processed`. Razorpay refuses `localhost` and some tunnel domains, so the server needs a
public test address.

**Paddle (dollars).** Create a sandbox account, then: an API key and a client-side token; prices for
Creator, the credit pack, and Pro and Institute monthly and yearly; set the default payment link to
`<public address>/pay`; a notification destination at `<public address>/webhooks/paddle` for
`transaction.completed`, `transaction.payment_failed`, `subscription.updated`,
`subscription.canceled`, `adjustment.created` and `adjustment.updated`.

## On Vercel

One Vercel project, built from the repo root, holds both the download page (`website/`) and this
server (`api/index.py`). `vercel.json` decides which addresses reach the server. In the project's
settings leave Root Directory empty; pushing to `main` deploys.

Until a database is connected, only the page and `/v1/prices` work. Add these under Settings →
Environment Variables, then redeploy:

| For | Variables |
|---|---|
| Everything that signs in | `DATABASE_URL` (Vercel → Storage → Neon adds it) |
| Sign-in emails | `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `SMTP_FROM` |
| AI notes and reels | `ANTHROPIC_API_KEY`; `DAILY_SPEND_CAP_USD` (5 by default) |
| Owner dashboard | `OWNER_PASSWORD`; `OWNER_EMAIL` for the spending-cap alert |
| Payments | the `RAZORPAY_` and `PADDLE_` names above, with test keys |

Links in emails use the project's production domain; set `BOARDLIGHT_BASE_URL` to use another.
Never set the `BOARDLIGHT_DEV` settings here. `jobs.py` isn't scheduled: credits are also granted
the next time the server hears from a user.

Vercel's free Hobby plan is for non-commercial use, so taking payments needs a paid plan.
