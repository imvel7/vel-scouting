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
