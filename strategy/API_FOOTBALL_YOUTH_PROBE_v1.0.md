# API-Football Youth Coverage Probe v1.0

Measurement tool only. It answers one question: **in which youth leagues and seasons does API-Football actually return usable player data?**
It does not import anything, writes nothing to Supabase, publishes no player or report, and is separate from the StatsBomb adapter
(`ingestion/adapters/statsbomb_open_data.py` is untouched; the two sources are never mixed).

## Licence flag (read first)
API-Football's terms (https://www.api-football.com/terms, read 1 Jan 2027) say the operator does not license the use or publication of competition data and that users must obtain any needed permission; they grant no commercial publication rights.
Until that is resolved in writing, probe results are **engineering evidence only**. Nothing from this source may be shown publicly on Vel Scout.
The probe stores only counts and flags (no player names, birth dates or raw payloads).

## Running it (phone only)
1. Merge this PR (the workflow must be on `main` to appear under Actions). It changes no site, database or migration file.
2. GitHub → repository Settings → Secrets and variables → Actions → New repository secret: name `API_FOOTBALL_KEY`, value = your key. Never put the key in code, issues or chat.
3. Actions → `api-football-youth-probe` → Run workflow (budget 90). Open the run; the matrix appears in the **Summary**.
4. The free plan allows 100 requests/day. Each run stops at its budget and saves progress; run it again the next day and it continues without repeating finished requests. Expect 2–3 days for the full target list.

## What is requested (per run, in order)
- Discovery (once, ~9 requests): `/leagues` by country (World, Turkey) and by name (U17, U18, U19, U21, U23, Youth, Junior). Each response already carries every season's *declared* coverage. League IDs are discovered, never hard-coded.
- Selection is frozen after discovery: UEFA Youth League (1), international youth tournaments (≤6), Turkey youth leagues (≤4), major European youth leagues (≤8), ranked by declared coverage.
- Per league-season (≤4 requests, newest two seasons per league, newest first across all leagues): `/teams`, `/fixtures` (league+season), `/players` (page 1), `/fixtures?id=` for **one** finished sample fixture (returns lineups and per-player match statistics in one call).
- Hard stops: own budget, the provider's `x-ratelimit-requests-remaining` (reserve 5), HTTP 429 (one back-off, never hammered), auth errors.

## Statuses
`available` (all sampled items have the field), `partial` (some), `unavailable` (none, with a reason), `not_measured` (not probed or response shape differed from the documentation; never reported as missing).
Verdicts: `usable` (profiles, season minutes, match minutes and match player stats all available), `partial`, `unusable`, `plan_blocked` (provider refused the season for the current plan; says nothing about whether the data exists), `not_measured`.

## Limits (by design, to keep the probe small)
- Match-level fields rely on one sampled finished fixture per league-season: proof of existence, not of full-season completeness.
- Squad lists (`/players/squads`) and per-player match history across all fixtures are not probed.
- Free plan: limited seasons and the first 3 pages of `/players`; a paid plan may show more.
- The parsers follow the provider's documented JSON shape and were tested only on synthetic payloads (`ingestion/tests/test_api_football_probe.py`). The first real run may reveal shape differences; those appear as `not_measured`, not as false "unavailable".

## Next step after the first real matrix
Decide on evidence: if the target youth leagues are `usable` on the free plan, ask API-Football in writing about publication rights; if they are `plan_blocked`, a one-month paid plan re-run answers the coverage question; if `unusable`, stop and evaluate another source.
