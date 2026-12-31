"""Command line: fetch a source sample, write the normalised batch, and (only with --apply) load it into PostgreSQL.

Database access uses the standard libpq environment variables (PGHOST, PGUSER, PGPASSWORD, ...) through psql.
No credential is ever passed as an argument, written to a file or printed. --apply must point at a database you
intend to write to (CI test database, or a staff-approved target); nothing here talks to Supabase on its own."""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

from .adapters import statsbomb_open_data as statsbomb
from .core import BatchError, SourceUnavailable, sha256_bytes, validate_batch

SAFE_PATH = re.compile(r"^[A-Za-z0-9_./-]+$")


def _psql(sql_file: Path) -> str:
    result = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-f", str(sql_file)],
                            capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or "psql failed")
    return result.stdout.strip()


def load_batch(source_key: str, batch_path: Path) -> dict[str, Any]:
    if not SAFE_PATH.match(str(batch_path)) or not SAFE_PATH.match(source_key):
        raise ValueError("unsafe path or source key")
    sql = batch_path.with_suffix(".load.sql")
    sql.write_text(f"\\set batch `cat {batch_path}`\nselect private.ingest_batch('{source_key}', :'batch'::jsonb);\n", encoding="utf-8")
    return json.loads(_psql(sql).splitlines()[-1])


def record_failure(source_key: str, message: str) -> None:
    if not SAFE_PATH.match(source_key):
        raise ValueError("unsafe source key")
    sql = Path(".cache/ingestion/failure.sql")
    sql.parent.mkdir(parents=True, exist_ok=True)
    safe = message.replace("'", "''")[:900]
    sql.write_text(f"select private.record_failed_ingestion('{source_key}', '{safe}');\n", encoding="utf-8")
    _psql(sql)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="source", required=True)
    sb = sub.add_parser("statsbomb", help="StatsBomb Open Data sample")
    sb.add_argument("--competition-id", type=int, required=True)
    sb.add_argument("--season-id", type=int, required=True)
    sb.add_argument("--match-id", type=int, action="append")
    sb.add_argument("--limit", type=int, default=3)
    for p in (sb,):
        p.add_argument("--out", default=".cache/ingestion/batch.json")
        p.add_argument("--apply", action="store_true", help="load into the database selected by the PG* environment variables")
    args = parser.parse_args(argv)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    try:
        batch, hashes = statsbomb.fetch_batch(args.competition_id, args.season_id, args.match_id, args.limit)
        validate_batch(batch)
    except (SourceUnavailable, BatchError, ValueError) as exc:
        print(f"SOURCE FAILED: {exc}", file=sys.stderr)
        if args.apply:
            record_failure(statsbomb.SOURCE_KEY, str(exc))
        return 1
    batch["run"] = {"payload_sha256": sha256_bytes(json.dumps(hashes, sort_keys=True).encode())}
    out.write_text(json.dumps(batch, ensure_ascii=False), encoding="utf-8")
    counts = {k: len(v) for k, v in batch.items() if isinstance(v, list)}
    print("batch written:", json.dumps(counts))
    if args.apply:
        print("load result:", json.dumps(load_batch(statsbomb.SOURCE_KEY, out)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
