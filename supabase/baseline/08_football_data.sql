-- Stage 2 football data model and ingestion (equals migrations 20261228090000 + 20261228100000, applied in that order).

-- Stage 2 (1/2): football data foundation - reference data, data sources and licences, ingestion log,
-- source entity links (identity matching), source-level field values and data conflicts.
--
-- Design rules
--  * Purely additive: no existing table, column, policy, function or trigger is changed.
--  * Every new table has RLS enabled. anon has NO access. Staff (admin/editor) can read; only what is
--    listed below can be written through the API. Ingestion itself runs as a back-office process on a
--    maintenance database connection (private.ingest_batch, see the second Stage 2 migration), never through the public API.
--  * Values reported by an outside source are stored per source in source_field_values (append only in practice:
--    API roles cannot write them) and are never silently written over canonical rows. When two sources disagree a
--    data_conflicts record keeps both values, their sources and times.
--  * Nothing here makes data public. data_sources records licence, attribution and redistribution limits.
--
-- Rollback (only if nothing depends on it): drop the tables created here in reverse dependency order.

create table public.countries (
  id uuid primary key default gen_random_uuid(),
  code text not null,
  name text not null,
  confederation text,
  created_at timestamptz not null default now(),
  constraint countries_code_format check (code ~ '^[A-Z]{2,3}(-[A-Z0-9]{1,3})?$'),
  constraint countries_confederation_check check (confederation is null or confederation in ('AFC','CAF','CONCACAF','CONMEBOL','OFC','UEFA')),
  constraint countries_code_key unique (code)
);

create table public.federations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  short_name text,
  federation_level text not null,
  country_id uuid references public.countries(id) on delete set null,
  parent_id uuid references public.federations(id) on delete set null,
  website text,
  created_at timestamptz not null default now(),
  constraint federations_level_check check (federation_level in ('world','confederation','national','regional')),
  constraint federations_name_key unique (name)
);
create index federations_country_idx on public.federations(country_id);
create index federations_parent_idx on public.federations(parent_id);

create table public.competition_details (
  competition_id uuid primary key references public.competitions(id) on delete cascade,
  country_id uuid references public.countries(id) on delete set null,
  federation_id uuid references public.federations(id) on delete set null,
  gender text not null default 'unknown',
  age_group text not null default 'senior',
  tier smallint,
  professional_status text not null default 'unknown',
  is_international boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint competition_details_gender_check check (gender in ('male','female','mixed','unknown')),
  constraint competition_details_age_group_check check (btrim(age_group) <> ''),
  constraint competition_details_tier_check check (tier is null or tier >= 1),
  constraint competition_details_status_check check (professional_status in ('professional','semi_professional','amateur','youth','unknown'))
);
create index competition_details_country_idx on public.competition_details(country_id);
create index competition_details_federation_idx on public.competition_details(federation_id);

create table public.club_details (
  club_id uuid primary key references public.clubs(id) on delete cascade,
  country_id uuid references public.countries(id) on delete set null,
  federation_id uuid references public.federations(id) on delete set null,
  club_type text not null default 'unknown',
  founded_year smallint,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint club_details_type_check check (club_type in ('professional','semi_professional','amateur','academy','national_team','unknown')),
  constraint club_details_founded_check check (founded_year is null or founded_year between 1800 and 2100)
);
create index club_details_country_idx on public.club_details(country_id);
create index club_details_federation_idx on public.club_details(federation_id);

create table public.competition_seasons (
  id uuid primary key default gen_random_uuid(),
  competition_id uuid not null references public.competitions(id) on delete cascade,
  season_id uuid not null references public.seasons(id) on delete cascade,
  status text not null default 'unknown',
  created_at timestamptz not null default now(),
  constraint competition_seasons_status_check check (status in ('scheduled','in_progress','completed','unknown')),
  constraint competition_seasons_key unique (competition_id, season_id)
);
create index competition_seasons_season_idx on public.competition_seasons(season_id);

create table public.teams (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  name text not null,
  gender text not null default 'unknown',
  age_group text not null default 'senior',
  created_at timestamptz not null default now(),
  constraint teams_gender_check check (gender in ('male','female','mixed','unknown')),
  constraint teams_age_group_check check (btrim(age_group) <> ''),
  constraint teams_key unique (club_id, gender, age_group, name)
);

-- Where data comes from, how reliable it is and what we may do with it.
create table public.data_sources (
  id uuid primary key default gen_random_uuid(),
  source_key text not null,
  display_name text not null,
  source_type text not null,
  access_method text not null,
  homepage_url text,
  documentation_url text,
  licence_status text not null default 'unknown',
  licence_url text,
  attribution_required boolean not null default true,
  redistribution_allowed text not null default 'unknown',
  public_display_allowed boolean not null default false,
  may_contain_minor_data boolean not null default true,
  reliability_tier text not null default 'unrated',
  update_frequency text,
  coverage_notes text,
  integration_status text not null default 'not_connected',
  terms_last_checked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint data_sources_key_key unique (source_key),
  constraint data_sources_key_format check (source_key ~ '^[a-z0-9][a-z0-9_]{1,62}$'),
  constraint data_sources_type_check check (source_type in ('official_federation','league_site','club_site','fifa_uefa','open_data','licensed_provider','academy_source','statistics_provider','api_provider','manual_entry')),
  constraint data_sources_access_check check (access_method in ('public_file_download','public_api','licensed_api','manual_entry','not_accessible')),
  constraint data_sources_licence_check check (licence_status in ('open_with_attribution','research_only','licensed_paid','restricted','unknown')),
  constraint data_sources_redistribution_check check (redistribution_allowed in ('yes','no','unknown')),
  constraint data_sources_tier_check check (reliability_tier in ('A','B','C','D','unrated')),
  constraint data_sources_integration_check check (integration_status in ('not_connected','connected_manual','connected_scheduled','blocked')),
  -- A source is only shown publicly when redistribution is explicitly allowed.
  constraint data_sources_public_display_check check (not public_display_allowed or redistribution_allowed = 'yes')
);

create table public.ingestion_runs (
  id uuid primary key default gen_random_uuid(),
  source_id uuid not null references public.data_sources(id) on delete restrict,
  status text not null default 'running',
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  payload_sha256 text,
  records_received integer not null default 0,
  records_created integer not null default 0,
  records_updated integer not null default 0,
  records_unchanged integer not null default 0,
  records_rejected integer not null default 0,
  summary text,
  constraint ingestion_runs_status_check check (status in ('running','succeeded','partial','failed')),
  constraint ingestion_runs_counts_check check (records_received >= 0 and records_created >= 0 and records_updated >= 0 and records_unchanged >= 0 and records_rejected >= 0),
  constraint ingestion_runs_finished_check check ((status = 'running') = (finished_at is null))
);
create index ingestion_runs_source_started_idx on public.ingestion_runs(source_id, started_at desc);

create table public.ingestion_errors (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.ingestion_runs(id) on delete cascade,
  severity text not null default 'error',
  record_type text,
  external_ref text,
  error_message text not null,
  payload_excerpt jsonb,
  created_at timestamptz not null default now(),
  constraint ingestion_errors_severity_check check (severity in ('error','warning'))
);
create index ingestion_errors_run_idx on public.ingestion_errors(run_id);

-- Identity matching: one external id from one source maps to one canonical record.
create table public.source_entity_links (
  id uuid primary key default gen_random_uuid(),
  source_id uuid not null references public.data_sources(id) on delete restrict,
  entity_type text not null,
  external_id text not null,
  player_id uuid references public.players(id) on delete cascade,
  club_id uuid references public.clubs(id) on delete cascade,
  team_id uuid references public.teams(id) on delete cascade,
  competition_id uuid references public.competitions(id) on delete cascade,
  season_id uuid references public.seasons(id) on delete cascade,
  match_id uuid references public.matches(id) on delete cascade,
  link_status text not null,
  confidence numeric(4,3),
  is_origin boolean not null default false,
  evidence jsonb,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint source_entity_links_type_check check (entity_type in ('player','club','team','competition','season','match')),
  constraint source_entity_links_status_check check (link_status in ('auto_new','auto_exact','auto_probable','manual_confirmed','rejected')),
  constraint source_entity_links_confidence_check check (confidence is null or confidence between 0 and 1),
  constraint source_entity_links_external_check check (btrim(external_id) <> ''),
  constraint source_entity_links_one_target check (
    num_nonnulls(player_id, club_id, team_id, competition_id, season_id, match_id) = 1
    and ((entity_type = 'player') = (player_id is not null))
    and ((entity_type = 'club') = (club_id is not null))
    and ((entity_type = 'team') = (team_id is not null))
    and ((entity_type = 'competition') = (competition_id is not null))
    and ((entity_type = 'season') = (season_id is not null))
    and ((entity_type = 'match') = (match_id is not null))
  ),
  constraint source_entity_links_unique_external unique (source_id, entity_type, external_id)
);
create index source_entity_links_player_idx on public.source_entity_links(player_id) where player_id is not null;
create index source_entity_links_club_idx on public.source_entity_links(club_id) where club_id is not null;
create index source_entity_links_team_idx on public.source_entity_links(team_id) where team_id is not null;
create index source_entity_links_competition_idx on public.source_entity_links(competition_id) where competition_id is not null;
create index source_entity_links_season_idx on public.source_entity_links(season_id) where season_id is not null;
create index source_entity_links_match_idx on public.source_entity_links(match_id) where match_id is not null;
create index source_entity_links_reviewed_by_idx on public.source_entity_links(reviewed_by) where reviewed_by is not null;

-- Possible duplicates of a canonical player that was NOT merged automatically (a human decides).
create table public.player_identity_candidates (
  id uuid primary key default gen_random_uuid(),
  link_id uuid not null references public.source_entity_links(id) on delete cascade,
  candidate_player_id uuid not null references public.players(id) on delete cascade,
  reason text not null,
  confidence numeric(4,3),
  status text not null default 'pending',
  decided_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  constraint player_identity_candidates_status_check check (status in ('pending','same_person','different_person')),
  constraint player_identity_candidates_decided_check check ((status = 'pending') = (decided_at is null)),
  constraint player_identity_candidates_confidence_check check (confidence is null or confidence between 0 and 1),
  constraint player_identity_candidates_key unique (link_id, candidate_player_id)
);
create index player_identity_candidates_candidate_idx on public.player_identity_candidates(candidate_player_id);
create index player_identity_candidates_decided_by_idx on public.player_identity_candidates(decided_by) where decided_by is not null;

-- What each source said about an entity field (kept per source and time; never merged or overwritten).
create table public.source_field_values (
  id uuid primary key default gen_random_uuid(),
  source_id uuid not null references public.data_sources(id) on delete restrict,
  run_id uuid references public.ingestion_runs(id) on delete set null,
  entity_type text not null,
  player_id uuid references public.players(id) on delete cascade,
  club_id uuid references public.clubs(id) on delete cascade,
  competition_id uuid references public.competitions(id) on delete cascade,
  match_id uuid references public.matches(id) on delete cascade,
  entity_key uuid generated always as (coalesce(player_id, club_id, competition_id, match_id)) stored,
  field_name text not null,
  field_value jsonb not null,
  observed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint source_field_values_type_check check (entity_type in ('player','club','competition','match')),
  constraint source_field_values_one_target check (
    num_nonnulls(player_id, club_id, competition_id, match_id) = 1
    and ((entity_type = 'player') = (player_id is not null))
    and ((entity_type = 'club') = (club_id is not null))
    and ((entity_type = 'competition') = (competition_id is not null))
    and ((entity_type = 'match') = (match_id is not null))
  ),
  constraint source_field_values_field_check check (btrim(field_name) <> '')
);
create index source_field_values_lookup_idx on public.source_field_values(entity_type, entity_key, field_name, source_id, observed_at desc);
create index source_field_values_source_idx on public.source_field_values(source_id);
create index source_field_values_run_idx on public.source_field_values(run_id) where run_id is not null;
create index source_field_values_player_idx on public.source_field_values(player_id) where player_id is not null;
create index source_field_values_club_idx on public.source_field_values(club_id) where club_id is not null;
create index source_field_values_competition_idx on public.source_field_values(competition_id) where competition_id is not null;
create index source_field_values_match_idx on public.source_field_values(match_id) where match_id is not null;

-- Latest value per source for every entity field. security_invoker: RLS of the caller applies.
create view public.current_source_field_values with (security_invoker = true) as
select distinct on (v.entity_type, v.entity_key, v.field_name, v.source_id)
  v.id, v.source_id, v.entity_type, v.entity_key, v.field_name, v.field_value, v.observed_at
from public.source_field_values v
order by v.entity_type, v.entity_key, v.field_name, v.source_id, v.observed_at desc, v.created_at desc, v.id;

create table public.data_conflicts (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null,
  player_id uuid references public.players(id) on delete cascade,
  club_id uuid references public.clubs(id) on delete cascade,
  competition_id uuid references public.competitions(id) on delete cascade,
  match_id uuid references public.matches(id) on delete cascade,
  entity_key uuid generated always as (coalesce(player_id, club_id, competition_id, match_id)) stored,
  field_name text not null,
  status text not null default 'open',
  detected_at timestamptz not null default now(),
  resolution_note text,
  resolved_by uuid references auth.users(id) on delete set null,
  resolved_at timestamptz,
  constraint data_conflicts_type_check check (entity_type in ('player','club','competition','match')),
  constraint data_conflicts_one_target check (
    num_nonnulls(player_id, club_id, competition_id, match_id) = 1
    and ((entity_type = 'player') = (player_id is not null))
    and ((entity_type = 'club') = (club_id is not null))
    and ((entity_type = 'competition') = (competition_id is not null))
    and ((entity_type = 'match') = (match_id is not null))
  ),
  constraint data_conflicts_status_check check (status in ('open','resolved','dismissed')),
  constraint data_conflicts_resolution_check check (
    (status = 'open') = (resolved_at is null)
    and (status = 'open' or nullif(btrim(coalesce(resolution_note, '')), '') is not null)
  )
);
create unique index data_conflicts_one_open_idx on public.data_conflicts(entity_type, entity_key, field_name) where status = 'open';
create index data_conflicts_player_idx on public.data_conflicts(player_id) where player_id is not null;
create index data_conflicts_club_idx on public.data_conflicts(club_id) where club_id is not null;
create index data_conflicts_competition_idx on public.data_conflicts(competition_id) where competition_id is not null;
create index data_conflicts_match_idx on public.data_conflicts(match_id) where match_id is not null;
create index data_conflicts_resolved_by_idx on public.data_conflicts(resolved_by) where resolved_by is not null;

create table public.data_conflict_values (
  conflict_id uuid not null references public.data_conflicts(id) on delete cascade,
  source_field_value_id uuid not null references public.source_field_values(id) on delete cascade,
  primary key (conflict_id, source_field_value_id)
);
create index data_conflict_values_value_idx on public.data_conflict_values(source_field_value_id);

-- ---------------------------------------------------------------- RLS / privileges
do $$
declare t text;
begin
  foreach t in array array['countries','federations','competition_details','club_details','competition_seasons','teams','data_sources','ingestion_runs','ingestion_errors','source_entity_links','player_identity_candidates','source_field_values','data_conflicts','data_conflict_values']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy %I on public.%I as permissive for select to authenticated using ((select private.is_vel_staff()))', 'vel_staff_read_'||t, t);
  end loop;
end $$;
revoke all on public.current_source_field_values from public, anon, authenticated;
grant select on public.current_source_field_values to authenticated;

-- Reference data and source registry: admin writes.
do $$
declare t text;
begin
  foreach t in array array['countries','federations','competition_details','club_details','competition_seasons','teams','data_sources']
  loop
    execute format('grant insert, update, delete on public.%I to authenticated', t);
    execute format('create policy %I on public.%I as permissive for all to authenticated using ((select private.is_vel_admin())) with check ((select private.is_vel_admin()))', 'vel_admin_write_'||t, t);
  end loop;
end $$;

-- Identity review and conflict resolution: staff decide, but only the decision columns can change.
grant update (link_status, reviewed_by, reviewed_at) on public.source_entity_links to authenticated;
create policy vel_staff_review_source_entity_links on public.source_entity_links as permissive for update to authenticated
  using ((select private.is_vel_staff()))
  with check ((select private.is_vel_staff()) and link_status in ('manual_confirmed','rejected') and reviewed_by = (select auth.uid()));
grant update (status, decided_by, decided_at) on public.player_identity_candidates to authenticated;
create policy vel_staff_decide_player_identity_candidates on public.player_identity_candidates as permissive for update to authenticated
  using ((select private.is_vel_staff()))
  with check ((select private.is_vel_staff()) and status in ('same_person','different_person') and decided_by = (select auth.uid()));
grant update (status, resolution_note, resolved_by, resolved_at) on public.data_conflicts to authenticated;
create policy vel_staff_resolve_data_conflicts on public.data_conflicts as permissive for update to authenticated
  using ((select private.is_vel_staff()))
  with check ((select private.is_vel_staff()) and status in ('resolved','dismissed') and resolved_by = (select auth.uid()));
-- ingestion_runs, ingestion_errors, source_field_values, data_conflict_values: read only through the API.

-- ---------------------------------------------------------------- helper functions (back office only)
create or replace function private.normalize_person_name(p_name text)
 returns text
 language sql
 immutable
 set search_path to ''
as $function$
  select nullif(btrim(regexp_replace(
    translate(replace(lower(coalesce(p_name, '')), 'ß', 'ss'),
      'áàâäãåāăąçćčďđéèêëēěęğíìîïīıłñńňóòôöõøőřśşšťúùûüūůűýÿžźż',
      'aaaaaaaaacccddeeeeeeegiiiiiilnnnooooooorsssttuuuuuuuyyzzz'),
    '[^a-z0-9]+', ' ', 'g')), '');
$function$;

-- Opens a data_conflicts record when two or more sources currently disagree about a field.
-- Never changes any value; a field that already has an open conflict is left as is.
create or replace function private.detect_field_conflicts(p_entity_type text default null)
 returns integer
 language plpgsql
 set search_path to ''
as $function$
declare
  r record;
  v_conflict uuid;
  v_created integer := 0;
begin
  for r in
    select c.entity_type, c.entity_key, c.field_name,
           (array_agg(c.id))[1] as any_value_id
    from public.current_source_field_values c
    where (p_entity_type is null or c.entity_type = p_entity_type)
    group by c.entity_type, c.entity_key, c.field_name
    -- spelling variants of a person's name (case, accents) are not conflicts; everything else is compared as given
    having count(distinct c.source_id) >= 2
       and count(distinct case when c.field_name = 'full_name' then to_jsonb(private.normalize_person_name(c.field_value #>> '{}')) else c.field_value end) >= 2
  loop
    if exists (select 1 from public.data_conflicts d where d.entity_type = r.entity_type and d.entity_key = r.entity_key and d.field_name = r.field_name and d.status = 'open') then
      continue;
    end if;
    insert into public.data_conflicts(entity_type, player_id, club_id, competition_id, match_id, field_name)
    select r.entity_type,
           case when r.entity_type = 'player' then r.entity_key end,
           case when r.entity_type = 'club' then r.entity_key end,
           case when r.entity_type = 'competition' then r.entity_key end,
           case when r.entity_type = 'match' then r.entity_key end,
           r.field_name
    returning id into v_conflict;
    insert into public.data_conflict_values(conflict_id, source_field_value_id)
    select v_conflict, c.id from public.current_source_field_values c
    where c.entity_type = r.entity_type and c.entity_key = r.entity_key and c.field_name = r.field_name;
    v_created := v_created + 1;
  end loop;
  return v_created;
end;
$function$;

revoke all on function private.normalize_person_name(text) from public, anon, authenticated;
revoke all on function private.detect_field_conflicts(text) from public, anon, authenticated;

-- Stage 2 (2/2): match-level data (lineups, events, provider statistics), career history and the back-office
-- ingestion function private.ingest_batch().
--
-- Rules enforced here
--  * Only values a provider reports are stored. stat_origin can only be 'provider_reported' (CHECK), so a derived or
--    estimated number cannot be written as if it were source data.
--  * Every row carries its source (and the ingestion run that wrote it).
--  * private.ingest_batch() runs on a maintenance connection only (execute revoked from anon/authenticated).
--    One bad record is logged in ingestion_errors and skipped; it does not stop the rest of the batch.
--  * Canonical rows (players, clubs, competitions, seasons, matches) are created when a source reports something new.
--    Later source values are recorded per source in source_field_values; canonical rows are not overwritten.
--  * Players are never merged automatically. An exact name + date-of-birth match to exactly one existing player is
--    linked; anything less certain creates a draft player and a player_identity_candidates row for a human to decide.
--  * Date of birth and other personal values stay in source_field_values (staff only); nothing is made public.
--
-- Requires 20261228090000_football_data_foundation.sql.

create table public.player_team_history (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.players(id) on delete cascade,
  club_id uuid not null references public.clubs(id) on delete cascade,
  team_id uuid references public.teams(id) on delete set null,
  season_id uuid references public.seasons(id) on delete set null,
  start_date date,
  end_date date,
  move_type text not null default 'unknown',
  source_id uuid not null references public.data_sources(id) on delete restrict,
  source_record_ref text,
  created_at timestamptz not null default now(),
  constraint player_team_history_move_check check (move_type in ('permanent','loan','youth','trial','unknown')),
  constraint player_team_history_dates_check check (end_date is null or start_date is null or end_date >= start_date)
);
create unique index player_team_history_key on public.player_team_history(player_id, club_id, coalesce(start_date, date '0001-01-01'), source_id);
create index player_team_history_club_idx on public.player_team_history(club_id);
create index player_team_history_team_idx on public.player_team_history(team_id) where team_id is not null;
create index player_team_history_season_idx on public.player_team_history(season_id) where season_id is not null;
create index player_team_history_source_idx on public.player_team_history(source_id);

create table public.lineup_entries (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  club_id uuid references public.clubs(id) on delete set null,
  source_id uuid not null references public.data_sources(id) on delete restrict,
  run_id uuid references public.ingestion_runs(id) on delete set null,
  is_starter boolean not null,
  shirt_number smallint,
  position_label text,
  minutes_played smallint,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lineup_entries_shirt_check check (shirt_number is null or shirt_number between 0 and 99),
  constraint lineup_entries_minutes_check check (minutes_played is null or minutes_played between 0 and 300),
  constraint lineup_entries_key unique (match_id, player_id, source_id)
);
create index lineup_entries_player_idx on public.lineup_entries(player_id);
create index lineup_entries_club_idx on public.lineup_entries(club_id) where club_id is not null;
create index lineup_entries_source_idx on public.lineup_entries(source_id);
create index lineup_entries_run_idx on public.lineup_entries(run_id) where run_id is not null;

create table public.match_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  source_id uuid not null references public.data_sources(id) on delete restrict,
  run_id uuid references public.ingestion_runs(id) on delete set null,
  source_event_ref text not null,
  event_type text not null,
  period smallint,
  minute smallint,
  second smallint,
  player_id uuid references public.players(id) on delete set null,
  related_player_id uuid references public.players(id) on delete set null,
  club_id uuid references public.clubs(id) on delete set null,
  detail text,
  created_at timestamptz not null default now(),
  constraint match_events_type_check check (event_type in ('goal','own_goal','penalty_goal','yellow_card','second_yellow_card','red_card','substitution')),
  constraint match_events_minute_check check (minute is null or minute between 0 and 200),
  constraint match_events_second_check check (second is null or second between 0 and 59),
  constraint match_events_ref_check check (btrim(source_event_ref) <> ''),
  constraint match_events_key unique (source_id, match_id, source_event_ref)
);
create index match_events_match_idx on public.match_events(match_id, event_type);
create index match_events_player_idx on public.match_events(player_id) where player_id is not null;
create index match_events_related_player_idx on public.match_events(related_player_id) where related_player_id is not null;
create index match_events_club_idx on public.match_events(club_id) where club_id is not null;
create index match_events_run_idx on public.match_events(run_id) where run_id is not null;

-- Provider-reported statistics only (stat_origin cannot be anything else).
create table public.player_match_stats (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  source_id uuid not null references public.data_sources(id) on delete restrict,
  run_id uuid references public.ingestion_runs(id) on delete set null,
  stat_key text not null,
  stat_value numeric not null,
  unit text,
  provider_stat_name text,
  stat_origin text not null default 'provider_reported',
  updated_at timestamptz not null default now(),
  constraint player_match_stats_origin_check check (stat_origin = 'provider_reported'),
  constraint player_match_stats_key_check check (stat_key ~ '^[a-z][a-z0-9_]{0,62}$'),
  constraint player_match_stats_key unique (match_id, player_id, source_id, stat_key)
);
create index player_match_stats_player_idx on public.player_match_stats(player_id);
create index player_match_stats_source_idx on public.player_match_stats(source_id);
create index player_match_stats_run_idx on public.player_match_stats(run_id) where run_id is not null;

create table public.team_match_stats (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  club_id uuid not null references public.clubs(id) on delete cascade,
  source_id uuid not null references public.data_sources(id) on delete restrict,
  run_id uuid references public.ingestion_runs(id) on delete set null,
  stat_key text not null,
  stat_value numeric not null,
  unit text,
  provider_stat_name text,
  stat_origin text not null default 'provider_reported',
  updated_at timestamptz not null default now(),
  constraint team_match_stats_origin_check check (stat_origin = 'provider_reported'),
  constraint team_match_stats_key_check check (stat_key ~ '^[a-z][a-z0-9_]{0,62}$'),
  constraint team_match_stats_key unique (match_id, club_id, source_id, stat_key)
);
create index team_match_stats_club_idx on public.team_match_stats(club_id);
create index team_match_stats_source_idx on public.team_match_stats(source_id);
create index team_match_stats_run_idx on public.team_match_stats(run_id) where run_id is not null;

do $$
declare t text;
begin
  foreach t in array array['player_team_history','lineup_entries','match_events','player_match_stats','team_match_stats']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy %I on public.%I as permissive for select to authenticated using ((select private.is_vel_staff()))', 'vel_staff_read_'||t, t);
  end loop;
end $$;

-- Erasure safety: when a player row is deleted (erase_player or any other delete) the source ids that pointed to it are
-- remembered here (ids only, no personal data), so the next import from that source does not silently recreate the person.
-- An admin can delete a row to allow the record to be imported again.
-- The trigger function is SECURITY DEFINER because staff (editors) may delete players directly and have no access to this table.
create table public.source_ingest_suppressions (
  id uuid primary key default gen_random_uuid(),
  source_id uuid not null references public.data_sources(id) on delete cascade,
  entity_type text not null,
  external_id text not null,
  reason text not null default 'player_deleted',
  created_at timestamptz not null default now(),
  constraint source_ingest_suppressions_type_check check (entity_type in ('player')),
  constraint source_ingest_suppressions_key unique (source_id, entity_type, external_id)
);
alter table public.source_ingest_suppressions enable row level security;
revoke all on public.source_ingest_suppressions from public, anon, authenticated;
grant select, delete on public.source_ingest_suppressions to authenticated;
create policy vel_staff_read_source_ingest_suppressions on public.source_ingest_suppressions as permissive for select to authenticated using ((select private.is_vel_staff()));
create policy vel_admin_delete_source_ingest_suppressions on public.source_ingest_suppressions as permissive for delete to authenticated using ((select private.is_vel_admin()));

create or replace function private.remember_deleted_player_links()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  insert into public.source_ingest_suppressions(source_id, entity_type, external_id)
  select l.source_id, 'player', l.external_id from public.source_entity_links l where l.player_id = old.id
  on conflict do nothing;
  return old;
end;
$function$;
revoke all on function private.remember_deleted_player_links() from public, anon, authenticated;
create trigger players_remember_source_links before delete on public.players for each row execute function private.remember_deleted_player_links();

create or replace function private.ingest_is_suppressed(p_source uuid, p_external text)
 returns boolean
 language sql
 stable
 set search_path to ''
as $function$
  select exists (select 1 from public.source_ingest_suppressions s where s.source_id = p_source and s.entity_type = 'player' and s.external_id = p_external);
$function$;
revoke all on function private.ingest_is_suppressed(uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- ingestion (back office only)

create or replace function private.ingest_resolve(p_source uuid, p_type text, p_external text)
 returns uuid
 language sql
 stable
 set search_path to ''
as $function$
  select coalesce(l.player_id, l.club_id, l.team_id, l.competition_id, l.season_id, l.match_id)
  from public.source_entity_links l
  where l.source_id = p_source and l.entity_type = p_type and l.external_id = p_external and l.link_status <> 'rejected';
$function$;

-- Stores a source value when it differs from the latest value that same source gave for the field. Returns true when stored.
create or replace function private.ingest_field_value(p_source uuid, p_run uuid, p_type text, p_entity uuid, p_field text, p_value jsonb)
 returns boolean
 language plpgsql
 set search_path to ''
as $function$
declare v_last jsonb;
begin
  if p_value is null or p_value = 'null'::jsonb then return false; end if;
  select c.field_value into v_last from public.current_source_field_values c
   where c.entity_type = p_type and c.entity_key = p_entity and c.field_name = p_field and c.source_id = p_source;
  if v_last is not distinct from p_value then return false; end if;
  insert into public.source_field_values(source_id, run_id, entity_type, player_id, club_id, competition_id, match_id, field_name, field_value)
  values (p_source, p_run, p_type,
          case when p_type = 'player' then p_entity end, case when p_type = 'club' then p_entity end,
          case when p_type = 'competition' then p_entity end, case when p_type = 'match' then p_entity end,
          p_field, p_value);
  return true;
end;
$function$;

create or replace function private.record_failed_ingestion(p_source_key text, p_message text, p_payload_sha256 text default null)
 returns uuid
 language plpgsql
 set search_path to ''
as $function$
declare v_source uuid; v_run uuid;
begin
  select id into v_source from public.data_sources where source_key = p_source_key;
  if v_source is null then raise exception 'Unknown data source %', p_source_key using errcode = '22023'; end if;
  insert into public.ingestion_runs(source_id, status, finished_at, payload_sha256, summary)
  values (v_source, 'failed', now(), p_payload_sha256, left(p_message, 1000)) returning id into v_run;
  return v_run;
end;
$function$;

create or replace function private.ingest_batch(p_source_key text, p_batch jsonb)
 returns jsonb
 language plpgsql
 set search_path to ''
as $function$
declare
  v_source public.data_sources%rowtype;
  v_run uuid;
  v_recv integer := 0; v_new integer := 0; v_upd integer := 0; v_same integer := 0; v_rej integer := 0;
  v_conflicts integer := 0;
  rec jsonb;
  v_id uuid; v_other uuid; v_cnt integer; v_ins boolean; v_dob date;
  v_match uuid; v_player uuid; v_club uuid; v_related uuid;
  v_name text; v_norm text; v_country text; v_status text;
  v_section text;
  v_ref text;
begin
  select * into v_source from public.data_sources where source_key = p_source_key;
  if v_source.id is null then raise exception 'Unknown data source %', p_source_key using errcode = '22023'; end if;
  if v_source.integration_status not in ('connected_manual','connected_scheduled') then
    raise exception 'Data source % is not marked as connected (status: %)', p_source_key, v_source.integration_status using errcode = '55000';
  end if;
  if p_batch is null or jsonb_typeof(p_batch) <> 'object' then
    raise exception 'The batch must be a JSON object' using errcode = '22023';
  end if;
  foreach v_section in array array['competitions','seasons','competition_seasons','clubs','players','matches','lineups','events','player_stats','team_stats','team_history'] loop
    if p_batch ? v_section and jsonb_typeof(p_batch -> v_section) <> 'array' then
      raise exception 'Batch section % must be an array', v_section using errcode = '22023';
    end if;
  end loop;

  insert into public.ingestion_runs(source_id, payload_sha256) values (v_source.id, p_batch #>> '{run,payload_sha256}') returning id into v_run;

  -- competitions
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'competitions', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_ref := rec ->> 'ext_id'; v_name := nullif(btrim(rec ->> 'name'), '');
      if v_ref is null or v_name is null then raise exception 'competition needs ext_id and name'; end if;
      v_id := private.ingest_resolve(v_source.id, 'competition', v_ref);
      if v_id is null then
        v_norm := private.normalize_person_name(v_name); v_country := nullif(btrim(rec ->> 'country_name'), '');
        select count(*), min(c.id::text)::uuid into v_cnt, v_id from public.competitions c
         where private.normalize_person_name(c.name) = v_norm and (c.country is null or v_country is null or private.normalize_person_name(c.country) = private.normalize_person_name(v_country));
        if v_cnt = 1 then
          insert into public.source_entity_links(source_id, entity_type, external_id, competition_id, link_status, confidence, evidence)
          values (v_source.id, 'competition', v_ref, v_id, 'auto_probable', 0.8, jsonb_build_object('rule','normalized_name_and_country'));
          v_same := v_same + 1;
        else
          if v_cnt > 1 then
            insert into public.ingestion_errors(run_id, severity, record_type, external_ref, error_message) values (v_run, 'warning', 'competition', v_ref, 'Several existing competitions match by name; a new one was created for review.');
          end if;
          insert into public.competitions(name, country, competition_type) values (v_name, v_country, nullif(rec ->> 'competition_type','')) returning id into v_id;
          insert into public.competition_details(competition_id, gender, age_group, is_international)
          values (v_id, coalesce(nullif(rec ->> 'gender',''), 'unknown'), coalesce(nullif(btrim(rec ->> 'age_group'),''), 'senior'), coalesce((rec ->> 'is_international')::boolean, false));
          insert into public.source_entity_links(source_id, entity_type, external_id, competition_id, link_status, is_origin)
          values (v_source.id, 'competition', v_ref, v_id, 'auto_new', true);
          v_new := v_new + 1;
        end if;
      else v_same := v_same + 1; end if;
      perform private.ingest_field_value(v_source.id, v_run, 'competition', v_id, 'name', to_jsonb(v_name));
      perform private.ingest_field_value(v_source.id, v_run, 'competition', v_id, 'country_name', to_jsonb(rec ->> 'country_name'));
      perform private.ingest_field_value(v_source.id, v_run, 'competition', v_id, 'gender', to_jsonb(rec ->> 'gender'));
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'competition', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  -- seasons (shared across competitions: matched by exact name)
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'seasons', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_ref := rec ->> 'ext_id'; v_name := nullif(btrim(rec ->> 'name'), '');
      if v_ref is null or v_name is null then raise exception 'season needs ext_id and name'; end if;
      if private.ingest_resolve(v_source.id, 'season', v_ref) is not null then v_same := v_same + 1; continue; end if;
      select id into v_id from public.seasons where name = v_name;
      if v_id is not null then
        insert into public.source_entity_links(source_id, entity_type, external_id, season_id, link_status, confidence, evidence)
        values (v_source.id, 'season', v_ref, v_id, 'auto_exact', 1, jsonb_build_object('rule','exact_name'));
        v_same := v_same + 1;
      else
        insert into public.seasons(name, start_date, end_date) values (v_name, (rec ->> 'start_date')::date, (rec ->> 'end_date')::date) returning id into v_id;
        insert into public.source_entity_links(source_id, entity_type, external_id, season_id, link_status, is_origin) values (v_source.id, 'season', v_ref, v_id, 'auto_new', true);
        v_new := v_new + 1;
      end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'season', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'competition_seasons', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_id := private.ingest_resolve(v_source.id, 'competition', rec ->> 'competition_ext_id');
      v_other := private.ingest_resolve(v_source.id, 'season', rec ->> 'season_ext_id');
      if v_id is null or v_other is null then raise exception 'unknown competition or season reference'; end if;
      insert into public.competition_seasons(competition_id, season_id) values (v_id, v_other) on conflict do nothing;
      if found then v_new := v_new + 1; else v_same := v_same + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'competition_season', rec ->> 'competition_ext_id', sqlerrm, rec);
    end;
  end loop;

  -- clubs (national teams and clubs)
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'clubs', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_ref := rec ->> 'ext_id'; v_name := nullif(btrim(rec ->> 'name'), '');
      if v_ref is null or v_name is null then raise exception 'club needs ext_id and name'; end if;
      v_id := private.ingest_resolve(v_source.id, 'club', v_ref);
      if v_id is null then
        v_norm := private.normalize_person_name(v_name); v_country := nullif(btrim(rec ->> 'country_name'), '');
        select count(*), min(c.id::text)::uuid into v_cnt, v_id from public.clubs c
         where private.normalize_person_name(c.name) = v_norm and (c.country is null or v_country is null or private.normalize_person_name(c.country) = private.normalize_person_name(v_country));
        if v_cnt = 1 then
          insert into public.source_entity_links(source_id, entity_type, external_id, club_id, link_status, confidence, evidence)
          values (v_source.id, 'club', v_ref, v_id, 'auto_probable', 0.8, jsonb_build_object('rule','normalized_name_and_country'));
          v_same := v_same + 1;
        else
          if v_cnt > 1 then
            insert into public.ingestion_errors(run_id, severity, record_type, external_ref, error_message) values (v_run, 'warning', 'club', v_ref, 'Several existing clubs match by name; a new one was created for review.');
          end if;
          insert into public.clubs(name, country) values (v_name, v_country) returning id into v_id;
          insert into public.club_details(club_id, club_type) values (v_id, coalesce(nullif(rec ->> 'club_type',''), 'unknown'));
          insert into public.source_entity_links(source_id, entity_type, external_id, club_id, link_status, is_origin) values (v_source.id, 'club', v_ref, v_id, 'auto_new', true);
          v_new := v_new + 1;
        end if;
      else v_same := v_same + 1; end if;
      perform private.ingest_field_value(v_source.id, v_run, 'club', v_id, 'name', to_jsonb(v_name));
      perform private.ingest_field_value(v_source.id, v_run, 'club', v_id, 'country_name', to_jsonb(rec ->> 'country_name'));
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'club', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  -- players
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'players', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_ref := rec ->> 'ext_id'; v_name := nullif(btrim(rec ->> 'full_name'), '');
      if v_ref is null or v_name is null then raise exception 'player needs ext_id and full_name'; end if;
      if private.ingest_is_suppressed(v_source.id, v_ref) then
        v_same := v_same + 1;
        insert into public.ingestion_errors(run_id, severity, record_type, external_ref, error_message) values (v_run, 'warning', 'player', v_ref, 'Player was deleted earlier; not re-imported (see source_ingest_suppressions).');
        continue;
      end if;
      v_dob := nullif(rec ->> 'date_of_birth', '')::date;
      v_id := private.ingest_resolve(v_source.id, 'player', v_ref);
      if v_id is null then
        v_norm := private.normalize_person_name(v_name);
        select count(*), min(p.id::text)::uuid into v_cnt, v_other from public.players p
         where v_dob is not null and private.normalize_person_name(p.full_name) = v_norm
           and (p.date_of_birth = v_dob or exists (select 1 from public.current_source_field_values c where c.entity_type = 'player' and c.entity_key = p.id and c.field_name = 'date_of_birth' and c.field_value = to_jsonb(v_dob::text)));
        if v_cnt = 1 then
          v_id := v_other;
          insert into public.source_entity_links(source_id, entity_type, external_id, player_id, link_status, confidence, evidence)
          values (v_source.id, 'player', v_ref, v_id, 'auto_exact', 1, jsonb_build_object('rule','normalized_name_and_date_of_birth'));
          v_same := v_same + 1;
        else
          insert into public.players(full_name) values (v_name) returning id into v_id;
          insert into public.source_entity_links(source_id, entity_type, external_id, player_id, link_status, is_origin) values (v_source.id, 'player', v_ref, v_id, 'auto_new', true);
          insert into public.player_identity_candidates(link_id, candidate_player_id, reason, confidence)
          select l.id, p.id, case when v_cnt > 1 then 'multiple_exact_matches' else 'same_normalized_name' end, case when v_cnt > 1 then 0.9 else 0.5 end
          from public.source_entity_links l, public.players p
          where l.source_id = v_source.id and l.entity_type = 'player' and l.external_id = v_ref and p.id <> v_id
            and private.normalize_person_name(p.full_name) = v_norm
            and (v_dob is null or p.date_of_birth is null or p.date_of_birth = v_dob)
          on conflict do nothing;
          v_new := v_new + 1;
        end if;
      else v_same := v_same + 1; end if;
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'full_name', to_jsonb(v_name));
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'date_of_birth', to_jsonb(v_dob::text));
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'nationality', to_jsonb(nullif(rec ->> 'nationality','')));
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'main_position', to_jsonb(nullif(rec ->> 'main_position','')));
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'preferred_foot', to_jsonb(nullif(rec ->> 'preferred_foot','')));
      perform private.ingest_field_value(v_source.id, v_run, 'player', v_id, 'height_cm', case when rec ? 'height_cm' then rec -> 'height_cm' end);
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'player', rec ->> 'ext_id', sqlerrm, rec - 'date_of_birth');
    end;
  end loop;

  -- matches (linked by external id only; never matched by guesswork)
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'matches', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_ref := rec ->> 'ext_id';
      if v_ref is null then raise exception 'match needs ext_id'; end if;
      v_status := coalesce(nullif(rec ->> 'status',''), 'scheduled');
      v_id := private.ingest_resolve(v_source.id, 'match', v_ref);
      if v_id is null then
        insert into public.matches(home_club_id, away_club_id, competition_id, season_id, match_date, home_score, away_score, age_category, match_status)
        values (private.ingest_resolve(v_source.id, 'club', rec ->> 'home_club_ext_id'), private.ingest_resolve(v_source.id, 'club', rec ->> 'away_club_ext_id'),
                private.ingest_resolve(v_source.id, 'competition', rec ->> 'competition_ext_id'), private.ingest_resolve(v_source.id, 'season', rec ->> 'season_ext_id'),
                nullif(rec ->> 'match_date','')::timestamptz, (rec ->> 'home_score')::smallint, (rec ->> 'away_score')::smallint, nullif(rec ->> 'age_category',''), v_status)
        returning id into v_id;
        insert into public.source_entity_links(source_id, entity_type, external_id, match_id, link_status, is_origin) values (v_source.id, 'match', v_ref, v_id, 'auto_new', true);
        v_new := v_new + 1;
      else v_same := v_same + 1; end if;
      perform private.ingest_field_value(v_source.id, v_run, 'match', v_id, 'home_score', case when rec ? 'home_score' then rec -> 'home_score' end);
      perform private.ingest_field_value(v_source.id, v_run, 'match', v_id, 'away_score', case when rec ? 'away_score' then rec -> 'away_score' end);
      perform private.ingest_field_value(v_source.id, v_run, 'match', v_id, 'match_date', to_jsonb(nullif(rec ->> 'match_date','')));
      perform private.ingest_field_value(v_source.id, v_run, 'match', v_id, 'match_status', to_jsonb(v_status));
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'match', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  -- lineups
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'lineups', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_match := private.ingest_resolve(v_source.id, 'match', rec ->> 'match_ext_id');
      v_player := private.ingest_resolve(v_source.id, 'player', rec ->> 'player_ext_id');
      v_club := private.ingest_resolve(v_source.id, 'club', rec ->> 'club_ext_id');
      if v_player is null and private.ingest_is_suppressed(v_source.id, rec ->> 'player_ext_id') then v_same := v_same + 1; continue; end if;
      if v_match is null or v_player is null then raise exception 'unknown match or player reference'; end if;
      v_ins := null;
      insert into public.lineup_entries(match_id, player_id, club_id, source_id, run_id, is_starter, shirt_number, position_label, minutes_played)
      values (v_match, v_player, v_club, v_source.id, v_run, coalesce((rec ->> 'is_starter')::boolean, false), (rec ->> 'shirt_number')::smallint, nullif(rec ->> 'position',''), (rec ->> 'minutes_played')::smallint)
      on conflict (match_id, player_id, source_id) do update
        set club_id = excluded.club_id, is_starter = excluded.is_starter, shirt_number = excluded.shirt_number, position_label = excluded.position_label,
            minutes_played = excluded.minutes_played, run_id = excluded.run_id, updated_at = now()
        where (public.lineup_entries.club_id, public.lineup_entries.is_starter, public.lineup_entries.shirt_number, public.lineup_entries.position_label, public.lineup_entries.minutes_played)
              is distinct from (excluded.club_id, excluded.is_starter, excluded.shirt_number, excluded.position_label, excluded.minutes_played)
      returning (xmax = 0) into v_ins;
      if v_ins is null then v_same := v_same + 1; elsif v_ins then v_new := v_new + 1; else v_upd := v_upd + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'lineup', rec ->> 'match_ext_id', sqlerrm, rec);
    end;
  end loop;

  -- events (goals, cards, substitutions reported by the source)
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'events', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_match := private.ingest_resolve(v_source.id, 'match', rec ->> 'match_ext_id');
      if v_match is null then raise exception 'unknown match reference'; end if;
      v_player := private.ingest_resolve(v_source.id, 'player', rec ->> 'player_ext_id');
      v_related := private.ingest_resolve(v_source.id, 'player', rec ->> 'related_player_ext_id');
      v_club := private.ingest_resolve(v_source.id, 'club', rec ->> 'club_ext_id');
      insert into public.match_events(match_id, source_id, run_id, source_event_ref, event_type, period, minute, second, player_id, related_player_id, club_id, detail)
      values (v_match, v_source.id, v_run, rec ->> 'ext_id', rec ->> 'event_type', (rec ->> 'period')::smallint, (rec ->> 'minute')::smallint, (rec ->> 'second')::smallint, v_player, v_related, v_club, nullif(rec ->> 'detail',''))
      on conflict (source_id, match_id, source_event_ref) do nothing;
      if found then v_new := v_new + 1; else v_same := v_same + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'event', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  -- provider statistics (never computed here)
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'player_stats', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_match := private.ingest_resolve(v_source.id, 'match', rec ->> 'match_ext_id');
      v_player := private.ingest_resolve(v_source.id, 'player', rec ->> 'player_ext_id');
      if v_player is null and private.ingest_is_suppressed(v_source.id, rec ->> 'player_ext_id') then v_same := v_same + 1; continue; end if;
      if v_match is null or v_player is null then raise exception 'unknown match or player reference'; end if;
      v_ins := null;
      insert into public.player_match_stats(match_id, player_id, source_id, run_id, stat_key, stat_value, unit, provider_stat_name)
      values (v_match, v_player, v_source.id, v_run, rec ->> 'stat_key', (rec ->> 'value')::numeric, nullif(rec ->> 'unit',''), nullif(rec ->> 'provider_stat_name',''))
      on conflict (match_id, player_id, source_id, stat_key) do update set stat_value = excluded.stat_value, unit = excluded.unit, provider_stat_name = excluded.provider_stat_name, run_id = excluded.run_id, updated_at = now()
        where public.player_match_stats.stat_value is distinct from excluded.stat_value
      returning (xmax = 0) into v_ins;
      if v_ins is null then v_same := v_same + 1; elsif v_ins then v_new := v_new + 1; else v_upd := v_upd + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'player_stat', rec ->> 'match_ext_id', sqlerrm, rec);
    end;
  end loop;

  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'team_stats', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_match := private.ingest_resolve(v_source.id, 'match', rec ->> 'match_ext_id');
      v_club := private.ingest_resolve(v_source.id, 'club', rec ->> 'club_ext_id');
      if v_match is null or v_club is null then raise exception 'unknown match or club reference'; end if;
      v_ins := null;
      insert into public.team_match_stats(match_id, club_id, source_id, run_id, stat_key, stat_value, unit, provider_stat_name)
      values (v_match, v_club, v_source.id, v_run, rec ->> 'stat_key', (rec ->> 'value')::numeric, nullif(rec ->> 'unit',''), nullif(rec ->> 'provider_stat_name',''))
      on conflict (match_id, club_id, source_id, stat_key) do update set stat_value = excluded.stat_value, unit = excluded.unit, provider_stat_name = excluded.provider_stat_name, run_id = excluded.run_id, updated_at = now()
        where public.team_match_stats.stat_value is distinct from excluded.stat_value
      returning (xmax = 0) into v_ins;
      if v_ins is null then v_same := v_same + 1; elsif v_ins then v_new := v_new + 1; else v_upd := v_upd + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'team_stat', rec ->> 'match_ext_id', sqlerrm, rec);
    end;
  end loop;

  -- career history
  for rec in select * from jsonb_array_elements(coalesce(p_batch -> 'team_history', '[]')) loop
    v_recv := v_recv + 1;
    begin
      v_player := private.ingest_resolve(v_source.id, 'player', rec ->> 'player_ext_id');
      v_club := private.ingest_resolve(v_source.id, 'club', rec ->> 'club_ext_id');
      if v_player is null and private.ingest_is_suppressed(v_source.id, rec ->> 'player_ext_id') then v_same := v_same + 1; continue; end if;
      if v_player is null or v_club is null then raise exception 'unknown player or club reference'; end if;
      insert into public.player_team_history(player_id, club_id, season_id, start_date, end_date, move_type, source_id, source_record_ref)
      values (v_player, v_club, private.ingest_resolve(v_source.id, 'season', rec ->> 'season_ext_id'), nullif(rec ->> 'start_date','')::date, nullif(rec ->> 'end_date','')::date, coalesce(nullif(rec ->> 'move_type',''), 'unknown'), v_source.id, rec ->> 'ext_id')
      on conflict do nothing;
      if found then v_new := v_new + 1; else v_same := v_same + 1; end if;
    exception when others then
      v_rej := v_rej + 1;
      insert into public.ingestion_errors(run_id, record_type, external_ref, error_message, payload_excerpt) values (v_run, 'team_history', rec ->> 'ext_id', sqlerrm, rec);
    end;
  end loop;

  v_conflicts := private.detect_field_conflicts();

  update public.ingestion_runs
     set status = case when v_rej > 0 then 'partial' else 'succeeded' end, finished_at = now(),
         records_received = v_recv, records_created = v_new, records_updated = v_upd, records_unchanged = v_same, records_rejected = v_rej
   where id = v_run;

  return jsonb_build_object('run_id', v_run, 'received', v_recv, 'created', v_new, 'updated', v_upd, 'unchanged', v_same, 'rejected', v_rej, 'conflicts_opened', v_conflicts);
end;
$function$;

revoke all on function private.ingest_resolve(uuid, text, text) from public, anon, authenticated;
revoke all on function private.ingest_field_value(uuid, uuid, text, uuid, text, jsonb) from public, anon, authenticated;
revoke all on function private.record_failed_ingestion(text, text, text) from public, anon, authenticated;
revoke all on function private.ingest_batch(text, jsonb) from public, anon, authenticated;
