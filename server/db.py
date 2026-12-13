from contextlib import contextmanager

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from config import HERE, env, prices


@contextmanager
def connect():
    """One transaction: committed when the block ends, rolled back if it raises."""
    with psycopg.connect(env("DATABASE_URL", "dbname=boardlight"), row_factory=dict_row) as connection:
        yield connection


def migrate() -> None:
    with connect() as db:
        # Two copies of the server can start at once; the second waits for the first.
        db.execute("select pg_advisory_xact_lock(hashtext('boardlight.migrate'))")
        db.execute((HERE / "schema.sql").read_text())
        db.execute(
            "insert into price_config (version, body) values (%s, %s) on conflict (version) do nothing",
            (prices()["version"], Jsonb(prices())),
        )


def one(db, query: str, *values) -> dict | None:
    return db.execute(query, values).fetchone()


def rows(db, query: str, *values) -> list[dict]:
    return db.execute(query, values).fetchall()
