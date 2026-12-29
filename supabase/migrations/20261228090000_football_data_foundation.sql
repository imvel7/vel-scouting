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
