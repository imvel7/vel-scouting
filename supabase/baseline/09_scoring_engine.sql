-- Stage 3 scoring/reporting integrity guards and evaluator comparison (part of migration 20261229090000; the completion and report functions live in 04 and 07).

-- 1. duplicate evaluator guard
create or replace function private.guard_duplicate_evaluator_session()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.player_match_id::text || ':' || new.rubric_version_id::text || ':' || new.evaluator_user_id::text, 0));
  if exists (
    select 1 from public.scouting_sessions s
    where s.player_match_id = new.player_match_id and s.rubric_version_id = new.rubric_version_id
      and s.evaluator_user_id = new.evaluator_user_id and s.id <> new.id
  ) then
    raise exception 'This evaluator already has a session for this player-match and rubric version.' using errcode = '23505';
  end if;
  return new;
end;
$function$;
revoke all on function private.guard_duplicate_evaluator_session() from public, anon, authenticated;
create trigger scouting_sessions_validate_unique_evaluator before insert or update of player_match_id, rubric_version_id, evaluator_user_id on public.scouting_sessions
  for each row execute function private.guard_duplicate_evaluator_session();

-- 2. rubric structure guard (API roles only, like the other guards)
create or replace function private.guard_rubric_structure()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare
  v_version uuid; v_status text; v_in_use boolean; v_old jsonb; v_new jsonb;
begin
  if current_user not in ('authenticated','anon') then
    return coalesce(new, old);
  end if;
  if tg_table_name = 'rubric_versions' then
    if tg_op = 'INSERT' then return new; end if;
    v_version := old.id; v_status := old.status;
  else
    v_version := coalesce(old.rubric_version_id, new.rubric_version_id);
    select rv.status into v_status from public.rubric_versions rv where rv.id = v_version;
  end if;
  select exists (select 1 from public.scouting_sessions s where s.rubric_version_id = v_version) into v_in_use;

  if tg_table_name = 'rubric_versions' then
    if tg_op = 'DELETE' then
      if v_in_use or v_status <> 'draft' then raise exception 'A rubric version that is in use or not a draft cannot be deleted.' using errcode = '55000'; end if;
      return old;
    end if;
    if new.status is distinct from old.status then
      if not private.is_vel_admin() then raise exception 'Only an admin can change the status of a rubric version.' using errcode = '42501'; end if;
      if not ((old.status = 'draft' and new.status in ('pilot','active','retired'))
           or (old.status = 'pilot' and new.status in ('active','retired'))
           or (old.status = 'active' and new.status = 'retired')) then
        raise exception 'Rubric status cannot change from % to %.', old.status, new.status using errcode = '55000';
      end if;
    end if;
    if v_in_use or old.status <> 'draft' then
      v_old := to_jsonb(old) - 'status' - 'published_at' - 'change_summary' - 'updated_at';
      v_new := to_jsonb(new) - 'status' - 'published_at' - 'change_summary' - 'updated_at';
      if v_old is distinct from v_new then
        raise exception 'This rubric version is in use or no longer a draft; its definition cannot be edited. Create a new version instead.' using errcode = '55000';
      end if;
    end if;
    return new;
  end if;

  if v_in_use or v_status is distinct from 'draft' then
    raise exception 'This rubric version is in use or no longer a draft; its categories and criteria cannot be changed. Create a new version instead.' using errcode = '55000';
  end if;
  return coalesce(new, old);
end;
$function$;
revoke all on function private.guard_rubric_structure() from public, anon, authenticated;
create trigger rubric_versions_guard_structure before insert or update or delete on public.rubric_versions for each row execute function private.guard_rubric_structure();
create trigger rubric_categories_guard_structure before insert or update or delete on public.rubric_categories for each row execute function private.guard_rubric_structure();
create trigger rubric_criteria_guard_structure before insert or update or delete on public.rubric_criteria for each row execute function private.guard_rubric_structure();

-- 5. evaluator comparison (read only)
create or replace function private.rater_matrix(p_session_ids uuid[])
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  select coalesce(jsonb_agg(jsonb_build_object(
           'match_id', x.match_id, 'criterion_id', x.criterion_id, 'rater_count', x.rater_count, 'states', x.states,
           'score_min', x.smin, 'score_max', x.smax, 'score_range', case when x.smin is not null then x.smax - x.smin end,
           'applicability_disagreement', x.disagree) order by x.match_id, x.criterion_id), '[]'::jsonb)
  from (
    select s.match_id, cs.criterion_id, count(*) as rater_count,
           jsonb_agg(jsonb_build_object('session_id', s.id, 'evaluator_user_id', s.evaluator_user_id, 'applicability', cs.applicability, 'score', cs.score) order by s.created_at, s.id) as states,
           min(cs.score) filter (where cs.applicability = 'scored') as smin,
           max(cs.score) filter (where cs.applicability = 'scored') as smax,
           count(distinct cs.applicability) > 1 as disagree
    from public.scouting_sessions s join public.criterion_scores cs on cs.session_id = s.id
    where s.id = any(p_session_ids)
    group by s.match_id, cs.criterion_id
    having count(*) >= 2
  ) x;
$function$;
revoke all on function private.rater_matrix(uuid[]) from public, anon, authenticated;
-- invoker rights: RLS still limits what the caller can read; execute is needed because create_scout_report_bundle runs as the caller.
grant execute on function private.rater_matrix(uuid[]) to authenticated;

create or replace function public.session_rater_comparison(p_player_match_id uuid)
 returns jsonb
 language plpgsql
 stable
 set search_path to ''
as $function$
declare v_ids uuid[]; v_evaluators integer;
begin
  if auth.uid() is null or not private.is_vel_staff() then
    raise exception 'Only Vel Scouting staff can compare evaluator sessions.' using errcode = '42501';
  end if;
  select array_agg(s.id), count(distinct s.evaluator_user_id) into v_ids, v_evaluators
  from public.scouting_sessions s where s.player_match_id = p_player_match_id and s.status in ('completed','locked');
  return jsonb_build_object(
    'player_match_id', p_player_match_id, 'sessions_considered', coalesce(cardinality(v_ids), 0), 'distinct_evaluators', coalesce(v_evaluators, 0),
    'reliability_evidence_status', case when coalesce(v_evaluators, 0) < 2 then 'single_evaluator' when v_evaluators = 2 then 'two_evaluators_operational_rehearsal_only' else 'three_or_more_evaluators_no_statistic_computed' end,
    'note', 'Differences only. No agreement statistic or threshold is computed; a reliability claim needs at least three independent evaluators in a proper study.',
    'rows', case when v_ids is null then '[]'::jsonb else private.rater_matrix(v_ids) end);
end;
$function$;
revoke all on function public.session_rater_comparison(uuid) from public, anon;
grant execute on function public.session_rater_comparison(uuid) to authenticated;

