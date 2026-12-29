"""Shared ingestion helpers: safe fetching with bounded retries, batch validation and hashing."""
from __future__ import annotations

import hashlib
import json
import time
from typing import Any, Callable
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

BATCH_SECTIONS = (
    "competitions", "seasons", "competition_seasons", "clubs", "players", "matches",
    "lineups", "events", "player_stats", "team_stats", "team_history",
)
RETRYABLE_HTTP = {408, 425, 429, 500, 502, 503, 504}
USER_AGENT = "VelScout-Ingestion/1.0 (+https://github.com/imvel7/vel-scouting)"


class SourceUnavailable(Exception):
    """The source could not be read (network error, repeated server errors, or a missing file)."""


class BatchError(ValueError):
    """The normalised batch is malformed."""


def sha256_bytes(payload: bytes) -> str:
    return hashlib.sha256(payload).hexdigest()


def fetch_bytes(url: str, *, retries: int = 3, backoff: float = 1.5, timeout: float = 45,
                opener: Callable[..., Any] = urlopen, sleep: Callable[[float], None] = time.sleep) -> bytes:
    """GET a URL. Retries only transient failures (network errors and 408/425/429/5xx) with exponential backoff.
    4xx responses other than the listed ones are final and are not retried."""
    if not url.startswith("https://"):
        raise SourceUnavailable(f"Only https sources are allowed: {url}")
    last: Exception | None = None
    for attempt in range(retries + 1):
        try:
            with opener(Request(url, headers={"User-Agent": USER_AGENT}), timeout=timeout) as response:
                return response.read()
        except HTTPError as exc:
            if exc.code not in RETRYABLE_HTTP:
                raise SourceUnavailable(f"HTTP {exc.code} for {url}") from exc
            last = exc
        except (URLError, TimeoutError, ConnectionError) as exc:
            last = exc
        if attempt < retries:
            sleep(backoff * (2 ** attempt))
    raise SourceUnavailable(f"Giving up after {retries + 1} attempts: {url} ({last})")


def fetch_json(url: str, **kwargs: Any) -> tuple[Any, str]:
    payload = fetch_bytes(url, **kwargs)
    try:
        return json.loads(payload.decode("utf-8")), sha256_bytes(payload)
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise SourceUnavailable(f"Source returned invalid JSON: {url}") from exc


def empty_batch() -> dict[str, Any]:
    batch: dict[str, Any] = {name: [] for name in BATCH_SECTIONS}
    batch["run"] = {}
    return batch


def validate_batch(batch: Any) -> None:
    """Structural check before loading. Record-level problems are handled (and logged) by the database function."""
    if not isinstance(batch, dict):
        raise BatchError("batch must be an object")
    unknown = set(batch) - set(BATCH_SECTIONS) - {"run"}
    if unknown:
        raise BatchError(f"unknown batch sections: {sorted(unknown)}")
    for name in BATCH_SECTIONS:
        if name in batch and not isinstance(batch[name], list):
            raise BatchError(f"section {name} must be a list")
        for record in batch.get(name, []):
            if not isinstance(record, dict):
                raise BatchError(f"section {name} contains a non-object record")
