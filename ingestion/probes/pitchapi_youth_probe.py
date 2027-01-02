"""PitchAPI youth-coverage probe (measurement only). Independent of the API-Football probe and of the StatsBomb adapter.

Uses only endpoints documented at https://pitchapi.dev/docs (base https://api.pitchapi.dev/v1, header X-API-KEY):
  GET /leagues, /leagues/{id}/matches?season=&status=, /matches/{id}/lineups|players|stats|shots|advanced/players, /players/{id}.
Where the documentation does not name a field (bench list, per-player stat keys, profile keys), the probe records the OBSERVED key NAMES
(never values) so the first real run shows the real schema; it never invents a field.

Safety (each covered by ingestion/tests/test_pitchapi_youth_probe.py):
- key only from the environment variable PITCHAPI_KEY; never written anywhere; redacted from every error message;
- hard request budget (default 300/run, adjustable), provider quota header, per-minute pacing, controlled waits on 429/5xx;
- resumable: finished steps are stored and never requested again;
- state/report hold numbers, booleans, statuses and schema key NAMES only: no player names, birth dates, images, player ids or raw payloads;
- writes nothing to Supabase and publishes nothing.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterator
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen

from .pitchapi_youth_targets import TARGETS

BASE_URL = "https://api.pitchapi.dev/v1"
KEY_ENV = "PITCHAPI_KEY"
STATUS_ICON = {"available": "✅", "partial": "🟡", "unavailable": "❌", "not_measured": "⬜", "plan_blocked": "🔒", "not_youth_competition": "➖"}
LEAGUE_ID = re.compile(r"^l_[0-9A-Za-z]{6}$")
MATCH_ID = re.compile(r"^m_[0-9A-Za-z]{6}$")
PLAYER_ID = re.compile(r"^p_[0-9A-Za-z]{6}$")
RIGHTS_FLAGS = {
    "own_use_permission": "Provider terms (section 3) permit commercial and non-commercial products, storing and display of the Output (read 1 Jan 2027; not a legal review).",
    "third_party_rights_status": "unverified",
    "third_party_rights_note": ("Terms section 4: the service grants NO licence to the underlying competition, match, club or player data, names or images; "
                                "the user is solely responsible for permissions from competitions, clubs and leagues. Not verified for Vel Scout."),
}


class QuotaStop(Exception):
    """Stop cleanly (own budget, provider daily quota, repeated rate limiting)."""


class AuthError(Exception):
    """Key missing/invalid/suspended. Nothing else is attempted."""


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def default_transport(url: str, headers: dict[str, str], timeout: float = 45.0) -> tuple[int, dict[str, str], bytes]:
    try:
        with urlopen(Request(url, headers=headers), timeout=timeout) as r:
            return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read()
    except HTTPError as e:
        return e.code, {k.lower(): v for k, v in (e.headers or {}).items()}, e.read() or b""
    except (URLError, TimeoutError, OSError) as e:
        return 0, {}, type(e).__name__.encode()


class Client:
    """Budget-aware client. Result: {ok, data, error_kind, error_code}. error_kind: None|plan|not_found|api|server|network."""

    def __init__(self, key: str, *, max_requests: int, reserve: int, min_interval: float = 0.2,
                 transport: Callable[..., Any] = default_transport, sleep: Callable[[float], None] = time.sleep):
        if not key:
            raise AuthError(f"{KEY_ENV} is not set")
        self._key, self.max_requests, self.reserve, self.min_interval = key, max_requests, reserve, min_interval
        self._transport, self._sleep = transport, sleep
        self.used, self.remaining, self._last = 0, None, 0.0

    def get(self, path: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        url = f"{BASE_URL}{path}" + (f"?{urlencode(sorted((params or {}).items()))}" if params else "")
        retries_429 = retries_5xx = 0
        while True:
            if self.used >= self.max_requests:
                raise QuotaStop(f"own request budget reached ({self.used}/{self.max_requests})")
            if self.remaining is not None and self.remaining <= self.reserve:
                raise QuotaStop(f"provider reports {self.remaining} requests left (reserve {self.reserve})")
            wait = self.min_interval - (time.monotonic() - self._last)
            if self._last and wait > 0:
                self._sleep(wait)
            self.used += 1
            self._last = time.monotonic()
            status, headers, body = self._transport(url, {"X-API-KEY": self._key, "Accept": "application/json"})
            rem = headers.get("x-quota-remaining")
            if rem is not None and rem.lstrip("-").isdigit():
                self.remaining = int(rem)
            code = error_code(body)
            if status == 401:
                raise AuthError("provider rejected the key (HTTP 401)")  # never echo provider text
            if status == 403 and code == "SUBSCRIPTION_SUSPENDED":
                raise AuthError("subscription suspended (HTTP 403)")
            if status == 403:
                return {"ok": False, "data": None, "error_kind": "plan", "error_code": code or "HTTP_403"}
            if status == 429:
                if code == "DAILY_QUOTA_EXCEEDED":
                    raise QuotaStop("provider daily quota exceeded")
                retries_429 += 1
                if retries_429 > 2:
                    raise QuotaStop("rate limited repeatedly (HTTP 429)")
                ra = headers.get("retry-after", "")
                self._sleep(float(ra) if ra.isdigit() else 61.0)
                continue
            if status == 0 or status >= 500:
                retries_5xx += 1
                if retries_5xx > 2:
                    return {"ok": False, "data": None, "error_kind": "network" if status == 0 else "server", "error_code": code or f"HTTP_{status}"}
                self._sleep(2.0 ** retries_5xx)
                continue
            if status == 404:
                return {"ok": False, "data": None, "error_kind": "not_found", "error_code": code or "HTTP_404"}
            if status >= 400:
                return {"ok": False, "data": None, "error_kind": "api", "error_code": code or f"HTTP_{status}"}
            try:
                parsed = json.loads(body.decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                return {"ok": False, "data": None, "error_kind": "api", "error_code": "UNREADABLE_BODY"}
            if not isinstance(parsed, dict) or "data" not in parsed:
                return {"ok": False, "data": None, "error_kind": "api", "error_code": "NO_DATA_ENVELOPE"}
            return {"ok": True, "data": parsed["data"], "error_kind": None, "error_code": ""}


def error_code(body: bytes) -> str:
    """Only the documented machine code (e.g. PLAN_UPGRADE_REQUIRED); free-text messages are dropped, so nothing sensitive is kept."""
    try:
        code = (json.loads(body.decode("utf-8")).get("error") or {}).get("code")
    except (ValueError, UnicodeDecodeError, AttributeError):
        return ""
    return code if isinstance(code, str) and re.fullmatch(r"[A-Z_]{3,40}", code) else ""


# ------------------------------------------------------------------ classification of catalogue entries
def season_label(s: Any) -> str | None:
    if isinstance(s, str):
        return s
    if isinstance(s, dict):
        for k in ("season", "name", "id", "label"):
            if isinstance(s.get(k), str):
                return s[k]
    return None


def season_sort_key(label: str) -> int:
    m = re.search(r"(19|20)\d{2}", label)
    return int(m.group(0)) if m else 0


def league_record(item: dict[str, Any]) -> dict[str, Any] | None:
    if not isinstance(item, dict) or not LEAGUE_ID.match(str(item.get("id", ""))) or not item.get("name"):
        return None
    seasons = sorted({x for x in (season_label(s) for s in item.get("seasons") or []) if x}, key=lambda x: (-season_sort_key(x), x))
    return {"id": item["id"], "name": str(item["name"]), "country_code": item.get("country_code"), "is_free": item.get("is_free"), "seasons": seasons}


def classify_competition(name: str) -> dict[str, str]:
    """Name-based CANDIDATE detection only. The catalogue has no age-group field, so a match is never verified."""
    for kind, rx in TARGETS["candidate_patterns"]:
        if re.search(rx, name, re.I):
            return {"status": "candidate", "kind": kind, "verification": "unverified (name match only; age restriction not visible in the catalogue)"}
    return {"status": "not_youth_competition", "kind": "", "verification": "no youth/academy/reserve marker in the name"}


def build_catalogue(leagues: list[dict[str, Any]]) -> list[dict[str, Any]]:
    out = []
    for item in leagues:
        rec = league_record(item)
        if rec:
            out.append({**rec, "classification": classify_competition(rec["name"])})
    prio = set(TARGETS["priority_country_codes"])
    out.sort(key=lambda r: (r["country_code"] not in prio, r["name"].lower(), r["id"]))
    return out


# ------------------------------------------------------------------ structure-only summarisers (no values leave these functions)
def walk_entries(obj: Any, group: str | None = None) -> Iterator[tuple[str | None, str, Any]]:
    if isinstance(obj, dict):
        if isinstance(obj.get("key"), str) and "value" in obj:
            yield group, obj["key"], obj["value"]
            return
        for k, v in obj.items():
            yield from walk_entries(v, k if isinstance(v, (list, dict)) else group)
    elif isinstance(obj, list):
        for x in obj:
            yield from walk_entries(x, group)


def as_list(data: Any, *keys: str) -> list[Any]:
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        for k in keys:
            if isinstance(data.get(k), list):
                return data[k]
    return []


def contains_text(obj: Any, needle: str) -> bool:
    if isinstance(obj, str):
        return needle.lower() in obj.lower()
    if isinstance(obj, dict):
        return any(contains_text(v, needle) or contains_text(k, needle) for k, v in obj.items())
    if isinstance(obj, list):
        return any(contains_text(x, needle) for x in obj)
    return False


def summarize_league_matches(data: Any) -> dict[str, Any]:
    matches = as_list(data, "matches") if isinstance(data, (dict, list)) else []
    ids, teams = [], set()
    for m in matches:
        if not isinstance(m, dict) or not MATCH_ID.match(str(m.get("id", ""))):
            continue
        ids.append((str(m.get("date") or m.get("time_utc") or ""), m["id"]))
        for side in ("home_team", "away_team"):
            t = m.get(side)
            ident = t.get("id") if isinstance(t, dict) else t
            if ident:
                teams.add(str(ident))
    ids.sort()
    return {"matches_played": len(ids), "teams": len(teams), "sample_match_id": ids[len(ids) // 2][1] if ids else None}


def summarize_lineups(data: Any) -> dict[str, Any]:
    root = data.get("lineups", data) if isinstance(data, dict) else {}
    sides = {}
    for side in ("home", "away"):
        s = root.get(side) if isinstance(root, dict) else None
        if not isinstance(s, dict):
            sides[side] = None
            continue
        bench_key = next((k for k in ("bench", "substitutes", "subs") if isinstance(s.get(k), list)), None)
        sides[side] = {"confirmed": s.get("confirmed") is True, "predicted_label": s.get("lineup_type") == "predicted", "formation": bool(s.get("formation")),
                       "starters": len(s.get("starters") or []) if isinstance(s.get("starters"), list) else 0,
                       "bench": len(s[bench_key]) if bench_key else 0, "bench_key": bench_key,
                       "player_keys": sorted({k for p in (s.get("starters") or [])[:3] if isinstance(p, dict) for k in p})}
    return {"sides": sides}


def summarize_players(data: Any) -> dict[str, Any]:
    lines = as_list(data, "players")
    with_min = with_goal = with_assist = with_stats = 0
    observed: set[str] = set()
    pid = None
    for line in lines:
        if not isinstance(line, dict):
            continue
        pid = pid or next((v for v in (line.get("player_id"), line.get("id"), (line.get("player") or {}).get("id") if isinstance(line.get("player"), dict) else None)
                           if isinstance(v, str) and PLAYER_ID.match(v)), None)
        m = g = a = s = False
        for grp, key, val in walk_entries(line):
            observed.add(f"{grp}.{key}")
            if val is None:
                continue
            m |= grp == "top_stats" and bool(re.search(r"minute", key, re.I))
            g |= grp == "top_stats" and bool(re.search(r"^goal", key, re.I))
            a |= grp == "top_stats" and bool(re.search(r"assist", key, re.I))
            s |= grp in ("attack", "defense", "duels")
        with_min += m
        with_goal += g
        with_assist += a
        with_stats += s
    return {"players": len(lines), "with_minutes": with_min, "with_goals": with_goal, "with_assists": with_assist, "with_stats": with_stats,
            "observed_stat_keys": sorted(observed)[:150], "_carry_pid": pid}


def summarize_stats(data: Any) -> dict[str, Any]:
    return {"present": bool(data), "has_expected_goals_group": contains_text(data, "Expected goals")}


def summarize_shots(data: Any) -> dict[str, Any]:
    shots = as_list(data, "shots")
    return {"shots": len(shots), "with_expected_goals": sum(1 for s in shots if isinstance(s, dict) and s.get("expected_goals") is not None)}


def summarize_advanced_players(data: Any) -> dict[str, Any]:
    players = as_list(data, "players")
    paths: set[str] = set()

    def leaves(o: Any, prefix: str = "") -> None:
        if isinstance(o, dict):
            for k, v in o.items():
                leaves(v, f"{prefix}.{k}" if prefix else k)
        elif o is not None and prefix:
            paths.add(re.sub(r"\d+", "#", prefix))

    with_xag = 0
    for p in players:
        if isinstance(p, dict):
            leaves(p)
            c = p.get("creation")
            with_xag += isinstance(c, dict) and c.get("xag") is not None
    return {"players": len(players), "with_xag": with_xag, "metric_paths": len(paths), "observed_metric_paths": sorted(paths)[:150]}


def summarize_profile(data: Any) -> dict[str, Any]:
    d = data.get("player", data) if isinstance(data, dict) and isinstance(data.get("player"), dict) else data
    keys = sorted(k for k, v in d.items() if v is not None) if isinstance(d, dict) else []
    has = lambda rx: any(re.search(rx, k, re.I) for k in keys)  # key NAMES only
    return {"keys": keys, "has_name": has(r"name"), "has_position": has(r"position"), "has_country": has(r"country|nation"),
            "has_shirt_number": has(r"number|shirt"), "has_birth_date": has(r"birth|dob|age")}


# ------------------------------------------------------------------ per-field classification
def classify(entry: dict[str, Any]) -> dict[str, dict[str, str]]:
    steps = entry.get("steps", {})
    out: dict[str, dict[str, str]] = {}
    put = lambda f, st, why="": out.__setitem__(f, {"status": st, "reason": why})
    share = lambda c, n: "unavailable" if not n or not c else "available" if c == n else "partial"
    fields = ("teams", "finished_matches", "lineup_confirmed", "lineup_starting_xi", "lineup_bench", "player_match_minutes", "player_match_stats",
              "shots_xg", "team_xg", "player_xag", "advanced_metrics", "player_profile", "player_birth_date")

    blocked = next((s for s in steps.values() if isinstance(s, dict) and s.get("error_kind") == "plan"), None)
    if blocked and "league_matches" in steps and steps["league_matches"].get("error_kind") == "plan":
        for f in fields:
            put(f, "plan_blocked", f"{blocked['error_code']}")
        put("player_season_totals", "plan_blocked", blocked["error_code"])
        return out
    lm = steps.get("league_matches")
    if not lm:
        for f in fields:
            put(f, "not_measured", "not probed yet")
    elif lm.get("error_kind"):
        for f in fields:
            put(f, "unavailable", f"{lm['error_kind']}: {lm['error_code']}")
    else:
        put("teams", "available" if lm["teams"] else "unavailable", "" if lm["teams"] else "no teams in the match list")
        put("finished_matches", "available" if lm["matches_played"] else "unavailable", f"{lm['matches_played']} played matches listed")
    put("player_season_totals", "unavailable", "documentation lists no season-total endpoint; only derivable by aggregating /matches/{id}/players over every played match")

    def step_fields(name, ff, fn):
        s = steps.get(name)
        if not s:
            why = "no sample match" if lm and not lm.get("error_kind") and lm.get("sample_match_id") is None else "not probed yet"
            for f in ff:
                if f not in out:
                    put(f, "unavailable" if why == "no sample match" else "not_measured", why)
        elif s.get("error_kind") == "plan":
            for f in ff:
                put(f, "plan_blocked", s["error_code"])
        elif s.get("error_kind"):
            for f in ff:
                put(f, "unavailable", f"{s['error_kind']}: {s['error_code']}")
        else:
            fn(s)

    def lineup(s):
        sd = [s["sides"].get("home"), s["sides"].get("away")]
        if not any(sd):
            for f in ("lineup_confirmed", "lineup_starting_xi", "lineup_bench"):
                put(f, "unavailable", "no home/away lineup object in the sample match")
            return
        conf = [x for x in sd if x and x["confirmed"]]
        put("lineup_confirmed", "available" if len(conf) == 2 else "partial" if conf else "unavailable",
            "confirmed lineups (sample match)" if conf else "only predicted/unconfirmed lineups: NOT a verified squad")
        full = [x for x in sd if x and x["starters"] == 11]
        put("lineup_starting_xi", "available" if len(full) == 2 else "partial" if any(x and x["starters"] for x in sd) else "unavailable", "sample match only")
        bench = [x for x in sd if x and x["bench"]]
        put("lineup_bench", "available" if len(bench) == 2 else "partial" if bench else "unavailable",
            "bench list key not documented; detected by name among bench/substitutes/subs" if not bench else "sample match only")

    def players(s):
        n = s["players"]
        put("player_match_minutes", share(s["with_minutes"], n), "minute key matched by name in top_stats; verify in observed_stat_keys" if n else "no player lines")
        put("player_match_stats", share(s["with_stats"], n), "any non-null value in attack/defense/duels; sample match only" if n else "no player lines")

    step_fields("lineups", ("lineup_confirmed", "lineup_starting_xi", "lineup_bench"), lineup)
    step_fields("players", ("player_match_minutes", "player_match_stats"), players)
    step_fields("shots", ("shots_xg",), lambda s: put("shots_xg", share(s["with_expected_goals"], s["shots"]), "shots[].expected_goals, sample match" if s["shots"] else "no shots returned"))
    step_fields("stats", ("team_xg",), lambda s: put("team_xg", "available" if s["has_expected_goals_group"] else "unavailable", "'Expected goals' group in match stats"))
    step_fields("advanced_players", ("player_xag", "advanced_metrics"), lambda s: (
        put("player_xag", share(s["with_xag"], s["players"]), "creation.xag (docs: xA itself is not served)" if s["players"] else "no advanced player rows"),
        put("advanced_metrics", "available" if s["metric_paths"] >= 10 else "partial" if s["metric_paths"] else "unavailable", f"{s['metric_paths']} distinct metric paths observed")))
    step_fields("profile", ("player_profile", "player_birth_date"), lambda s: (
        put("player_profile", share(sum([s["has_name"], s["has_position"], s["has_country"]]), 3), "name + position + country keys present"),
        put("player_birth_date", "available" if s["has_birth_date"] else "unavailable", "birth-date-like key present" if s["has_birth_date"] else "no birth-date-like key (docs list none)")))
    for f in fields:
        out.setdefault(f, {"status": "not_measured", "reason": "not probed yet"})
    return out


def verdict(c: dict[str, dict[str, str]]) -> str:
    core = [c[f]["status"] for f in ("lineup_confirmed", "player_match_minutes", "player_match_stats")]
    if all(s == "plan_blocked" for s in core):
        return "plan_blocked"
    if all(s == "not_measured" for s in core):
        return "not_measured"
    if all(s == "available" for s in core):
        return "usable"
    return "partial" if any(s in ("available", "partial") for s in core) else "unusable"


# ------------------------------------------------------------------ state
def new_state() -> dict[str, Any]:
    return {"version": 1, "created": now_iso(), "updated": now_iso(), "runs": [], "catalogue": None, "probe": {}, **RIGHTS_FLAGS}


def load_state(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else new_state()


def save_state(path: Path, state: dict[str, Any]) -> None:
    state["updated"] = now_iso()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False, indent=1, sort_keys=True), encoding="utf-8")
    tmp.replace(path)


# ------------------------------------------------------------------ phases
def discover(client: Client, state: dict[str, Any], save: Callable[[], None]) -> None:
    if state["catalogue"] is not None:
        return
    res = client.get("/leagues")
    if not res["ok"]:
        state["catalogue_error"] = f"{res['error_kind']}: {res['error_code']}"
        save()
        return
    state["catalogue"] = build_catalogue(as_list(res["data"], "leagues"))
    state.pop("catalogue_error", None)
    save()


def queue(state: dict[str, Any]) -> list[tuple[str, str]]:
    cands = [r for r in (state.get("catalogue") or []) if r["classification"]["status"] == "candidate"]
    out = []
    for rank in range(TARGETS["seasons_per_league"]):
        for r in cands:
            if rank < len(r["seasons"]):
                out.append((r["id"], r["seasons"][rank]))
    return out


def probe_one(client: Client, state: dict[str, Any], lid: str, season: str, save: Callable[[], None]) -> None:
    rec = next(r for r in state["catalogue"] if r["id"] == lid)
    entry = state["probe"].setdefault(f"{lid}:{season}", {"league": lid, "season": season, "steps": {}})
    steps = entry["steps"]
    if rec.get("is_free") is False:
        steps["league_matches"] = {"error_kind": "plan", "error_code": "CATALOGUE_IS_FREE_FALSE"}  # documented flag: no request needed
        entry["done"] = True
        save()
        return

    carry: dict[str, Any] = {}

    def run(name, path, params, fn):
        if name in steps:
            return
        res = client.get(path, params)
        steps[name] = fn(res["data"]) if res["ok"] else {"error_kind": res["error_kind"], "error_code": res["error_code"]}
        carry.update({k: steps[name].pop(k) for k in [k for k in steps[name] if k.startswith("_carry_")]})  # kept in memory only, never saved
        steps[name]["at"] = now_iso()
        save()

    run("league_matches", f"/leagues/{lid}/matches", {"season": season, "status": "played"}, summarize_league_matches)
    lm = steps["league_matches"]
    mid = lm.get("sample_match_id")
    if mid:
        run("lineups", f"/matches/{mid}/lineups", None, summarize_lineups)
        if "players" in steps and "profile" not in steps:
            del steps["players"]  # interrupted earlier: the player id is deliberately not stored, so fetch the player lines again
        run("players", f"/matches/{mid}/players", None, summarize_players)
        run("stats", f"/matches/{mid}/stats", None, summarize_stats)
        run("shots", f"/matches/{mid}/shots", None, summarize_shots)
        run("advanced_players", f"/matches/{mid}/advanced/players", None, summarize_advanced_players)
        pid = carry.get("_carry_pid")
        if "profile" not in steps:
            if pid:
                run("profile", f"/players/{quote(pid)}", None, summarize_profile)
            else:
                steps["profile"] = {"error_kind": "api", "error_code": "NO_PLAYER_ID_IN_MATCH_PLAYERS"}
    entry["done"] = True
    save()


def run_probe(client: Client, state: dict[str, Any], save: Callable[[], None]) -> None:
    for lid, season in queue(state):
        if state["probe"].get(f"{lid}:{season}", {}).get("done"):
            continue
        probe_one(client, state, lid, season, save)


# ------------------------------------------------------------------ report
def render_report(state: dict[str, Any]) -> str:
    L = ["# PitchAPI Youth Coverage Probe", "", f"_Generated {now_iso()} · measurement only; nothing written to Supabase; no player or report published; no raw API data stored._", "",
         "> **Rights flag:** " + RIGHTS_FLAGS["own_use_permission"], ">", f"> `third_party_rights_status: {RIGHTS_FLAGS['third_party_rights_status']}` — {RIGHTS_FLAGS['third_party_rights_note']}", ""]
    cat = state.get("catalogue")
    if cat is None:
        L += ["## Status", "", f"Catalogue not fetched yet ({state.get('catalogue_error', 'not attempted')}). Run the probe again.", ""]
        return "\n".join(L)
    cands = [r for r in cat if r["classification"]["status"] == "candidate"]
    non = [r for r in cat if r["classification"]["status"] != "candidate"]
    q = queue(state)
    done = [k for k in q if state["probe"].get(f"{k[0]}:{k[1]}", {}).get("done")]
    L += ["## Summary", "", f"- Catalogue leagues read from the API: **{len(cat)}** (not assumed). Youth-name candidates: **{len(cands)}**. `not_youth_competition`: **{len(non)}**.",
          f"- League/season pairs planned: {len(q)}; probed: {len(done)}. Requests used across runs: {sum(r.get('used', 0) for r in state['runs'])}."]
    if not cands:
        L += ["- **No youth, academy, reserve or age-group competition was found in the catalogue.** Professional leagues were not reclassified as youth."]
    L += ["", "## Candidate competitions (name-based, UNVERIFIED)", ""]
    if cands:
        L += ["| League | Country | Free plan | Seasons listed | Kind | Classification |", "|---|---|:-:|---|---|---|"]
        for r in cands:
            L.append(f"| {r['name']} (`{r['id']}`) | {r['country_code']} | {'yes' if r['is_free'] else 'no' if r['is_free'] is False else '?'} | {', '.join(r['seasons']) or '—'} | {r['classification']['kind']} | {r['classification']['verification']} |")
    else:
        L.append("_none_")
    tr = [r for r in cat if r["country_code"] == "TR"]
    L += ["", f"Turkey (priority): {len(tr)} catalogue leagues — " + (", ".join(f"{r['name']} [{r['classification']['status']}]" for r in tr) or "none") + ".", ""]
    L += ["## Coverage matrix (measured)", "", "✅ available · 🟡 partial · ❌ unavailable · ⬜ not_measured · 🔒 plan_blocked (provider refused: says nothing about whether data exists) · ➖ not_youth_competition. "
          "Match-level columns come from ONE sampled played match per league-season: evidence of existence, not of full-season completeness. "
          "A lineup counts as verified only when `confirmed` is true; predicted lineups are never treated as squads.", "",
          "| League | Season | Teams | Played | Lineup confirmed | XI | Bench | Match min | Match stats | Shot xG | Team xG | xAG | Adv. metrics | Profile | Birth date | Season totals | Verdict |",
          "|---|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|---|"]
    notes, rows = set(), 0
    for lid, season in q:
        e = state["probe"].get(f"{lid}:{season}")
        if not e:
            continue
        rec = next(r for r in cat if r["id"] == lid)
        c = classify(e)
        ic = lambda f: STATUS_ICON[c[f]["status"]]
        L.append(f"| {rec['name']} | {season} | {ic('teams')} | {ic('finished_matches')} | {ic('lineup_confirmed')} | {ic('lineup_starting_xi')} | {ic('lineup_bench')} | {ic('player_match_minutes')} | "
                 f"{ic('player_match_stats')} | {ic('shots_xg')} | {ic('team_xg')} | {ic('player_xag')} | {ic('advanced_metrics')} | {ic('player_profile')} | {ic('player_birth_date')} | {ic('player_season_totals')} | {verdict(c)} |")
        rows += 1
        for f, v in c.items():
            if v["reason"] and v["status"] in ("unavailable", "plan_blocked", "partial"):
                notes.add(f"- {rec['name']} {season} · {f}: {v['status']} — {v['reason']}")
    if not rows:
        L.append("| _nothing probed yet_ |" + " |" * 16)
    if notes:
        L += ["", "### Reasons", ""] + sorted(notes)
    obs = sorted({k for e in state["probe"].values() for k in (e["steps"].get("players", {}).get("observed_stat_keys") or [])})
    if obs:
        L += ["", "### Observed per-player stat keys (schema names only)", "", "`" + "`, `".join(obs) + "`"]
    L += ["", "<details><summary>Catalogue entries classified not_youth_competition ({} )</summary>".format(len(non)), "",
          ", ".join(f"{r['name']} ({r['country_code']})" for r in non) or "_none_", "", "</details>", "",
          "## Not covered", "", "- Season totals per player (no documented endpoint), birth dates (none documented), multiple sample matches, seasons older than the free plan's window.",
          "- Age restriction of any candidate cannot be verified from the API; a candidate is not a confirmed youth competition."]
    return "\n".join(L) + "\n"


def main(argv: list[str] | None = None, *, transport: Callable[..., Any] = default_transport, sleep: Callable[[float], None] = time.sleep) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("command", choices=["run", "report"])
    ap.add_argument("--state", default="pitchapi_probe/state.json")
    ap.add_argument("--report", default="pitchapi_probe/coverage_matrix.md")
    ap.add_argument("--max-requests", type=int, default=TARGETS["budget_default"])
    ap.add_argument("--min-interval", type=float, default=0.2)
    a = ap.parse_args(argv)
    sp, rp = Path(a.state), Path(a.report)
    state = load_state(sp)
    save = lambda: save_state(sp, state)
    if a.command == "run":
        try:
            client = Client(os.environ.get(KEY_ENV, ""), max_requests=a.max_requests, reserve=TARGETS["reserve_remaining"], min_interval=a.min_interval, transport=transport, sleep=sleep)
        except AuthError:
            print(f"{KEY_ENV} is not set. Nothing was requested.", file=sys.stderr)
            return 2
        stop = ""
        try:
            discover(client, state, save)
            if state["catalogue"] is not None:
                run_probe(client, state, save)
        except QuotaStop as e:
            stop = f"stopped: {e}"
        except AuthError as e:
            stop = f"auth error: {e}"
            print(stop, file=sys.stderr)
        state["runs"].append({"at": now_iso(), "used": client.used, "remaining_reported": client.remaining, "stop": stop or "completed"})
        save()
        print(f"requests used this run: {client.used}; provider-reported remaining: {client.remaining}; {stop or 'completed pass'}")
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(render_report(state), encoding="utf-8")
    print(f"report written: {rp}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
