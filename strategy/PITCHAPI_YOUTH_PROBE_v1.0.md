# PitchAPI Youth Coverage Probe v1.0

Measurement only. Separate client, state and tests from the API-Football probe; the StatsBomb adapter is untouched; nothing is written to Supabase; no player or report is published.

## What the documentation says (read 1–2 Jan 2027; re-check before relying on it)
- Base `https://api.pitchapi.dev/v1`, header `X-API-KEY`, envelope `data` / `error.code`. Free plan: 15,000 requests/day, 600/minute, **all 77 catalogue leagues for the current and previous season only**.
- The public catalogue page (`/leagues`) shows 77 leagues and **labels none as youth/academy/reserve**. The only name-match candidate is *MLS Next Pro* (`reserve_or_development`); Turkey has Super Lig and 1. Lig only. The probe still reads the real catalogue from `GET /v1/leagues` rather than trusting this list.
- Documented and used: `GET /leagues`, `/leagues/{id}/matches?season=&status=`, `/matches/{id}/lineups` (has a `confirmed` flag; predicted lineups carry `lineup_type: "predicted"`), `/matches/{id}/players`, `/stats`, `/shots` (`expected_goals`), `/advanced/players` (`creation.xag`), `/players/{id}`.
- Documented gaps, recorded as measured/known limits, not guessed: **no player season-total endpoint**, no documented birth date, **xA is "not served"** (closest: `creation.xag`). Bench list key, per-player stat keys and profile keys are not named in the docs: the probe records the observed key NAMES (never values) so the first run shows the real schema.

## Rights (kept separate)
- The provider's own terms (section 3) permit commercial products, storing and display of the Output, no attribution.
- Section 4: **no licence to the underlying competition, match, club or player data, names or images**; the user is solely responsible for those permissions. So `third_party_rights_status` stays `unverified` in state and report, and nothing from this source is cleared for Vel Scout. Youth players' names and images need extra care regardless of any licence.

## Running it (phone only)
1. Merge the PR (a workflow must be on `main` to appear in Actions). Secret `PITCHAPI_KEY` is already set.
2. Actions → `pitchapi-youth-probe` → Run workflow (budget 300). Read the matrix in the run **Summary**; state and report are also artifacts.
3. Re-running continues from saved progress and never repeats a finished request (one documented exception: an interrupted player-lines request is re-fetched because player ids are deliberately never stored).

## Requests
1 catalogue call, then per candidate league-season: 1 match list + up to 6 sample-match calls (lineups, players, stats, shots, advanced players, one player profile) ≈ 7. Leagues with `is_free: false` are marked `plan_blocked` without any call. Stops: own budget, provider `X-Quota-Remaining` ≤ 100, `DAILY_QUOTA_EXCEEDED`, repeated 429 (waits `Retry-After`), 401 / `SUBSCRIPTION_SUSPENDED` (provider text is never echoed). 5xx: two backoff retries, then recorded.

## Statuses
`available` · `partial` · `unavailable` (with reason) · `not_measured` · `plan_blocked` (403 `PLAN_UPGRADE_REQUIRED` or catalogue `is_free: false`; says nothing about whether data exists) · `not_youth_competition` (no youth marker in the name). A name match is only a **candidate**; the catalogue has no age-group field, so it is never verified.

## Limits
- Match-level columns come from **one sampled played match** per league-season: evidence that a field exists, not that the whole season is complete.
- Only numbers, booleans, statuses and schema key names are stored; no names, birth dates, images, player ids or raw responses.
- Parsers were tested only on synthetic payloads (`ingestion/tests/test_pitchapi_youth_probe.py`). Undocumented keys are detected by name pattern and flagged in the report.
- Targets are a Python module, not a `.json` file, because the repo guard forbids tracked `.json` data files.
