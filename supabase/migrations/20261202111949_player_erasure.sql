-- Player erasure (ROADMAP §37, §44). One admin-only function removes a player and everything that identifies them
-- (reports, report versions, report/session links, sessions, scores, observations, session videos, player-match links).
-- Matches, clubs, videos and rubrics are shared records and stay. A data-less row in player_erasure_log records that it happened.
-- The history guards stay in force for everyone else: only this SECURITY DEFINER function can lift them, and only while
-- running as the function owner (current_user not an API role) with the transaction-local flag vel.erasure = 'on'.
--
-- Rollback:
--   DROP FUNCTION IF EXISTS public.erase_player(uuid, text);
--   DROP TABLE IF EXISTS public.player_erasure_log;
--   restore the previous bodies of the five guard functions from 20261124071112_protect_report_history.sql /
--   20261121080628_enforce_scouting_session_immutability.sql (or supabase/baseline/04_functions.sql before this change),
--   then DROP FUNCTION IF EXISTS private.erasure_active();

create or replace function private.erasure_active()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user not in ('authenticated','anon')
     and coalesce(current_setting('vel.erasure', true), '') = 'on'
$$;
revoke all on function private.erasure_active() from public, anon;
grant execute on function private.erasure_active() to authenticated;

create table public.player_erasure_log (
  id uuid primary key default gen_random_uuid(),
  erased_at timestamptz not null default now(),
  erased_by uuid references auth.users(id) on delete set null,
  reports_deleted integer not null,
  sessions_deleted integer not null,
  observations_deleted integer not null,
  player_matches_deleted integer not null
);
alter table public.player_erasure_log enable row level security;
create policy vel_admin_read_erasure_log on public.player_erasure_log as permissive for select to authenticated
  using ((select private.is_vel_admin()));
grant select on public.player_erasure_log to authenticated;

create or replace function private.guard_report_sessions_history()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare
  v_report_id uuid;
  v_status text;
begin
  if tg_op = 'UPDATE' then
    raise exception 'Report-session links cannot be edited.' using errcode = '55000';
  end if;
  v_report_id := case when tg_op = 'INSERT' then new.report_id else old.report_id end;
  select r.report_status into v_status from public.scout_reports r where r.id = v_report_id;
  if v_status is not null and v_status <> 'draft' and not (tg_op = 'DELETE' and private.erasure_active()) then
    raise exception 'Sessions supporting a report that left draft cannot be added or removed.'
      using errcode = '55000';
  end if;
  return case when tg_op = 'INSERT' then new else old end;
end;
$function$;

create or replace function private.guard_report_versions_history()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare
  v_status text;
begin
  if tg_op = 'UPDATE' then
    raise exception 'Report versions are append-only; add a new version instead of editing one.'
      using errcode = '55000';
  end if;
  select r.report_status into v_status from public.scout_reports r where r.id = old.report_id;
  if v_status is not null and v_status <> 'draft' and not private.erasure_active() then
    raise exception 'Versions of a report that left draft cannot be deleted.'
      using errcode = '55000';
  end if;
  return old;
end;
$function$;

create or replace function private.guard_scout_report_history()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare
  v_player_exists boolean;
begin
  if tg_op = 'DELETE' then
    select exists (select 1 from public.players p where p.id = old.player_id) into v_player_exists;
    if old.report_status <> 'draft' and v_player_exists and not private.erasure_active() then
      raise exception 'Only draft reports can be deleted. Archive a published report instead.'
        using errcode = '55000';
    end if;
    return old;
  end if;

  if new.player_id is distinct from old.player_id
     or new.methodology_version is distinct from old.methodology_version
     or new.evidence_grade is distinct from old.evidence_grade
     or new.general_rating is distinct from old.general_rating
     or new.created_at is distinct from old.created_at
     or (new.created_by is distinct from old.created_by and new.created_by is not null) then
    raise exception 'Player, methodology version, evidence grade, general rating and creation fields of a report cannot be changed. Create a new report instead.'
      using errcode = '55000';
  end if;

  if new.report_status is distinct from old.report_status then
    if not (
         (old.report_status = 'draft'     and new.report_status in ('review','archived'))
      or (old.report_status = 'review'    and new.report_status in ('draft','published','archived'))
      or (old.report_status = 'published' and new.report_status = 'archived')
    ) then
      raise exception 'Report status change % -> % is not allowed.', old.report_status, new.report_status
        using errcode = '55000';
    end if;

    if new.report_status in ('published','archived')
       and current_user in ('authenticated','anon')
       and not private.is_vel_admin() then
      raise exception 'Only an admin can publish or archive a report.'
        using errcode = '42501';
    end if;

    if new.report_status = 'published' and new.evidence_grade is null then
      raise exception 'A report without an evidence grade cannot be published.'
        using errcode = '55000';
    end if;
  end if;

  if old.report_status <> 'draft'
     and (new.report_date is distinct from old.report_date
       or new.main_role is distinct from old.main_role
       or new.alternative_roles is distinct from old.alternative_roles
       or new.strengths is distinct from old.strengths
       or new.development_areas is distinct from old.development_areas
       or new.final_verdict is distinct from old.final_verdict) then
    raise exception 'The content of a report that left draft cannot be edited.'
      using errcode = '55000';
  end if;

  return new;
end;
$function$;

create or replace function private.guard_scouting_session_changes()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
DECLARE
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status IN ('completed', 'locked') AND NOT private.erasure_active() THEN
      RAISE EXCEPTION 'Scouting session % is % and read-only; DELETE is not allowed.', OLD.id, OLD.status
        USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN OLD;
  END IF;

  IF OLD.status = 'locked' THEN
    RAISE EXCEPTION 'Scouting session % is locked and read-only; UPDATE is not allowed.', OLD.id
      USING ERRCODE = 'integrity_constraint_violation';
  END IF;

  IF OLD.status = 'completed' THEN
    v_old := to_jsonb(OLD) - 'updated_at';
    v_new := to_jsonb(NEW) - 'updated_at';

    IF NEW.status = 'in_review' THEN
      IF (v_old - 'status' - 'completed_at') IS DISTINCT FROM (v_new - 'status' - 'completed_at') THEN
        RAISE EXCEPTION 'Scouting session % is completed and read-only; reopening may only change status and completed_at.', OLD.id
          USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    ELSIF NEW.status = 'locked' THEN
      IF (v_old - 'status') IS DISTINCT FROM (v_new - 'status') THEN
        RAISE EXCEPTION 'Scouting session % is completed and read-only; locking may only change status.', OLD.id
          USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    ELSE
      RAISE EXCEPTION 'Scouting session % is completed and read-only; it can only move to in_review or locked.', OLD.id
        USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

create or replace function private.guard_scouting_session_children()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
DECLARE
  v_ids uuid[];
  v_id uuid;
  v_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_ids := ARRAY[NEW.session_id];
  ELSIF TG_OP = 'DELETE' THEN
    v_ids := ARRAY[OLD.session_id];
  ELSE
    v_ids := ARRAY[OLD.session_id, NEW.session_id];
  END IF;

  FOREACH v_id IN ARRAY v_ids LOOP
    CONTINUE WHEN v_id IS NULL;
    SELECT s.status INTO v_status FROM public.scouting_sessions s WHERE s.id = v_id FOR SHARE;
    IF v_status IN ('completed', 'locked') AND NOT (TG_OP = 'DELETE' AND private.erasure_active()) THEN
      RAISE EXCEPTION 'Scouting session % is % and read-only; % on % is not allowed. Reopen the session to in_review first.', v_id, v_status, TG_OP, TG_TABLE_NAME
        USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END LOOP;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

create or replace function public.erase_player(p_player_id uuid, p_confirm_name text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_name text;
  v_reports integer;
  v_sessions integer;
  v_obs integer;
  v_pm integer;
begin
  if auth.uid() is null or not private.is_vel_admin() then
    raise exception 'Only an admin can erase a player.' using errcode = '42501';
  end if;
  select full_name into v_name from public.players where id = p_player_id;
  if v_name is null then
    raise exception 'Player not found.' using errcode = '22023';
  end if;
  if p_confirm_name is distinct from v_name then
    raise exception 'The confirmation name does not match the player name.' using errcode = '22023';
  end if;

  select count(*) into v_reports from public.scout_reports where player_id = p_player_id;
  select count(*) into v_sessions from public.scouting_sessions where player_id = p_player_id;
  select count(*) into v_pm from public.player_matches where player_id = p_player_id;
  select count(*) into v_obs from public.observations o
    where o.player_match_id in (select id from public.player_matches where player_id = p_player_id)
       or o.session_id in (select id from public.scouting_sessions where player_id = p_player_id);

  perform set_config('vel.erasure', 'on', true);

  delete from public.report_versions where report_id in (select id from public.scout_reports where player_id = p_player_id);
  delete from public.scout_report_sessions where player_id = p_player_id;
  delete from public.scout_reports where player_id = p_player_id;
  delete from public.observations o
    where o.player_match_id in (select id from public.player_matches where player_id = p_player_id)
       or o.session_id in (select id from public.scouting_sessions where player_id = p_player_id);
  delete from public.criterion_scores where session_id in (select id from public.scouting_sessions where player_id = p_player_id);
  delete from public.scouting_session_videos where session_id in (select id from public.scouting_sessions where player_id = p_player_id);
  delete from public.scouting_sessions where player_id = p_player_id;
  delete from public.player_matches where player_id = p_player_id;
  delete from public.players where id = p_player_id;

  perform set_config('vel.erasure', 'off', true);

  insert into public.player_erasure_log(erased_by, reports_deleted, sessions_deleted, observations_deleted, player_matches_deleted)
    values (auth.uid(), v_reports, v_sessions, v_obs, v_pm);

  return jsonb_build_object('reports_deleted', v_reports, 'sessions_deleted', v_sessions,
                            'observations_deleted', v_obs, 'player_matches_deleted', v_pm);
end;
$function$;

revoke all on function public.erase_player(uuid, text) from public, anon;
grant execute on function public.erase_player(uuid, text) to authenticated;
