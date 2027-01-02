"""Offline tests for the PitchAPI youth probe. Payloads are SYNTHETIC: invented ids/names in the documented envelope (`data` / `error.code`).
Fields the documentation does not name (bench key, per-player stat keys, profile keys) are ASSUMPTIONS made visible here; the probe records
observed key names so a real run shows the truth. Nothing here proves what the real provider returns."""
import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from ingestion.probes import pitchapi_youth_probe as pp

KEY = "pk_live_SECRETKEY123456"
NAME = "Zed Testplayer"
DOB = "2008-03-03"
PID = "p_AAAAAA"
L1, L2, L3 = "l_YOUTH1", "l_NOTYTH", "l_PAIDUU"


def line(minutes=90, stats=True):
    return {"player_id": PID, "name": NAME, "top_stats": [{"key": "minutes_played", "type": "integer", "value": minutes}, {"key": "goals", "type": "integer", "value": 0}],
            "attack": [{"key": "shots_total", "type": "integer", "value": 2 if stats else None}], "defense": [], "duels": []}


def lineup(confirmed=True, n=11):
    return {"confirmed": confirmed, "formation": "4-4-2", "starters": [{"name": NAME}] * n, "bench": [{"name": NAME}] * 7}


class Fake:
    def __init__(self, **o):
        self.o, self.calls, self.remaining = o, [], None

    def __call__(self, url, headers, timeout=45):
        assert headers["X-API-KEY"] == KEY
        u = urlparse(url)
        path, q = u.path, {k: v[0] for k, v in parse_qs(u.query).items()}
        self.calls.append((path, tuple(sorted(q.items()))))
        hd = {"x-quota-remaining": str(self.remaining)} if self.remaining is not None else {}
        ov = self.o.get(path.split("/v1")[-1]) or self.o.get(path.rsplit("/", 1)[-1])
        if callable(ov):
            return ov(hd)
        ok = lambda data: (200, hd, json.dumps({"data": data}).encode())
        if path.endswith("/v1/leagues"):
            return ok({"leagues": [
                {"id": L1, "name": "MLS Next Pro", "country_code": "US", "is_free": True, "seasons": ["2026", "2025"]},
                {"id": L2, "name": "Super Lig", "country_code": "TR", "is_free": True, "seasons": ["2026/2027", "2025/2026"]},
                {"id": L3, "name": "Premier League U21", "country_code": "GB", "is_free": False, "seasons": ["2026/2027"]}]})
        if path.endswith("/matches") and "/leagues/" in path:
            tag = (q.get("season") or "00")[-2:]  # distinct match ids per season, like a real provider
            return ok({"league": {"id": L1}, "matches": [{"id": f"m_{tag}000{i}", "home_team": {"id": f"t_00000{i}"}, "away_team": {"id": "t_ZZZZZZ"}, "date": f"2026-0{i + 1}-01", "score_home": 1, "score_away": 0, "status": "finished"} for i in range(3)]})
        if path.endswith("/lineups"):
            return ok({"home": lineup(**self.o.get("lineup", {})), "away": lineup(**self.o.get("lineup", {}))})
        if path.endswith("/players") and "/matches/" in path:
            return ok([line(**self.o.get("line", {})) for _ in range(14)])
        if path.endswith("/stats"):
            return ok({"groups": [{"name": "Expected goals", "items": []}]})
        if path.endswith("/shots"):
            return ok({"shots": [{"expected_goals": 0.1}, {"expected_goals": None}]})
        if path.endswith("/advanced/players"):
            return ok({"players": [{"creation": {"xag": 0.2, "xg_chain": 0.3}, "passing": {"key_passes": 2}, "defending": {"ppda": 9}} for _ in range(5)]})
        if "/players/p_" in path:
            return ok({"name": NAME, "position": "CB", "country": "US", "shirt_number": 4, "image_url": "https://img/x.png"})
        return 404, hd, json.dumps({"error": {"code": "RESOURCE_NOT_FOUND", "message": "nope"}}).encode()


def run(tmp, api, *extra):
    os.environ[pp.KEY_ENV] = KEY
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        rc = pp.main(["run", "--state", f"{tmp}/s.json", "--report", f"{tmp}/r.md", "--min-interval", "0", *extra], transport=api, sleep=lambda s: None)
    return rc, out.getvalue() + err.getvalue()


def files(tmp):
    return (Path(tmp) / "s.json").read_text(), (Path(tmp) / "r.md").read_text()


class PitchApiProbeTests(unittest.TestCase):
    def test_missing_key_means_no_request(self):
        os.environ.pop(pp.KEY_ENV, None)
        api = Fake()
        with tempfile.TemporaryDirectory() as d, contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(pp.main(["run", "--state", f"{d}/s.json", "--report", f"{d}/r.md"], transport=api), 2)
        self.assertEqual(api.calls, [])

    def test_key_and_raw_player_data_never_reach_state_report_or_logs(self):
        api = Fake()
        with tempfile.TemporaryDirectory() as d:
            rc, log = run(d, api)
            state, report = files(d)
        self.assertEqual(rc, 0)
        for text in (state, report, log):
            for secret in (KEY, NAME, DOB, PID, "img/x.png", "SECRETKEY"):
                self.assertNotIn(secret, text)
        self.assertIn("minutes_played", report)  # key NAMES are recorded, values are not

    def test_auth_error_stops_and_does_not_echo_provider_text_or_key(self):
        api = Fake(leagues=lambda h: (401, h, json.dumps({"error": {"code": "UNAUTHORIZED", "message": f"bad key {KEY}"}}).encode()))
        with tempfile.TemporaryDirectory() as d:
            rc, log = run(d, api)
            state, report = files(d)
        self.assertEqual(len(api.calls), 1)
        self.assertNotIn(KEY, log + state + report)
        self.assertIn("auth error", log)

    def test_plan_restriction_403_is_plan_blocked_not_unavailable(self):
        api = Fake(matches=lambda h: (403, h, json.dumps({"error": {"code": "PLAN_UPGRADE_REQUIRED", "message": "x"}}).encode()))
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            state, report = files(d)
        self.assertIn("plan_blocked", report)
        self.assertIn("PLAN_UPGRADE_REQUIRED", report)
        self.assertNotIn("| unusable", report)

    def test_catalogue_is_free_false_is_plan_blocked_without_any_request(self):
        api = Fake()
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            _, report = files(d)
        self.assertFalse([c for c in api.calls if L3 in c[0]])
        self.assertIn("CATALOGUE_IS_FREE_FALSE", report)

    def test_subscription_suspended_stops(self):
        api = Fake(matches=lambda h: (403, h, json.dumps({"error": {"code": "SUBSCRIPTION_SUSPENDED", "message": "x"}}).encode()))
        with tempfile.TemporaryDirectory() as d:
            _, log = run(d, api)
        self.assertIn("suspended", log)

    def test_rate_limit_429_waits_retry_after_then_continues(self):
        waits, n = [], {"c": 0}

        def limited(h):
            n["c"] += 1
            return (429, {**h, "retry-after": "7"}, json.dumps({"error": {"code": "RATE_LIMIT_EXCEEDED", "message": "x"}}).encode()) if n["c"] == 1 else (200, h, json.dumps({"data": {"leagues": []}}).encode())

        api = Fake(leagues=limited)
        os.environ[pp.KEY_ENV] = KEY
        with tempfile.TemporaryDirectory() as d, contextlib.redirect_stdout(io.StringIO()):
            pp.main(["run", "--state", f"{d}/s.json", "--report", f"{d}/r.md", "--min-interval", "0"], transport=api, sleep=waits.append)
        self.assertIn(7.0, waits)
        self.assertEqual(n["c"], 2)

    def test_daily_quota_exceeded_stops_cleanly_and_is_saved(self):
        api = Fake(matches=lambda h: (429, h, json.dumps({"error": {"code": "DAILY_QUOTA_EXCEEDED", "message": "x"}}).encode()))
        with tempfile.TemporaryDirectory() as d:
            _, log = run(d, api)
            runs = json.loads(files(d)[0])["runs"]
        self.assertIn("daily quota", log)
        self.assertIn("stopped", runs[0]["stop"])

    def test_5xx_is_retried_with_backoff_then_recorded_not_fatal(self):
        waits = []
        api = Fake(shots=lambda h: (503, h, json.dumps({"error": {"code": "LIVE_UNAVAILABLE", "message": "x"}}).encode()))
        os.environ[pp.KEY_ENV] = KEY
        with tempfile.TemporaryDirectory() as d, contextlib.redirect_stdout(io.StringIO()):
            pp.main(["run", "--state", f"{d}/s.json", "--report", f"{d}/r.md", "--min-interval", "0"], transport=api, sleep=waits.append)
            report = files(d)[1]
        self.assertTrue(any(w in (2.0, 4.0) for w in waits))
        self.assertIn("server: LIVE_UNAVAILABLE", report)

    def test_budget_and_resume_never_repeat_a_finished_request(self):
        a1, a2 = Fake(), Fake()
        with tempfile.TemporaryDirectory() as d:
            run(d, a1, "--max-requests", "5")
            self.assertEqual(len(a1.calls), 5)
            run(d, a2, "--max-requests", "300")
            repeated = set(a1.calls) & set(a2.calls)
        # Deliberate, documented exception: the player id is never stored (youth privacy), so an interrupted
        # players->profile pair fetches that ONE player-lines request again. Nothing else may repeat.
        self.assertTrue(all(c[0].endswith("/players") for c in repeated), repeated)
        self.assertLessEqual(len(repeated), 1)

    def test_provider_quota_header_reserve_stops_the_run(self):
        api = Fake()
        api.remaining = 100
        with tempfile.TemporaryDirectory() as d:
            _, log = run(d, api)
        self.assertEqual(len(api.calls), 1)
        self.assertIn("requests left", log)

    def test_no_youth_competition_is_reported_plainly(self):
        api = Fake(leagues=lambda h: (200, h, json.dumps({"data": {"leagues": [{"id": L2, "name": "Super Lig", "country_code": "TR", "is_free": True, "seasons": ["2026/2027"]}]}}).encode()))
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            state, report = files(d)
        self.assertIn("No youth, academy, reserve or age-group competition was found", report)
        self.assertIn("not_youth_competition", report)
        self.assertEqual(len(api.calls), 1)  # nothing to probe: no wasted requests

    def test_professional_leagues_are_never_reclassified_as_youth(self):
        self.assertEqual(pp.classify_competition("Super Lig")["status"], "not_youth_competition")
        self.assertEqual(pp.classify_competition("Premier League")["status"], "not_youth_competition")
        self.assertEqual(pp.classify_competition("MLS Next Pro")["kind"], "reserve_or_development")
        self.assertEqual(pp.classify_competition("Liga U19 Elit")["kind"], "age_group")
        self.assertEqual(pp.classify_competition("Bundesliga U21")["kind"], "age_group")
        self.assertIn("unverified", pp.classify_competition("Youth Cup")["verification"])
        self.assertEqual(pp.classify_competition("Serie A U-2")["status"], "not_youth_competition")

    def test_rights_flags_stay_unverified(self):
        api = Fake()
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            state, report = files(d)
        self.assertEqual(json.loads(state)["third_party_rights_status"], "unverified")
        self.assertIn("third_party_rights_status: unverified", report)
        self.assertIn("NO licence to the underlying", report)

    def test_predicted_lineup_is_not_counted_as_a_verified_squad(self):
        e = {"steps": {"league_matches": {"teams": 2, "matches_played": 3, "sample_match_id": "m_000001"},
                       "lineups": pp.summarize_lineups({"home": lineup(confirmed=False), "away": lineup(confirmed=False)})}}
        c = pp.classify(e)
        self.assertEqual(c["lineup_confirmed"]["status"], "unavailable")
        self.assertIn("NOT a verified squad", c["lineup_confirmed"]["reason"])
        self.assertEqual(c["lineup_starting_xi"]["status"], "available")

    def test_missing_data_is_unavailable_or_partial_never_filled(self):
        e = {"steps": {"league_matches": {"teams": 2, "matches_played": 3, "sample_match_id": "m_000001"},
                       "players": pp.summarize_players([line(90), line(None), line(90, stats=False)]),
                       "profile": pp.summarize_profile({"name": "x"})}}
        c = pp.classify(e)
        self.assertEqual(c["player_match_minutes"]["status"], "partial")
        self.assertEqual(c["player_match_stats"]["status"], "partial")
        self.assertEqual(c["player_profile"]["status"], "partial")
        self.assertEqual(c["player_birth_date"]["status"], "unavailable")
        self.assertEqual(c["player_season_totals"]["status"], "unavailable")
        self.assertEqual(c["lineup_confirmed"]["status"], "not_measured")

    def test_report_names_all_six_statuses(self):
        api = Fake()
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            _, report = files(d)
        for word in ("available", "partial", "unavailable", "not_measured", "plan_blocked", "not_youth_competition"):
            self.assertIn(word, report)
        self.assertIn("ONE sampled played match", report)

    def test_player_id_is_never_persisted_even_when_interrupted(self):
        api = Fake()
        with tempfile.TemporaryDirectory() as d:
            run(d, api, "--max-requests", "7")  # stops before the profile step
            self.assertNotIn(PID, files(d)[0])
            run(d, Fake())
            self.assertNotIn(PID, files(d)[0])
            self.assertIn("player_profile", files(d)[1])


if __name__ == "__main__":
    unittest.main()
