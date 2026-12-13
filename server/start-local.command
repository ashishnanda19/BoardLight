#!/bin/sh
# Runs the Boardlight server on this Mac so that sign-in can be tried. Not for real users:
# nothing is emailed, the sign-in page just opens in your browser.
set -e
cd "$(dirname "$0")"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
for bin in /opt/homebrew/opt/postgresql*/bin; do [ -d "$bin" ] && PATH="$PATH:$bin"; done
command -v pg_ctl >/dev/null || { echo "PostgreSQL is needed: brew install postgresql@18"; exit 1; }

if [ ! -x .venv/bin/uvicorn ]; then
    python3 -m venv .venv
    .venv/bin/pip install -q -r requirements.txt
fi

local_dir="$PWD/.local"
data="$local_dir/postgres"
mkdir -p "$local_dir"
[ -d "$data" ] || initdb -D "$data" -U boardlight --auth=trust -E UTF8 >/dev/null
if ! pg_ctl -D "$data" status >/dev/null 2>&1; then
    # A socket in this folder only: nothing listens on the network.
    pg_ctl -D "$data" -l "$local_dir/postgres.log" -o "-c listen_addresses='' -k '$local_dir' -p 54329" -w start >/dev/null
fi
trap 'pg_ctl -D "$data" -m fast stop >/dev/null 2>&1' EXIT
trap 'exit 0' INT TERM HUP

defaults write app.boardlight.mac serverURL http://127.0.0.1:8787
echo "Boardlight now uses the server on this Mac. Quit and reopen the app if it is running."
echo "Keep this window open. To undo: defaults delete app.boardlight.mac serverURL"

# Keys and email settings, if you have added any (see .env.example for the names).
if [ -f .env ]; then set -a; . ./.env; set +a; fi

DATABASE_URL="host='$local_dir' port=54329 user=boardlight dbname=postgres" \
    BOARDLIGHT_DEV=1 BOARDLIGHT_DEV_OPEN_LINKS=1 \
    .venv/bin/uvicorn app:app --host 127.0.0.1 --port 8787
