"""Adapter for the official StatsBomb Open Data repository (https://github.com/hudl/open-data).

Licence boundary: StatsBomb describes the release as intended for research and requires attribution; Vel Scout has no
commercial licence for it. This adapter only reads public files and produces a staff-only batch; nothing is made public.

It maps only what the files state: competitions, seasons, teams, players, matches with the listed score, lineups,
goals, cards and substitutions. It does NOT count events into statistics, does not compute minutes, and does not
guess time zones (only the match date is used)."""
from __future__ import annotations

from typing import Any, Callable

from ..core import empty_batch, fetch_json

SOURCE_KEY = "statsbomb_open_data"
BASE_URL = "https://raw.githubusercontent.com/hudl/open-data/master/data"
CARD_TYPES = {"Yellow Card": "yellow_card", "Second Yellow": "second_yellow_card", "Red Card": "red_card"}

Fetcher = Callable[[str], tuple[Any, str]]  # url -> (parsed JSON, sha256)


def _name(value: Any) -> str | None:
    return value.get("name") if isinstance(value, dict) and value.get("name") else None


def _sid(value: Any) -> str | None:
    return None if value is None else str(value)


def competition_records(row: dict[str, Any]) -> tuple[dict[str, Any], dict[str, Any]]:
    gender = row.get("competition_gender")
    competition = {
        "ext_id": _sid(row["competition_id"]),
        "name": row.get("competition_name"),
        "country_name": row.get("country_name"),
        "gender": gender if gender in ("male", "female", "mixed") else "unknown",
        "age_group": "youth" if row.get("competition_youth") else "senior",
        "is_international": bool(row.get("competition_international")),
    }
    season = {"ext_id": _sid(row["season_id"]), "name": row.get("season_name")}
    return competition, season


def build_batch(competition_row: dict[str, Any], matches: list[dict[str, Any]],
                lineups_by_match: dict[int, list[dict[str, Any]]],
                events_by_match: dict[int, list[dict[str, Any]]]) -> dict[str, Any]:
    """Pure function: provider JSON in, normalised batch out (no network, no database)."""
    batch = empty_batch()
    competition, season = competition_records(competition_row)
    batch["competitions"].append(competition)
    batch["seasons"].append(season)
    batch["competition_seasons"].append({"competition_ext_id": competition["ext_id"], "season_ext_id": season["ext_id"]})
    international = competition["is_international"]
    clubs: dict[str, dict[str, Any]] = {}
    players: dict[str, dict[str, Any]] = {}

    def add_club(team_id: Any, team_name: Any, country: Any = None) -> None:
        key = _sid(team_id)
        if key and team_name and key not in clubs:
            clubs[key] = {"ext_id": key, "name": team_name, "country_name": country,
                          "club_type": "national_team" if international else "unknown"}

    def add_player(player_id: Any, player_name: Any, nationality: Any = None) -> str | None:
        key = _sid(player_id)
        if key is None or not player_name:
            return None
        players.setdefault(key, {"ext_id": key, "full_name": player_name, "nationality": nationality})
        if nationality and not players[key].get("nationality"):
            players[key]["nationality"] = nationality
        return key

    for match in matches:
        match_id = match.get("match_id")
        home, away = match.get("home_team") or {}, match.get("away_team") or {}
        add_club(home.get("home_team_id"), home.get("home_team_name"), _name(home.get("country")))
        add_club(away.get("away_team_id"), away.get("away_team_name"), _name(away.get("country")))
        scored = match.get("home_score") is not None and match.get("away_score") is not None
        batch["matches"].append({
            "ext_id": _sid(match_id), "competition_ext_id": competition["ext_id"], "season_ext_id": season["ext_id"],
            "match_date": match.get("match_date"),
            "home_club_ext_id": _sid(home.get("home_team_id")), "away_club_ext_id": _sid(away.get("away_team_id")),
            "home_score": match.get("home_score"), "away_score": match.get("away_score"),
            "status": "completed" if scored and match.get("match_status") == "available" else "scheduled",
        })

        starters: set[tuple[str, str]] = set()
        for event in events_by_match.get(match_id, []):
            if _name(event.get("type")) == "Starting XI" and event.get("period") == 1:
                team = _sid((event.get("team") or {}).get("id"))
                for entry in (event.get("tactics") or {}).get("lineup", []):
                    pid = _sid((entry.get("player") or {}).get("id"))
                    if pid and team:
                        starters.add((team, pid))

        for team_entry in lineups_by_match.get(match_id, []):
            team_id = _sid(team_entry.get("team_id"))
            add_club(team_id, team_entry.get("team_name"))
            for item in team_entry.get("lineup", []):
                pid = add_player(item.get("player_id"), item.get("player_name"), _name(item.get("country")))
                if pid is None:
                    continue
                positions = item.get("positions") or []
                batch["lineups"].append({
                    "match_ext_id": _sid(match_id), "player_ext_id": pid, "club_ext_id": team_id,
                    "is_starter": (team_id, pid) in starters,
                    "shirt_number": item.get("jersey_number"),
                    "position": positions[0].get("position") if positions and isinstance(positions[0], dict) else None,
                })

        for event in events_by_match.get(match_id, []):
            if event.get("period") == 5:  # penalty shoot-out: not part of the match score
                continue
            event_type = _name(event.get("type"))
            team = event.get("team") or {}
            player = event.get("player") or {}
            record: dict[str, Any] | None = None
            if event_type == "Shot" and _name((event.get("shot") or {}).get("outcome")) == "Goal":
                penalty = _name((event.get("shot") or {}).get("type")) == "Penalty"
                record = {"event_type": "penalty_goal" if penalty else "goal"}
            elif event_type == "Own Goal Against":
                record = {"event_type": "own_goal"}
            elif event_type in ("Foul Committed", "Bad Behaviour"):
                key = "foul_committed" if event_type == "Foul Committed" else "bad_behaviour"
                card = _name((event.get(key) or {}).get("card"))
                if card in CARD_TYPES:
                    record = {"event_type": CARD_TYPES[card]}
            elif event_type == "Substitution":
                record = {"event_type": "substitution"}
            if record is None:
                continue
            add_club(team.get("id"), team.get("name"))
            actor = add_player(player.get("id"), player.get("name"))
            related = None
            if record["event_type"] == "substitution":
                replacement = (event.get("substitution") or {}).get("replacement") or {}
                related = add_player(replacement.get("id"), replacement.get("name"))
            record.update({
                "ext_id": str(event.get("id")), "match_ext_id": _sid(match_id), "period": event.get("period"),
                "minute": event.get("minute"), "second": event.get("second"),
                "player_ext_id": actor, "related_player_ext_id": related, "club_ext_id": _sid(team.get("id")),
            })
            batch["events"].append(record)

    batch["clubs"] = list(clubs.values())
    batch["players"] = list(players.values())
    return batch


def fetch_batch(competition_id: int, season_id: int, match_ids: list[int] | None = None, limit: int | None = None,
                fetch: Fetcher | None = None) -> tuple[dict[str, Any], dict[str, str]]:
    """Download the selected files (default: a small sample) and return (batch, {path: sha256})."""
    hashes: dict[str, str] = {}

    def get(path: str) -> Any:
        data, digest = (fetch or fetch_json)(f"{BASE_URL}/{path}")
        hashes[path] = digest
        return data

    competitions = get("competitions.json")
    row = next((r for r in competitions if r.get("competition_id") == competition_id and r.get("season_id") == season_id), None)
    if row is None:
        raise ValueError(f"competition {competition_id} / season {season_id} is not listed by the source")
    matches = get(f"matches/{competition_id}/{season_id}.json")
    if match_ids:
        wanted = set(match_ids)
        matches = [m for m in matches if m.get("match_id") in wanted]
        missing = wanted - {m.get("match_id") for m in matches}
        if missing:
            raise ValueError(f"matches not found in the source file: {sorted(missing)}")
    else:
        matches = sorted(matches, key=lambda m: (m.get("match_date") or "", m.get("match_id")))[: (limit or 3)]
    lineups = {m["match_id"]: get(f"lineups/{m['match_id']}.json") for m in matches}
    events = {m["match_id"]: get(f"events/{m['match_id']}.json") for m in matches}
    batch = build_batch(row, matches, lineups, events)
    return batch, hashes
