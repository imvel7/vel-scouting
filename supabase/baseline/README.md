# Schema baseline

Updated 26 December 2026 (migration `20261226190000` added to the baseline files `04_functions` and `05_triggers`).

The first migrations in `supabase/migrations/` assume tables that were created in the Supabase dashboard before the migration ledger
started, so the migration files alone cannot rebuild the database. The files here are a snapshot of the `public` schema (plus the
`private` helper functions). They were first taken from the live database on 25 November 2026 (after migration `20261125203057`) and
have since been **extended by hand** to include later migrations (see "Migrations after the snapshot").

## Files and load order

| Order | File | Content |
|---|---|---|
| 0 | `00_supabase_stubs.sql` | **CI/local test only.** Stand-ins for the Supabase roles (`anon`, `authenticated`, `service_role`) and the `auth` schema. Never run on a real Supabase project, which already has them. |
| 1 | `01_tables.sql` | tables and columns |
| 2 | `02_constraints.sql` | primary/foreign keys, checks |
| 3 | `03_indexes.sql` | indexes |
| 4 | `04_functions.sql` | `private.*` helper and guard functions, other `public` functions |
| 5 | `05_triggers.sql` | triggers |
| 6 | `06_rls_policies_grants.sql` | RLS enablement, policies, grants |
| 7 | `07_report_functions.sql` | `create_scout_report_bundle`, `create_multi_match_scout_report_bundle`, `public_report_basis` |

Also here: `schema_fingerprint.sql` (counts and hashes of the schema objects, to compare two databases). Not included in the baseline:
seed data (rubrics, anchors, criteria — the centre-back rubric exists only in migration `20261110174605`), the platform function
`rls_auto_enable`, and `auth`/`storage` internals.

## Two different ways to set up a database

**A. Baseline into an empty database (new project, or CI).** Load `01` → `07` in order. Skip `00` on a real Supabase project; use it only on plain PostgreSQL.
Do **not** then apply the migrations in `supabase/migrations/`: the baseline already contains their effect (up to and including `20261226190000`).
Because there is no seed data, a rubric still has to be inserted separately (see `KURULUM.md`). The baseline was replayed on empty local/CI-style PostgreSQL only; it has **not**
been tried on an empty real Supabase project.

**B. Migrations into an existing database.** Do not load the baseline over an existing schema. Compare `supabase_migrations.schema_migrations` with the files in
`supabase/migrations/` and apply the missing ones in file-name (date) order. Details and the dry-run command are in `KURULUM.md`.

## Migrations after the snapshot

`20261202111949_player_erasure.sql` (and the migrations before it) were reflected in the baseline earlier. The six newest migrations, in the order they must be applied
to an existing database, are:

| # | Migration | Effect | Baseline files changed | SQL test (`supabase/tests/`) |
|---|---|---|---|---|
| 1 | `20261215083500_enforce_player_profile_status_rules.sql` | `private.guard_player_profile_status()` and trigger `players_guard_profile_status`: draft→published, published→archived, archived→draft; any status change admin-only; insert must be draft | `04_functions`, `05_triggers` | `player_profile_status_test.sql` |
| 2 | `20261223080000_public_report_basis.sql` | adds `public.public_report_basis()` (read-only, SECURITY DEFINER, executable by anon): published reports of published players only | `07_report_functions` | `public_report_basis_test.sql` (needs 2 **and** 3) |
| 3 | `20261224090000_public_report_basis_rubric_status.sql` | same function now also returns `rubric_status` (current status of the rubric version, not a copy); dropped and recreated | `07_report_functions` | `public_report_basis_test.sql` |
| 4 | `20261224120000_observation_information_type.sql` | `observations.information_type` (`observed` / `statistical` / `analytical_inference`, default `observed`), two check constraints, and completion validation that counts only `observed` records | `01_tables`, `02_constraints`, `04_functions` | `observation_information_type_test.sql` |
| 5 | `20261225090000_report_observation_types.sql` | `create_scout_report_bundle()` writes snapshot `observations` and `observation_type_counts` from the database; `public_report_basis()` also returns the three counts (dropped and recreated). Needs 4. | `07_report_functions` | `report_observation_types_test.sql` |
| 6 | `20261226190000_enforce_session_rubric_position.sql` | trigger `scouting_sessions_validate_rubric_position` (function `private.validate_session_rubric_position()`): on INSERT and on updates of `player_id`/`rubric_version_id`, for API roles only, the rubric's `position_group` must map to the player's `main_position`. Only `centre_back` ↔ `CB` (aliases `stoper`, `centre-back`, `center-back`, `central defender`, case-insensitive) exists; a player without a main position or a group without a mapping is rejected (23514). Existing sessions/reports untouched. | `04_functions`, `05_triggers` | `session_rubric_position_test.sql` |
| 7 | `20261227120000_require_completed_sessions_for_reports.sql` | `create_scout_report_bundle()` rejects sessions that are not `completed`/`locked` (22023); same rule the multi-match wrapper already had. Needs 5. | `07_report_functions` | `report_session_status_test.sql` |
| 8 | `20261228090000_football_data_foundation.sql` | 14 new tables (countries, federations, data sources/licences, ingestion log, identity links, source field values, conflicts, ...) and one view; all RLS, staff read only. Additive. | `08_football_data` | `football_data_ingestion_test.sql` |
| 9 | `20261228100000_football_match_data_and_ingestion.sql` | lineups, match events, provider stats, team history, suppression table + `players` delete trigger, `private.ingest_batch()`. Needs 8. | `08_football_data` | same test |
| 10 | `20261229090000_scoring_engine_integrity.sql` | (Stage 3) duplicate-evaluator guard; rubric structure immutable once used or non-draft, status forward-only and admin-only; `private.rater_matrix()` + `public.session_rater_comparison()` (differences only, no statistic); N/E and N/A reasons >= 20 characters at completion; `create_scout_report_bundle()` builds snapshot v2 (rubric, anchors, every evaluator's scores, comparison, limitations, source-reported data) on the server. Needs 5, 7, 8. | `04_functions`, `07_report_functions`, `09_scoring_engine` | `scoring_report_engine_test.sql` |
| 11 | `20261230090000_restrict_public_reads_and_protect_last_admin.sql` | (Stage 5) public read policies on `players`, `scout_reports`, `clubs` narrowed to `anon` (signed-in users without a staff role could read `date_of_birth`); trigger `user_roles_guard_last_admin`. Needs 10. | `06_rls_policies_grants`, `10_release_hardening` | `security_role_matrix_test.sql` |
| 12 | `20261231120000_public_match_context_reads.sql` | public club / competition / match pages: `anon` may read matches, player_matches, competitions, seasons and clubs only when linked to a published player (column-level grants; no date of birth, observations, scores or sources). Baseline: `06_rls_policies_grants.sql`. Test: `security_role_matrix`. |

Migrations 3 and 5 recreate the function from 2, so the order matters. Migration 2 alone does not satisfy `public_report_basis_test.sql` (the test reads `rubric_status`).
Report versions written before migration 5 are not back-filled and show as "not recorded".

## Verification status (be careful what this does and does not show)

- **Local, PostgreSQL 16:** after each of the six changes, the replayed baseline was compared with "previous schema + the migration". The fingerprints/function definitions matched, and each migration could be run twice.
  Latest local replay counts: columns 211, constraints 135, indexes 87, policies 27, triggers 19, functions 16, rls 22, table_grants 84.
  The counts and hashes written in the first version of this file (columns 203, constraints 131, indexes 86, policies 26, triggers 17, functions 11, rls 21, table_grants 83) were correct for the 25 November snapshot only and are obsolete.
- **Live database:** the 25 November snapshot was compared with the live database at that time and matched. Since then the baseline was extended by hand for the player erasure migration (2 December, recorded as applied in the older project notes) and the six migrations above.
  The live project was last seen INACTIVE (15 December), so **it is not verified that any of the six migrations is applied live, and the fingerprint was not compared with live after them.**
  Do not read this file as saying they are applied.
- **CI (PostgreSQL 17):** the changes have not been pushed, so the CI workflows have **not** run the new tests. Local PostgreSQL 16 results are not CI results.

## Tests and test environment

`scripts/replay_baseline.sh` loads `supabase/baseline/NN_*.sql` (including the CI-only stubs), then `supabase/tests/ci_fixture.sql` (a tiny pilot rubric used only by the tests; never applied to a live database), then runs
16 rolled-back tests in this order: `report_creation_guard`, `report_history_protection`, `report_status_authorization`, `session_completion_rules`, `session_transition_rules`,
`player_erasure`, `player_profile_status`, `public_report_basis`, `observation_information_type`, `report_observation_types`, `session_rubric_position`, `report_session_status`, `football_data_ingestion`, `scoring_report_engine`, `security_role_matrix`, `report_consistency`. Each test ends with `RAISE EXCEPTION '<NAME>_TESTS_PASSED'`, so it rolls back; any other outcome fails the run.
Locally 16/16 passed on PostgreSQL 16 (Stage 5 branch; CI on PostgreSQL 17 is reported in the PR, not here). Baseline files are `NN_*.sql` (00–10); the replay script loads every `[0-9][0-9]_*.sql`. Baseline file `08_football_data.sql` is the two Stage 2 migrations concatenated; replaying 01-07 and then the two migrations gives an identical schema fingerprint.

Requirements:
- An **empty, disposable** PostgreSQL database (CI uses `postgres:17` in `.github/workflows/db-baseline-tests.yml`) and the `PGHOST`/`PGUSER`/`PGDATABASE` variables. Never point it at a real project.
- A role that can create roles and schemas (the stubs create `anon`, `authenticated`, `service_role` and `auth`).
- Guard triggers restrict only the `authenticated`/`anon` roles. The tests therefore use `set local role authenticated` with `request.jwt.claims`; a test run as the maintenance user would not exercise the guards.

`scouting_session_immutability_test.sql` is meant for the live project and is **not** part of the replay loop. For an existing database, run a migration and its test in one transaction as described in `KURULUM.md` (the test of a new function cannot run before its migration).

## Rule for new migrations

Every new migration must also update the baseline (and, if needed, the replay script and tests), or the fingerprint comparison with the live database will show drift.

Stage 3: baseline `09_scoring_engine.sql` (guards and rater functions) plus changed `04_functions` and `07_report_functions`; replaying 01-08 + migration 10 gives an identical schema, function (incl. ACL) and trigger fingerprint to baseline 01-09 (checked locally, PostgreSQL 16).
