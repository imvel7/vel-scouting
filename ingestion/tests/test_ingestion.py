"""Unit tests. Fixtures are SYNTHETIC (invented names/ids in the provider's JSON shape); they are not real match data
and do not prove the live download works (that is checked by the CI workflow against the real public files)."""
import json
import unittest
from urllib.error import HTTPError, URLError

from ingestion.adapters import statsbomb_open_data as sb
from ingestion.core import BatchError, SourceUnavailable, empty_batch, fetch_bytes, validate_batch

COMPETITION = {"competition_id": 1, "season_id": 2, "competition_name": "ZZ Cup", "country_name": "ZZland",
               "competition_gender": "female", "competition_youth": False, "competition_international": True,
               "season_name": "ZZ 2026"}
MATCH = {"match_id": 10, "match_date": "2026-01-02", "kick_off": "20:00:00.000", "match_status": "available",
         "home_team": {"home_team_id": 100, "home_team_name": "Alpha", "country": {"name": "ZZland"}},
         "away_team": {"away_team_id": 200, "away_team_name": "Beta", "country": {"name": "YYland"}},
         "home_score": 1, "away_score": 1}
LINEUPS = [
    {"team_id": 100, "team_name": "Alpha", "lineup": [
        {"player_id": 1, "player_name": "Ada Zed", "jersey_number": 9, "country": {"name": "ZZland"}, "positions": [{"position": "Striker"}]},
        {"player_id": 2, "player_name": "Bea Zed", "jersey_number": 12, "positions": []}]},
    {"team_id": 200, "team_name": "Beta", "lineup": [
        {"player_id": 3, "player_name": "Cy Yed", "jersey_number": 4, "positions": [{"position": "Center Back"}]},
        {"player_id": 4, "player_name": "Di Yed", "jersey_number": 5, "positions": [{"position": "Center Back"}]}]},
]
EVENTS = [
    {"id": "s1", "type": {"name": "Starting XI"}, "period": 1, "team": {"id": 100}, "tactics": {"lineup": [{"player": {"id": 1}}]}},
    {"id": "s2", "type": {"name": "Starting XI"}, "period": 1, "team": {"id": 200}, "tactics": {"lineup": [{"player": {"id": 3}}, {"player": {"id": 4}}]}},
    {"id": "e1", "type": {"name": "Shot"}, "period": 1, "minute": 10, "second": 5, "team": {"id": 100, "name": "Alpha"}, "player": {"id": 1, "name": "Ada Zed"}, "shot": {"outcome": {"name": "Goal"}, "type": {"name": "Open Play"}}},
    {"id": "e2", "type": {"name": "Shot"}, "period": 2, "minute": 60, "team": {"id": 100, "name": "Alpha"}, "player": {"id": 1, "name": "Ada Zed"}, "shot": {"outcome": {"name": "Saved"}}},
    {"id": "e3", "type": {"name": "Own Goal Against"}, "period": 2, "minute": 70, "team": {"id": 200, "name": "Beta"}, "player": {"id": 4, "name": "Di Yed"}},
    {"id": "e4", "type": {"name": "Foul Committed"}, "period": 2, "minute": 80, "team": {"id": 200, "name": "Beta"}, "player": {"id": 3, "name": "Cy Yed"}, "foul_committed": {"card": {"name": "Yellow Card"}}},
    {"id": "e5", "type": {"name": "Bad Behaviour"}, "period": 2, "minute": 85, "team": {"id": 200, "name": "Beta"}, "player": {"id": 3, "name": "Cy Yed"}, "bad_behaviour": {"card": {"name": "Second Yellow"}}},
    {"id": "e6", "type": {"name": "Substitution"}, "period": 2, "minute": 75, "team": {"id": 100, "name": "Alpha"}, "player": {"id": 1, "name": "Ada Zed"}, "substitution": {"replacement": {"id": 2, "name": "Bea Zed"}}},
    {"id": "e7", "type": {"name": "Shot"}, "period": 5, "minute": 120, "team": {"id": 100, "name": "Alpha"}, "player": {"id": 1, "name": "Ada Zed"}, "shot": {"outcome": {"name": "Goal"}, "type": {"name": "Penalty"}}},
    {"id": "e8", "type": {"name": "Pass"}, "period": 1, "minute": 3, "team": {"id": 100, "name": "Alpha"}, "player": {"id": 1, "name": "Ada Zed"}},
]


def build():
    return sb.build_batch(COMPETITION, [MATCH], {10: LINEUPS}, {10: EVENTS})


class StatsBombAdapterTests(unittest.TestCase):
    def test_reference_records(self):
        batch = build()
        comp = batch["competitions"][0]
        self.assertEqual((comp["ext_id"], comp["gender"], comp["age_group"], comp["is_international"]), ("1", "female", "senior", True))
        self.assertEqual(batch["seasons"], [{"ext_id": "2", "name": "ZZ 2026"}])
        self.assertEqual({c["ext_id"]: c["club_type"] for c in batch["clubs"]}, {"100": "national_team", "200": "national_team"})
        m = batch["matches"][0]
        self.assertEqual((m["ext_id"], m["home_score"], m["away_score"], m["status"], m["match_date"]), ("10", 1, 1, "completed", "2026-01-02"))

    def test_only_listed_event_types_and_shootout_excluded(self):
        types = [(e["ext_id"], e["event_type"]) for e in build()["events"]]
        self.assertEqual(sorted(types), [("e1", "goal"), ("e3", "own_goal"), ("e4", "yellow_card"), ("e5", "second_yellow_card"), ("e6", "substitution")])

    def test_substitution_links_both_players(self):
        sub = next(e for e in build()["events"] if e["event_type"] == "substitution")
        self.assertEqual((sub["player_ext_id"], sub["related_player_ext_id"], sub["club_ext_id"]), ("1", "2", "100"))

    def test_lineups_starters_from_starting_xi_and_no_invented_minutes(self):
        lineups = {l["player_ext_id"]: l for l in build()["lineups"]}
        self.assertEqual({k: v["is_starter"] for k, v in lineups.items()}, {"1": True, "2": False, "3": True, "4": True})
        self.assertEqual(lineups["1"]["position"], "Striker")
        self.assertIsNone(lineups["2"]["position"])
        self.assertTrue(all("minutes_played" not in l for l in lineups.values()))

    def test_no_statistics_are_derived(self):
        batch = build()
        self.assertEqual((batch["player_stats"], batch["team_stats"]), ([], []))

    def test_unscored_or_unavailable_match_is_scheduled(self):
        match = dict(MATCH, home_score=None, away_score=None)
        self.assertEqual(sb.build_batch(COMPETITION, [match], {}, {})["matches"][0]["status"], "scheduled")

    def test_missing_names_are_skipped_not_invented(self):
        lineup = [{"team_id": 100, "team_name": "Alpha", "lineup": [{"player_id": 9}, {"player_name": "No Id"}]}]
        batch = sb.build_batch(COMPETITION, [MATCH], {10: lineup}, {10: []})
        self.assertEqual((batch["players"], batch["lineups"]), ([], []))

    def test_youth_and_unknown_gender(self):
        comp = dict(COMPETITION, competition_gender=None, competition_youth=True)
        record, _ = sb.competition_records(comp)
        self.assertEqual((record["gender"], record["age_group"]), ("unknown", "youth"))

    def test_batch_validates_and_serialises(self):
        batch = build()
        validate_batch(batch)
        json.dumps(batch)

    def test_fetch_batch_uses_injected_fetcher_and_rejects_unknown_ids(self):
        files = {"competitions.json": [COMPETITION], "matches/1/2.json": [MATCH], "lineups/10.json": LINEUPS, "events/10.json": EVENTS}
        fetch = lambda url: (files[url.split("/data/")[1]], "h")
        batch, hashes = sb.fetch_batch(1, 2, fetch=fetch)
        self.assertEqual(len(batch["matches"]), 1)
        self.assertEqual(set(hashes), set(files))
        with self.assertRaises(ValueError):
            sb.fetch_batch(9, 9, fetch=fetch)
        with self.assertRaises(ValueError):
            sb.fetch_batch(1, 2, match_ids=[999], fetch=fetch)


class FakeResponse:
    def __init__(self, payload): self.payload = payload
    def read(self): return self.payload
    def __enter__(self): return self
    def __exit__(self, *a): return False


class FetchRetryTests(unittest.TestCase):
    def test_retries_transient_errors_then_succeeds(self):
        calls, sleeps = [], []
        def opener(req, timeout):
            calls.append(1)
            if len(calls) == 1: raise HTTPError(req.full_url, 503, "busy", {}, None)
            if len(calls) == 2: raise URLError("reset")
            return FakeResponse(b"ok")
        self.assertEqual(fetch_bytes("https://example.invalid/x", opener=opener, sleep=sleeps.append, backoff=1), b"ok")
        self.assertEqual((len(calls), sleeps), (3, [1, 2]))

    def test_gives_up_after_bounded_attempts(self):
        calls = []
        def opener(req, timeout):
            calls.append(1); raise HTTPError(req.full_url, 500, "x", {}, None)
        with self.assertRaises(SourceUnavailable):
            fetch_bytes("https://example.invalid/x", opener=opener, sleep=lambda s: None, retries=2)
        self.assertEqual(len(calls), 3)

    def test_client_errors_are_not_retried(self):
        calls = []
        def opener(req, timeout):
            calls.append(1); raise HTTPError(req.full_url, 404, "nf", {}, None)
        with self.assertRaises(SourceUnavailable):
            fetch_bytes("https://example.invalid/x", opener=opener, sleep=lambda s: None)
        self.assertEqual(len(calls), 1)

    def test_plain_http_is_refused(self):
        with self.assertRaises(SourceUnavailable):
            fetch_bytes("http://example.invalid/x", opener=lambda *a, **k: FakeResponse(b""))


class BatchValidationTests(unittest.TestCase):
    def test_rejects_malformed_batches(self):
        for bad in ([], {"nonsense": []}, {"players": {}}, {"players": ["x"]}):
            with self.assertRaises(BatchError):
                validate_batch(bad)
        validate_batch(empty_batch())


if __name__ == "__main__":
    unittest.main()
