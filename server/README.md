# Boardlight server (first piece)

One endpoint, `POST /v1/notes`, which turns a transcript into headings and key points with
Claude Haiku 5.5. Accounts, credits, limits and payments come in Milestone 7.

**Run it on this Mac only. Do not deploy it.** It has no sign-in, so anyone who could reach it
could spend your API credit.

```sh
cd server
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m pytest -q                      # no key needed
ant auth login                                     # browser sign-in to the Claude Console, or:
export ANTHROPIC_API_KEY=...                       # a key from the Claude Console
.venv/bin/uvicorn app:app --host 127.0.0.1 --port 8787
```

To make the app use it (without this, notes are made on the Mac):

```sh
defaults write app.boardlight.mac notesServerURL http://127.0.0.1:8787
defaults delete app.boardlight.mac notesServerURL  # to stop
```

Each request logs its token counts and cost.
