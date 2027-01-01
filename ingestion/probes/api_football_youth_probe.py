"""API-Football youth-coverage probe (measurement only).

Measures, per league and season, which youth-football data the provider actually returns, and writes a coverage matrix.
It NEVER writes to Supabase, never publishes players or reports, and shares no code path with the StatsBomb adapter.

Safety properties (each is covered by tests in ingestion/tests/test_api_football_probe.py):
- The API key is read ONLY from the environment variable API_FOOTBALL_KEY; it is never written to a file or a log.
- Hard request budget (default 90 of the 100/day free quota) plus the provider's own "remaining" header; the run stops, saves and resumes next day.
- Resumable: every finished step is stored in the state file and never requested again.
- The state file stores COUNTS and FLAGS only: no player names, birth dates or raw provider payloads (youth personal data stays out of the repo/artifacts).
- Missing data is recorded as unavailable/partial with a reason; nothing is estimated.

The provider's terms do not grant commercial publication rights. The report states this explicitly.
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
from typing import Any, Callable
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

BASE_URL = "https://v3.football.api-sports.io"
KEY_ENV = "API_FOOTBALL_KEY"
FINISHED = {"FT", "AET", "PEN"}
TARGETS_PATH = Path(__file__).with_name("api_football_targets.json")
STATUS_ICON = {"available": "✅", "partial": "🟡", "unavailable": "❌", "not_measured": "⬜"}
TERMS_FLAG = ("API-Football's terms do not grant commercial publication rights for the data (the operator says it licenses neither the use nor the "
              "publication of competition data; the user must obtain any needed permission). Nothing from this probe may be published on Vel Scout "
              "or used commercially until that is resolved in writing.")


class QuotaStop(Exception):
    """Stop the run cleanly: own budget, provider daily limit or repeated rate limiting."""


class AuthError(Exception):
    """The provider rejected the key (missing/invalid). Nothing else is attempted."""


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def default_transport(url: str, headers: dict[str, str], timeout: float = 45.0) -> tuple[int, dict[str, str], bytes]:
    try:
        with urlopen(Request(url, headers=headers), timeout=timeout) as r:
            return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read()
    except HTTPError as e:
        return e.code, {k.lower(): v for k, v in (e.headers or {}).items()}, e.read() or b""
    except (URLError, TimeoutError, OSError) as e:
        return 0, {}, str(type(e).__name__).encode()


class Client:
    """Budget-aware API client. `transport` and `sleep` are injectable so tests never touch the network."""

    def __init__(self, key: str, *, max_requests: int = 90, reserve: int = 5, min_interval: float = 6.5,
                 transport: Callable[..., Any] = default_transport, sleep: Callable[[float], None] = time.sleep):
        if not key:
            raise AuthError(f"{KEY_ENV} is not set")
        self._key, self.max_requests, self.reserve, self.min_interval = key, max_requests, reserve, min_interval
        self._transport, self._sleep = transport, sleep
        self.used = 0
        self.remaining: int | None = None
        self.limit: int | None = None
        self._last = 0.0

    def _redact(self, text: str) -> str:
        return text.replace(self._key, "***") if self._key else text

    def get(self, endpoint: str, params: dict[str, Any]) -> dict[str, Any]:
        """Returns {ok, response, paging, error_kind, error}. error_kind: None|'plan'|'api'|'network'."""
        for attempt in range(2):
            if self.used >= self.max_requests:
                raise QuotaStop(f"own request budget reached ({self.used}/{self.max_requests})")
            if self.remaining is not None and self.remaining <= self.reserve:
                raise QuotaStop(f"provider reports {self.remaining} requests left today (reserve {self.reserve})")
            wait = self.min_interval - (time.monotonic() - self._last)
            if self._last and wait > 0:
                self._sleep(wait)
            url = f"{BASE_URL}{endpoint}?{urlencode(sorted(params.items()))}"
            self.used += 1
            self._last = time.monotonic()
            status, headers, body = self._transport(url, {"x-apisports-key": self._key, "Accept": "application/json"})
            rem, lim = headers.get("x-ratelimit-requests-remaining"), headers.get("x-ratelimit-requests-limit")
            if rem is not None and rem.isdigit():
                self.remaining = int(rem)
            if lim is not None and lim.isdigit():
                self.limit = int(lim)
            if status in (401, 403):
                raise AuthError(f"provider rejected the request (HTTP {status})")
            if status == 429 or headers.get("x-ratelimit-remaining") == "0":
                if status == 429:
                    if attempt == 0:
                        self._sleep(61)  # per-minute limit: back off once, never hammer
                        continue
                    raise QuotaStop("rate limited twice (HTTP 429)")
                self._sleep(61)  # per-minute window exhausted: wait before the next call
            if status == 0 or status >= 500:
                return {"ok": False, "response": [], "paging": {}, "error_kind": "network", "error": f"HTTP {status}"}
            try:
                data = json.loads(body.decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                return {"ok": False, "response": [], "paging": {}, "error_kind": "api", "error": f"unreadable response (HTTP {status})"}
            errors = data.get("errors") or {}
            if errors:
                kind, message = classify_errors(errors)
                message = self._redact(message)
                if kind == "token":
                    raise AuthError(message)
                if kind == "requests":
                    raise QuotaStop(message)
                if kind == "rate":
                    if attempt == 0:
                        self._sleep(61)
                        continue
                    raise QuotaStop(message)
                return {"ok": False, "response": [], "paging": data.get("paging") or {}, "error_kind": kind, "error": message}
            return {"ok": True, "response": data.get("response") or [], "paging": data.get("paging") or {}, "error_kind": None, "error": ""}
        raise QuotaStop("rate limited")  # pragma: no cover


def classify_errors(errors: Any) -> tuple[str, str]:
    if isinstance(errors, dict):
        for k, kind in (("token", "token"), ("requests", "requests"), ("rateLimit", "rate"), ("plan", "plan")):
            if k in errors:
                return kind, f"{k}: {errors[k]}"
        return "api", "; ".join(f"{k}: {v}" for k, v in errors.items())
    return "api", "; ".join(str(e) for e in errors) if isinstance(errors, list) else str(errors)


# ------------------------------------------------------------------ pure summarisers (no personal data leaves these functions)
def flatten_coverage(cov: Any) -> dict[str, bool]:
    cov = cov if isinstance(cov, dict) else {}
    fx = cov.get("fixtures") if isinstance(cov.get("fixtures"), dict) else {}
    return {"fixtures_events": bool(fx.get("events")), "fixtures_lineups": bool(fx.get("lineups")),
            "fixtures_team_stats": bool(fx.get("statistics_fixtures")), "fixtures_player_stats": bool(fx.get("statistics_players")),
            "players": bool(cov.get("players")), "standings": bool(cov.get("standings"))}


def league_record(item: dict[str, Any]) -> dict[str, Any] | None:
    lg, country = item.get("league") or {}, item.get("country") or {}
    if lg.get("id") is None or not lg.get("name"):
        return None
    seasons = []
    for s in item.get("seasons") or []:
        if isinstance(s.get("year"), int):
            seasons.append({"year": s["year"], "current": bool(s.get("current")), "coverage": flatten_coverage(s.get("coverage"))})
    seasons.sort(key=lambda s: -s["year"])
    return {"id": lg["id"], "name": lg["name"], "type": lg.get("type"), "country": country.get("name"), "seasons": seasons}


def declared_score(rec: dict[str, Any]) -> int:
    cov = rec["seasons"][0]["coverage"] if rec["seasons"] else {}
    return sum(1 for k in ("fixtures_lineups", "fixtures_player_stats", "fixtures_team_stats", "players") if cov.get(k))


def select_leagues(leagues: dict[str, dict[str, Any]], targets: dict[str, Any]) -> dict[str, Any]:
    """Deterministic: a league goes to the first group (in file order) whose name/country rules match; groups rank by declared coverage."""
    youth = re.compile(targets["youth_regex"], re.I)
    taken: set[int] = set()
    out: dict[str, Any] = {}
    for g in targets["groups"]:
        rx = re.compile(g["name_regex"], re.I) if g.get("name_regex") else youth
        cands = [r for r in leagues.values() if r["id"] not in taken and r.get("country") in g["countries"] and rx.search(r["name"])
                 and any(q in r["found_by"] for q in g["queries"])]
        cands.sort(key=lambda r: (-declared_score(r), -(r["seasons"][0]["year"] if r["seasons"] else 0), r["id"]))
        chosen = cands[: g["max_leagues"]]
        taken.update(r["id"] for r in chosen)
        out[g["id"]] = {"label": g["label"], "candidates": len(cands), "selected": [r["id"] for r in chosen]}
    return out


def summarize_fixtures(resp: list[dict[str, Any]]) -> dict[str, Any]:
    fx = [r for r in resp if isinstance(r, dict) and isinstance(r.get("fixture"), dict)]
    fin = sorted((r for r in fx if (r["fixture"].get("status") or {}).get("short") in FINISHED), key=lambda r: (r["fixture"].get("date") or "", r["fixture"].get("id") or 0))
    sample = fin[len(fin) // 2]["fixture"].get("id") if fin else None
    return {"total": len(fx), "finished": len(fin), "finished_with_score": sum(1 for r in fin if (r.get("goals") or {}).get("home") is not None),
            "sample_fixture_id": sample}


def summarize_teams(resp: list[dict[str, Any]]) -> dict[str, Any]:
    return {"teams": sum(1 for r in resp if isinstance(r.get("team"), dict) and r["team"].get("id") is not None)}


def summarize_players(resp: list[dict[str, Any]], paging: dict[str, Any]) -> dict[str, Any]:
    n = with_name = with_birth = with_nat = with_app = with_min = 0
    for r in resp:
        p = r.get("player") or {}
        n += 1
        with_name += bool(p.get("name"))
        with_birth += bool((p.get("birth") or {}).get("date"))
        with_nat += bool(p.get("nationality"))
        games = ((r.get("statistics") or [{}])[0] or {}).get("games") or {}
        with_app += games.get("appearences") is not None  # the provider's own spelling
        with_min += games.get("minutes") is not None
    return {"sampled": n, "pages_total": paging.get("total"), "with_name": with_name, "with_birth_date": with_birth, "with_nationality": with_nat,
            "with_appearances": with_app, "with_minutes": with_min}


def summarize_fixture_detail(resp: list[dict[str, Any]]) -> dict[str, Any]:
    if not resp:
        return {"shape": "empty"}
    fx = resp[0]
    if "lineups" not in fx and "players" not in fx:
        return {"shape": "blocks_absent"}  # not "unavailable": the response simply did not contain the blocks
    teams_l = []
    for t in fx.get("lineups") or []:
        teams_l.append({"startxi": len(t.get("startXI") or []), "subs": len(t.get("substitutes") or [])})
    teams_p = []
    for t in fx.get("players") or []:
        ps = t.get("players") or []
        mins = stats = 0
        for p in ps:
            st = ((p.get("statistics") or [{}])[0]) or {}
            mins += (st.get("games") or {}).get("minutes") is not None
            stats += any(v is not None for sec, d in st.items() if sec != "games" and isinstance(d, dict) for v in d.values())
        teams_p.append({"players": len(ps), "with_minutes": mins, "with_stats": stats})
    return {"shape": "ok", "lineups": teams_l, "players": teams_p}


# ------------------------------------------------------------------ classification
def _share(count: int, n: int) -> str:
    return "unavailable" if n == 0 or count == 0 else "available" if count == n else "partial"


def classify(entry: dict[str, Any], season_cov: dict[str, bool] | None) -> dict[str, dict[str, str]]:
    """Returns {field: {status, reason}}. Unprobed steps are 'not_measured'; a step that was probed and returned nothing is 'unavailable' + reason."""
    steps = entry.get("steps", {})
    out: dict[str, dict[str, str]] = {}

    def nm(f, why="not probed yet"):
        out[f] = {"status": "not_measured", "reason": why}

    def put(f, status, why=""):
        out[f] = {"status": status, "reason": why}

    out["league_season_id"] = {"status": "available", "reason": ""}
    def step(name):
        return steps.get(name)

    t = step("teams")
    if not t:
        nm("teams")
    elif t.get("error"):
        put("teams", "unavailable", t["error"])
    else:
        put("teams", "available" if t["teams"] > 0 else "unavailable", "" if t["teams"] > 0 else "no teams returned")

    pl = step("players")
    fields = ("player_profiles", "season_appearances", "season_minutes")
    if not pl:
        for f in fields:
            nm(f)
    elif pl.get("error"):
        for f in fields:
            put(f, "unavailable", pl["error"])
    else:
        n = pl["sampled"]
        whole = min(pl["with_name"], pl["with_birth_date"], pl["with_nationality"])
        put("player_profiles", _share(whole, n), "no players returned" if n == 0 else "name + birth date + nationality on a first-page sample")
        put("season_appearances", _share(pl["with_appearances"], n), "" if n else "no players returned")
        put("season_minutes", _share(pl["with_minutes"], n), "" if n else "no players returned")

    fx, d = step("fixtures"), step("detail")
    dfields = ("lineup_startxi", "matchday_squad", "match_minutes", "match_player_stats")
    if not fx:
        for f in dfields:
            nm(f)
    elif fx.get("error"):
        for f in dfields:
            put(f, "unavailable", fx["error"])
    elif fx.get("sample_fixture_id") is None:
        for f in dfields:
            put(f, "unavailable", "no finished fixture to sample")
    elif not d:
        for f in dfields:
            nm(f, "sample fixture not fetched yet")
    elif d.get("error"):
        for f in dfields:
            put(f, "unavailable", d["error"])
    elif d.get("shape") == "blocks_absent":
        for f in dfields:
            nm(f, "provider response had no lineups/players blocks (shape differs from documentation; verify manually)")
    elif d.get("shape") == "empty":
        for f in dfields:
            put(f, "unavailable", "sample fixture returned nothing")
    else:
        L, P = d.get("lineups", []), d.get("players", [])
        full = [t for t in L if t["startxi"] == 11]
        put("lineup_startxi", "unavailable" if not any(t["startxi"] for t in L) else "available" if len(full) == 2 and len(L) == 2 else "partial",
            "no lineups in the sample fixture" if not any(t["startxi"] for t in L) else "sample fixture only")
        squad_ok = [t for t in L if t["startxi"] == 11 and t["subs"] > 0]
        put("matchday_squad", "unavailable" if not any(t["startxi"] + t["subs"] for t in L) else "available" if len(squad_ok) == 2 and len(L) == 2 else "partial", "starters + substitutes, sample fixture only")
        tm = [t for t in P if t["with_minutes"] >= 11]
        put("match_minutes", "unavailable" if not any(t["with_minutes"] for t in P) else "available" if len(tm) == 2 and len(P) == 2 else "partial",
            "no per-match player block" if not P else "sample fixture only")
        ts = [t for t in P if t["with_stats"] >= 11]
        put("match_player_stats", "unavailable" if not any(t["with_stats"] for t in P) else "available" if len(ts) == 2 and len(P) == 2 else "partial",
            "no per-match player statistics" if not any(t["with_stats"] for t in P) else "sample fixture only")
    return out


def verdict(c: dict[str, dict[str, str]]) -> str:
    core = [c[f]["status"] for f in ("player_profiles", "season_minutes", "match_minutes", "match_player_stats")]
    if all(s == "not_measured" for s in core):
        return "not_measured"
    if all(c[f]["reason"].startswith("plan:") for f in ("player_profiles", "season_minutes", "match_minutes", "match_player_stats")):
        return "plan_blocked"  # the provider refused this season for the current plan: the data was NOT judged absent
    if all(s == "available" for s in core):
        return "usable"
    return "partial" if any(s in ("available", "partial") for s in core) else "unusable"


# ------------------------------------------------------------------ state
def new_state() -> dict[str, Any]:
    return {"version": 1, "created": now_iso(), "updated": now_iso(), "runs": [], "queries_done": {}, "leagues": {}, "selection": None, "probe": {},
            "commercial_publication_rights": "not_granted_by_provider_terms"}


def load_state(path: Path) -> dict[str, Any]:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return new_state()


def save_state(path: Path, state: dict[str, Any]) -> None:
    state["updated"] = now_iso()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False, indent=1, sort_keys=True), encoding="utf-8")
    tmp.replace(path)


# ------------------------------------------------------------------ phases
def discover(client: Client, state: dict[str, Any], targets: dict[str, Any], save: Callable[[], None]) -> None:
    needed = sorted({q for g in targets["groups"] for q in g["queries"]})
    for qid in needed:
        if qid in state["queries_done"]:
            continue
        res = client.get("/leagues", targets["queries"][qid]["params"])
        if not res["ok"]:
            state["queries_done"][qid] = {"error": res["error"], "at": now_iso()}
            save()
            continue
        count = 0
        for item in res["response"]:
            rec = league_record(item)
            if not rec:
                continue
            count += 1
            cur = state["leagues"].setdefault(str(rec["id"]), {**rec, "found_by": []})
            cur.update({k: rec[k] for k in ("name", "type", "country", "seasons")})
            if qid not in cur["found_by"]:
                cur["found_by"].append(qid)
        state["queries_done"][qid] = {"leagues_returned": count, "at": now_iso()}
        save()
    if state["selection"] is None and all(q in state["queries_done"] and "error" not in state["queries_done"][q] for q in needed):
        state["selection"] = select_leagues({k: v for k, v in state["leagues"].items()}, targets)  # frozen: later runs never reshuffle
        save()


def probe_queue(state: dict[str, Any], targets: dict[str, Any]) -> list[tuple[int, int]]:
    """Breadth first: every selected league's newest season before any league's second season."""
    if not state.get("selection"):
        return []
    ids = [i for g in state["selection"].values() for i in g["selected"]]
    queue = []
    for rank in range(targets["seasons_per_league"]):
        for i in ids:
            seasons = state["leagues"][str(i)]["seasons"]
            if rank < len(seasons):
                queue.append((i, seasons[rank]["year"]))
    return queue


def probe_one(client: Client, state: dict[str, Any], league: int, season: int, save: Callable[[], None]) -> None:
    key = f"{league}:{season}"
    entry = state["probe"].setdefault(key, {"league": league, "season": season, "steps": {}})
    steps = entry["steps"]
    base = {"league": league, "season": season}

    def run(name, endpoint, params, summarise):
        if name in steps:
            return
        res = client.get(endpoint, params)
        steps[name] = summarise(res) if res["ok"] else {"error": res["error"] if res["error_kind"] != "network" else f"network: {res['error']}"}
        steps[name]["at"] = now_iso()
        save()

    run("teams", "/teams", base, lambda r: summarize_teams(r["response"]))
    run("fixtures", "/fixtures", base, lambda r: summarize_fixtures(r["response"]))
    run("players", "/players", {**base, "page": 1}, lambda r: summarize_players(r["response"], r["paging"]))
    fx = steps.get("fixtures", {})
    if fx.get("sample_fixture_id") is not None:
        run("detail", "/fixtures", {"id": fx["sample_fixture_id"]}, lambda r: summarize_fixture_detail(r["response"]))
    entry["done"] = all(s in steps for s in ("teams", "fixtures", "players")) and ("detail" in steps or fx.get("sample_fixture_id") is None or "error" in fx)
    save()


def run_probe(client: Client, state: dict[str, Any], targets: dict[str, Any], save: Callable[[], None]) -> None:
    for league, season in probe_queue(state, targets):
        if state["probe"].get(f"{league}:{season}", {}).get("done"):
            continue
        probe_one(client, state, league, season, save)


# ------------------------------------------------------------------ report
def render_report(state: dict[str, Any], targets: dict[str, Any]) -> str:
    L = ["# API-Football Youth Coverage Probe", "", f"_Generated {now_iso()} · measurement only, nothing written to Supabase, no player/report published._", "",
         f"> **Commercial-use flag:** {TERMS_FLAG}", ""]
    sel = state.get("selection")
    done_q = state["queries_done"]
    if not sel:
        L += ["## Status", "", f"Discovery not finished ({len(done_q)} of the needed queries done). Run the probe again; it resumes where it stopped.", ""]
        return "\n".join(L)
    queue = probe_queue(state, targets)
    probed = [(l, s) for l, s in queue if state["probe"].get(f"{l}:{s}", {}).get("done")]
    L += ["## Summary", "", f"- League/season pairs planned: {len(queue)}; fully probed: {len(probed)}; remaining: {len(queue) - len(probed)} (each needs up to 4 requests; free quota is 100/day).",
          f"- Requests used across runs: {sum(r.get('used', 0) for r in state['runs'])}.", ""]
    L += ["| Group | Candidates found | Selected | Probed pairs | Usable | Partial | Unusable | Blocked by plan |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
    rows: list[tuple[str, dict[str, Any], int, dict[str, Any]]] = []
    for gid, g in sel.items():
        tally = {"usable": 0, "partial": 0, "unusable": 0, "plan_blocked": 0}
        n = 0
        for lid in g["selected"]:
            lg = state["leagues"][str(lid)]
            for s in lg["seasons"][: targets["seasons_per_league"]]:
                e = state["probe"].get(f"{lid}:{s['year']}")
                if not e:
                    continue
                cov = classify(e, s["coverage"])
                v = verdict(cov)
                n += v != "not_measured"
                if v in tally:
                    tally[v] += 1
                rows.append((g["label"], lg, s["year"], cov))
        L.append(f"| {g['label']} | {g['candidates']} | {len(g['selected'])} | {n} | {tally['usable']} | {tally['partial']} | {tally['unusable']} | {tally['plan_blocked']} |")
    L += ["", "## Coverage matrix (measured)", "", "✅ available · 🟡 partial · ❌ unavailable · ⬜ not measured. Verdict `plan_blocked` = the provider refused that season for the current plan; it does NOT mean the data does not exist. Match-level columns come from ONE sampled finished fixture per league-season (existence evidence, not full-season completeness).", "",
          "| Group | League (id) | Country | Season | Teams | Profiles | Season apps | Season min | Start XI | Squad | Match min | Match stats | Verdict |", "|---|---|---|---:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|---|"]
    notes = []
    for label, lg, year, cov in rows:
        ic = lambda f: STATUS_ICON[cov[f]["status"]]
        L.append(f"| {label} | {lg['name']} ({lg['id']}) | {lg['country']} | {year} | {ic('teams')} | {ic('player_profiles')} | {ic('season_appearances')} | {ic('season_minutes')} | "
                 f"{ic('lineup_startxi')} | {ic('matchday_squad')} | {ic('match_minutes')} | {ic('match_player_stats')} | {verdict(cov)} |")
        grouped: dict[tuple[str, str], list[str]] = {}
        for f, v in cov.items():
            if v["status"] in ("unavailable", "not_measured") and v["reason"] and v["reason"] != "not probed yet":
                grouped.setdefault((v["status"], v["reason"]), []).append(f)
        for (st, why), fs in grouped.items():
            notes.append(f"- {lg['name']} {year} — {st}: {why} ({', '.join(fs)})")
    if not rows:
        L.append("| _no league-season probed yet_ | | | | | | | | | | | | |")
    if notes:
        L += ["", "### Reasons", ""] + sorted(set(notes))
    L += ["", "## Provider-declared coverage (from /leagues, not measured)", "",
          "| League (id) | Country | Season | Lineups | Player stats | Team stats | Players |", "|---|---|---:|:-:|:-:|:-:|:-:|"]
    yes = lambda b: "✔" if b else "✘"
    for g in sel.values():
        for lid in g["selected"]:
            lg = state["leagues"][str(lid)]
            for s in lg["seasons"][:6]:
                c = s["coverage"]
                L.append(f"| {lg['name']} ({lg['id']}) | {lg['country']} | {s['year']} | {yes(c['fixtures_lineups'])} | {yes(c['fixtures_player_stats'])} | {yes(c['fixtures_team_stats'])} | {yes(c['players'])} |")
    L += ["", "The provider warns that a declared flag does not guarantee data for every fixture; use the measured matrix above.", "",
          "## Not covered by this probe", "", "- Squad lists per team (`/players/squads`), per-player match history across all fixtures, multiple sample fixtures per season.",
          "- Free plan: limited seasons and only the first 3 pages of `/players`; a paid plan may show more. Restrictions appear above as `plan: …` reasons.",
          "- Licensing: see the commercial-use flag at the top. Counts only are stored; no player names or birth dates are kept."]
    return "\n".join(L) + "\n"


def main(argv: list[str] | None = None, *, transport: Callable[..., Any] = default_transport, sleep: Callable[[float], None] = time.sleep) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("command", choices=["run", "report", "plan"])
    ap.add_argument("--state", default="api_football_probe/state.json")
    ap.add_argument("--report", default="api_football_probe/coverage_matrix.md")
    ap.add_argument("--max-requests", type=int, default=90)
    ap.add_argument("--phase", choices=["discover", "probe", "all"], default="all")
    ap.add_argument("--min-interval", type=float, default=6.5)
    a = ap.parse_args(argv)
    targets = json.loads(TARGETS_PATH.read_text(encoding="utf-8"))
    sp, rp = Path(a.state), Path(a.report)
    state = load_state(sp)
    save = lambda: save_state(sp, state)
    if a.command == "plan":
        pending = [q for q in sorted({q for g in targets["groups"] for q in g["queries"]}) if q not in state["queries_done"]]
        queue = [(l, s) for l, s in probe_queue(state, targets) if not state["probe"].get(f"{l}:{s}", {}).get("done")]
        print(f"discovery queries pending: {len(pending)}; league-seasons pending: {len(queue)} (<=4 requests each, budget {a.max_requests}/run)")
        return 0
    if a.command == "run":
        try:
            client = Client(os.environ.get(KEY_ENV, ""), max_requests=a.max_requests, min_interval=a.min_interval, transport=transport, sleep=sleep)
        except AuthError:
            print(f"{KEY_ENV} is not set. Nothing was requested.", file=sys.stderr)
            return 2
        stop = ""
        try:
            if a.phase in ("discover", "all"):
                discover(client, state, targets, save)
            if a.phase in ("probe", "all"):
                run_probe(client, state, targets, save)
        except QuotaStop as e:
            stop = f"stopped: {e}"
        except AuthError as e:
            stop = f"auth error: {e}"
            print(stop, file=sys.stderr)
        state["runs"].append({"at": now_iso(), "used": client.used, "remaining_reported": client.remaining, "stop": stop or "completed"})
        save()
        print(f"requests used this run: {client.used}; provider-reported remaining: {client.remaining}; {stop or 'completed pass'}")
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(render_report(state, targets), encoding="utf-8")
    print(f"report written: {rp}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
