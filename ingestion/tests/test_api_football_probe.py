"""Offline tests for the API-Football youth probe. Payloads are SYNTHETIC (invented ids/names in the documented JSON shape).
They prove the probe's logic (budget, resume, secrecy, classification); they say NOTHING about what the real provider returns."""
import json
import tempfile
import unittest
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from ingestion.probes import api_football_youth_probe as probe

KEY = "SECRETKEY-123456"
NAME = "Zed Testplayer"


def cov(lineups=True, pstats=True):
    return {"fixtures": {"events": True, "lineups": lineups, "statistics_fixtures": True, "statistics_players": pstats}, "standings": True, "players": True}


def league(i, name, country, years=(2026, 2025), **c):
    return {"league": {"id": i, "name": name, "type": "Cup"}, "country": {"name": country},
            "seasons": [{"year": y, "current": y == years[0], "coverage": cov(**c)} for y in years]}


def team_block(n_players, minutes=True, stats=True):
    return {"players": [{"player": {"id": k, "name": NAME}, "statistics": [{"games": {"minutes": 90 if minutes else None}, "shots": {"total": 1 if stats else None}}]} for k in range(n_players)]}


class FakeApi:
    def __init__(self, *, remaining=None, plan_block_season=None, detail_players=11):
        self.calls, self.remaining, self.plan_block_season, self.detail_players = [], remaining, plan_block_season, detail_players

    def __call__(self, url, headers, timeout=45):
        assert headers["x-apisports-key"] == KEY
        u = urlparse(url)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        self.calls.append((u.path, q))
        body = {"errors": [], "paging": {"current": 1, "total": 3}, "response": []}
        if u.path == "/leagues":
            if q.get("country") == "World":
                body["response"] = [league(1, "UEFA Youth League", "World"), league(2, "UEFA European Under-19 Championship", "World"), league(3, "UEFA Champions League", "World")]
            elif q.get("country") == "Turkey":
                body["response"] = [league(10, "U19 Elit Lig", "Turkey"), league(11, "Super Lig", "Turkey")]
            elif q.get("search") == "U18":
                body["response"] = [league(20, "U18 Premier League", "England", lineups=False)]
        elif self.plan_block_season and q.get("season") == str(self.plan_block_season):
            body["errors"] = {"plan": "Free plans do not have access to this season"}
        elif u.path == "/teams":
            body["response"] = [{"team": {"id": 1}}, {"team": {"id": 2}}]
        elif u.path == "/fixtures" and "id" not in q:
            body["response"] = [{"fixture": {"id": 100 + i, "date": f"2026-0{i + 1}-01", "status": {"short": "FT"}}, "goals": {"home": 1, "away": 0}} for i in range(3)]
        elif u.path == "/players":
            body["response"] = [{"player": {"name": NAME, "birth": {"date": "2008-01-01"}, "nationality": "X"}, "statistics": [{"games": {"appearences": 5, "minutes": 400}}]}]
        elif u.path == "/fixtures":
            t = [{"startXI": [1] * 11, "substitutes": [1] * 7}] * 2
            body["response"] = [{"lineups": t, "players": [team_block(self.detail_players), team_block(self.detail_players)]}]
        headers = {"x-ratelimit-requests-remaining": str(self.remaining)} if self.remaining is not None else {}
        return 200, headers, json.dumps(body).encode()


def run(tmp, api, *extra):
    import os
    os.environ[probe.KEY_ENV] = KEY
    args = ["run", "--state", str(Path(tmp) / "s.json"), "--report", str(Path(tmp) / "r.md"), "--min-interval", "0", *extra]
    return probe.main(args, transport=api, sleep=lambda s: None)


class ProbeTests(unittest.TestCase):
    def test_no_key_means_no_request(self):
        import os
        os.environ.pop(probe.KEY_ENV, None)
        api = FakeApi()
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(probe.main(["run", "--state", f"{d}/s.json", "--report", f"{d}/r.md"], transport=api), 2)
        self.assertEqual(api.calls, [])

    def test_full_flow_never_leaks_key_or_personal_data_and_respects_budget(self):
        api = FakeApi()
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(run(d, api), 0)
            state, report = (Path(d) / "s.json").read_text(), (Path(d) / "r.md").read_text()
        self.assertLessEqual(len(api.calls), 90)
        for text in (state, report):
            self.assertNotIn(KEY, text)
            self.assertNotIn(NAME, text)
            self.assertNotIn("2008-01-01", text)
        self.assertIn("UEFA Youth League", report)
        self.assertIn("do not grant commercial publication rights", report)
        self.assertNotIn("Champions League (3)", report)  # not a youth competition
        self.assertIn("usable", report)

    def test_budget_stops_cleanly_and_resume_never_repeats_a_call(self):
        api1, api2 = FakeApi(), FakeApi()
        with tempfile.TemporaryDirectory() as d:
            run(d, api1, "--max-requests", "12")
            self.assertEqual(len(api1.calls), 12)
            run(d, api2, "--max-requests", "90")
            key = lambda c: (c[0], tuple(sorted(c[1].items())))
            self.assertEqual({key(c) for c in api1.calls} & {key(c) for c in api2.calls}, set())
            runs = json.loads((Path(d) / "s.json").read_text())["runs"]
        self.assertIn("budget", runs[0]["stop"])

    def test_provider_remaining_header_stops_before_quota_is_exhausted(self):
        api = FakeApi(remaining=5)
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
        self.assertEqual(len(api.calls), 1)

    def test_plan_restriction_is_recorded_as_unavailable_with_reason_not_guessed(self):
        api = FakeApi(plan_block_season=2026)
        with tempfile.TemporaryDirectory() as d:
            run(d, api)
            report = (Path(d) / "r.md").read_text()
        self.assertIn("plan: Free plans do not have access", report)
        self.assertIn("plan_blocked", report)
        self.assertNotIn("plan: plan:", report)

    def test_classification(self):
        e = {"steps": {"teams": {"teams": 2}, "fixtures": {"sample_fixture_id": 1},
                       "players": {"sampled": 4, "with_name": 4, "with_birth_date": 2, "with_nationality": 4, "with_appearances": 4, "with_minutes": 0},
                       "detail": {"shape": "ok", "lineups": [{"startxi": 11, "subs": 0}, {"startxi": 11, "subs": 0}], "players": [{"players": 16, "with_minutes": 11, "with_stats": 0}, {"players": 16, "with_minutes": 5, "with_stats": 0}]}}}
        c = probe.classify(e, None)
        self.assertEqual(c["player_profiles"]["status"], "partial")
        self.assertEqual(c["season_appearances"]["status"], "available")
        self.assertEqual(c["season_minutes"]["status"], "unavailable")
        self.assertEqual(c["lineup_startxi"]["status"], "available")
        self.assertEqual(c["matchday_squad"]["status"], "partial")
        self.assertEqual(c["match_minutes"]["status"], "partial")
        self.assertEqual(c["match_player_stats"]["status"], "unavailable")
        self.assertEqual(probe.verdict(c), "partial")
        self.assertEqual(probe.classify({"steps": {}}, None)["teams"]["status"], "not_measured")

    def test_response_without_blocks_is_not_reported_as_unavailable(self):
        e = {"steps": {"fixtures": {"sample_fixture_id": 1}, "detail": probe.summarize_fixture_detail([{"fixture": {"id": 1}}])}}
        self.assertEqual(probe.classify(e, None)["match_minutes"]["status"], "not_measured")

    def test_no_finished_fixture_is_unavailable_with_reason(self):
        e = {"steps": {"fixtures": probe.summarize_fixtures([{"fixture": {"id": 1, "status": {"short": "NS"}}}])}}
        c = probe.classify(e, None)
        self.assertEqual(c["lineup_startxi"], {"status": "unavailable", "reason": "no finished fixture to sample"})

    def test_selection_is_deterministic_and_first_group_wins(self):
        targets = json.loads(probe.TARGETS_PATH.read_text())
        leagues = {}
        for it in (league(1, "UEFA Youth League", "World"), league(2, "UEFA European Under-19 Championship", "World"), league(10, "U19 Elit Lig", "Turkey")):
            r = probe.league_record(it)
            leagues[str(r["id"])] = {**r, "found_by": ["world", "turkey"]}
        sel = probe.select_leagues(leagues, targets)
        self.assertEqual(sel["uefa_youth_league"]["selected"], [1])
        self.assertEqual(sel["international_youth"]["selected"], [2])
        self.assertEqual(sel["turkey_youth"]["selected"], [10])
        self.assertEqual(sel, probe.select_leagues(leagues, targets))


if __name__ == "__main__":
    unittest.main()
