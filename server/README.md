# Boardlight server (first piece)

Two endpoints, both using Claude Haiku 5.5: `POST /v1/notes` turns a transcript into headings
and key points, and `POST /v1/reels` chooses the stretches to cut as reels. Accounts, credits, limits and payments come in Milestone 7.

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

To make the app use it (without this, the Mac writes the notes and picks the reels itself):

```sh
defaults write app.boardlight.mac notesServerURL http://127.0.0.1:8787
defaults delete app.boardlight.mac notesServerURL  # to stop
```

Each request logs its token counts and cost.
