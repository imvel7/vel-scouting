CREATE OR REPLACE FUNCTION public.create_scout_report_bundle(p_player_id uuid, p_report_date date, p_methodology_version text, p_main_role text, p_alternative_roles text[], p_main_role_evidence text, p_strengths text, p_development_areas text, p_final_verdict text, p_full_match_review_confirmed boolean, p_session_ids uuid[], p_snapshot jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid;
  v_report_id uuid;
  v_rubric_version_id uuid;
  v_session_count integer;
  v_valid_session_count integer;
  v_match_count integer;
  v_score_count integer;
  v_full_match_count integer := 0;
  v_has_clip_sources boolean := false;
  v_evidence_grade text;
  v_general_rating numeric(4,2);
  v_category_metrics jsonb;
  v_category_count integer := 0;
  v_all_areas_eligible boolean := false;
  v_snapshot jsonb;
  v_observations jsonb;
  v_observation_counts jsonb;
  v_rubric jsonb;
  v_rubric_status text;
  v_rubric_cats jsonb;
  v_rubric_crit jsonb;
  v_sessions jsonb;
  v_scores jsonb;
  v_rater jsonb;
  v_evaluators integer;
  v_support jsonb;
  v_limitations jsonb := '[]'::jsonb;
  v_ne integer;
  v_na integer;
  v_weak jsonb;
begin
  v_user_id := auth.uid();
  if v_user_id is null then raise exception 'Authentication is required to create a scout report.'; end if;
  if not private.is_vel_staff() then raise exception 'Only Vel Scouting staff can create scout reports.'; end if;
  if p_player_id is null or p_report_date is null then raise exception 'Player and report date are required.'; end if;
  if nullif(btrim(coalesce(p_methodology_version, '')), '') is null then raise exception 'Methodology version is required.'; end if;
  if p_session_ids is null or cardinality(p_session_ids) < 1 then raise exception 'At least one scouting session must support the report.'; end if;

  select count(*), count(distinct s.id), count(distinct s.rubric_version_id), min(s.rubric_version_id::text)::uuid
    into v_session_count, v_valid_session_count, v_match_count, v_rubric_version_id
  from unnest(p_session_ids) as chosen(session_id)
  left join public.scouting_sessions s on s.id = chosen.session_id and s.player_id = p_player_id;

  if v_valid_session_count <> cardinality(p_session_ids) then raise exception 'Every selected session must belong to the report player.'; end if;

  -- Only finished work may feed a report: the multi-match wrapper already required this, the direct (single-session) path did not.
  if exists (
    select 1 from public.scouting_sessions s
    where s.id = any(p_session_ids) and s.player_id = p_player_id and s.status not in ('completed','locked')
  ) then
    raise exception 'Every selected session must be completed or locked before it can support a report.' using errcode = '22023';
  end if;
  if v_session_count <> v_valid_session_count then raise exception 'Duplicate or invalid scouting session identifiers were supplied.'; end if;
  if v_match_count <> 1 then raise exception 'All selected sessions must use the same rubric version.'; end if;

  select count(distinct s.match_id) into v_match_count
  from public.scouting_sessions s where s.id = any(p_session_ids) and s.player_id = p_player_id;
  if v_match_count < 1 then raise exception 'Selected sessions do not contain a valid match sample.'; end if;

  if (nullif(btrim(coalesce(p_main_role, '')), '') is not null or coalesce(cardinality(p_alternative_roles), 0) > 0)
     and (v_match_count < 3 or char_length(btrim(coalesce(p_main_role_evidence, ''))) < 50) then
    raise exception 'Role conclusions require at least three separate matches and a role-evidence note of at least 50 characters.';
  end if;

  select count(*) into v_score_count
  from public.criterion_scores cs
  where cs.session_id = any(p_session_ids) and cs.rubric_version_id = v_rubric_version_id;
  if v_score_count = 0 then raise exception 'At least one saved criterion score is required to create a consolidated report.'; end if;

  select
    count(distinct v.match_id) filter (where v.video_type = 'full_match'),
    coalesce(bool_or(v.video_type in ('highlights','extended_highlights','other')), false)
  into v_full_match_count, v_has_clip_sources
  from public.scouting_session_videos sv
  join public.videos v on v.id = sv.video_id and v.match_id = sv.match_id
  where sv.session_id = any(p_session_ids);

  if coalesce(p_full_match_review_confirmed, false) and v_full_match_count >= 6 then
    v_evidence_grade := 'A';
  elsif coalesce(p_full_match_review_confirmed, false) and v_full_match_count >= 3 then
    v_evidence_grade := 'B';
  elsif (coalesce(p_full_match_review_confirmed, false) and v_full_match_count >= 1) or v_has_clip_sources then
    v_evidence_grade := 'C';
  else
    v_evidence_grade := null;
  end if;

  with selected_sessions as (
    select s.id, s.match_id
    from public.scouting_sessions s
    where s.id = any(p_session_ids) and s.player_id = p_player_id and s.rubric_version_id = v_rubric_version_id
  ),
  match_ids as (select distinct match_id from selected_sessions),
  match_criterion_raw as (
    select
      m.match_id,c.id as criterion_id,c.rubric_category_id,c.weight_percent,
      count(ss.id) as session_count,count(cs.id) as score_row_count,
      count(cs.id) filter (where cs.applicability = 'scored') as scored_row_count,
      count(cs.id) filter (where cs.applicability = 'not_applicable'
        and nullif(btrim(coalesce(cs.rationale, '')), '') is not null) as reasoned_na_row_count,
      avg(cs.score) filter (where cs.applicability = 'scored') as match_score
    from match_ids m
    cross join public.rubric_criteria c
    join selected_sessions ss on ss.match_id = m.match_id
    left join public.criterion_scores cs
      on cs.session_id = ss.id and cs.criterion_id = c.id and cs.rubric_version_id = v_rubric_version_id
    where c.rubric_version_id = v_rubric_version_id
    group by m.match_id,c.id,c.rubric_category_id,c.weight_percent
  ),
  match_criterion as (
    select *,
      case when scored_row_count > 0 then 'scored'
           when score_row_count = session_count and reasoned_na_row_count = session_count then 'not_applicable'
           else 'not_observed' end as match_state
    from match_criterion_raw
  ),
  category_rollup as (
    select
      cat.id as category_id,cat.category_name,cat.category_weight_percent,
      coalesce(sum(mc.weight_percent) filter (where mc.match_state <> 'not_applicable'),0) as applicable_weight,
      coalesce(sum(mc.weight_percent) filter (where mc.match_state = 'scored'),0) as scored_weight,
      coalesce(sum(mc.match_score * mc.weight_percent) filter (where mc.match_state = 'scored'),0) as weighted_score_total
    from public.rubric_categories cat
    left join match_criterion mc on mc.rubric_category_id = cat.id
    where cat.rubric_version_id = v_rubric_version_id
    group by cat.id,cat.category_name,cat.category_weight_percent,cat.sort_order
  ),
  metrics as (
    select category_id,category_name,category_weight_percent,applicable_weight,scored_weight,
      case when scored_weight > 0 then weighted_score_total / scored_weight else null end as area_score,
      case when applicable_weight > 0 then scored_weight::numeric / applicable_weight * 100 else 0 end as coverage_pct
    from category_rollup
  )
  select
    coalesce(jsonb_agg(jsonb_build_object(
      'category_id',category_id,'category_name',category_name,
      'category_weight_percent',category_weight_percent,
      'applicable_weight_units',applicable_weight,'scored_weight_units',scored_weight,
      'coverage_percent',round(coverage_pct,2),
      'area_score',case when area_score is null then null else round(area_score,2) end,
      'eligible',area_score is not null and coverage_pct >= 80
    ) order by category_name),'[]'::jsonb),
    count(*),
    coalesce(bool_and(area_score is not null and coverage_pct >= 80),false),
    case when count(*) > 0 and bool_and(area_score is not null and coverage_pct >= 80)
      then round(sum(area_score * category_weight_percent) / nullif(sum(category_weight_percent),0),2)
      else null end
  into v_category_metrics,v_category_count,v_all_areas_eligible,v_general_rating
  from metrics;

  if v_category_count = 0 then raise exception 'No scoring categories exist for the selected rubric version.'; end if;
  if coalesce(v_evidence_grade,'') not in ('A','B') or not v_all_areas_eligible then v_general_rating := null; end if;

  -- Observation records are taken from the database, never from the client-supplied snapshot, so the information type
  -- (observed / statistical / analytical_inference) and the source note (situation) of every record are preserved in this version.
  select coalesce(jsonb_agg(jsonb_build_object(
           'id',o.id,'session_id',o.session_id,'session_video_id',o.session_video_id,'criterion_id',o.criterion_id,
           'video_offset_seconds',o.video_offset_seconds,'match_clock_seconds',o.match_clock_seconds,
           'category',o.category,'criterion',o.criterion,'situation',o.situation,'observation',o.observation,
           'evaluation',o.evaluation,'evidence_level',o.evidence_level,'information_type',o.information_type,
           'created_at',o.created_at) order by o.match_clock_seconds nulls last, o.created_at, o.id),'[]'::jsonb),
         jsonb_build_object(
           'observed',count(*) filter (where o.information_type = 'observed'),
           'statistical',count(*) filter (where o.information_type = 'statistical'),
           'analytical_inference',count(*) filter (where o.information_type = 'analytical_inference'))
    into v_observations, v_observation_counts
  from public.observations o
  where o.session_id = any(p_session_ids);

  -- Everything below is read from the database, never from the client-supplied snapshot, so a stored report can be audited
  -- and recomputed: the rubric as it was (status included), every evaluator's score/N-E/N-A state, and where evaluators differ.
  select jsonb_build_object('id',rv.id,'version_code',rv.version_code,'position_group',rv.position_group,
           'methodology_version',rv.methodology_version,'scoring_anchors_version',rv.scoring_anchors_version,'status',rv.status),
         rv.status
    into v_rubric, v_rubric_status
  from public.rubric_versions rv where rv.id = v_rubric_version_id;
  select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'category_code',c.category_code,'category_name',c.category_name,
           'category_weight_percent',c.category_weight_percent,'sort_order',c.sort_order) order by c.sort_order,c.id),'[]'::jsonb)
    into v_rubric_cats from public.rubric_categories c where c.rubric_version_id = v_rubric_version_id;
  select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'rubric_category_id',c.rubric_category_id,'criterion_code',c.criterion_code,
           'criterion_name',c.criterion_name,'weight_percent',c.weight_percent,'score_anchors',c.score_anchors,'sort_order',c.sort_order) order by c.sort_order,c.id),'[]'::jsonb)
    into v_rubric_crit from public.rubric_criteria c where c.rubric_version_id = v_rubric_version_id;
  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'match_id',s.match_id,'player_match_id',s.player_match_id,'evaluator_user_id',s.evaluator_user_id,
           'status',s.status,'completed_at',s.completed_at) order by s.created_at,s.id),'[]'::jsonb),
         count(distinct s.evaluator_user_id)
    into v_sessions, v_evaluators
  from public.scouting_sessions s where s.id = any(p_session_ids) and s.player_id = p_player_id;
  select coalesce(jsonb_agg(jsonb_build_object('session_id',cs.session_id,'evaluator_user_id',s.evaluator_user_id,'criterion_id',cs.criterion_id,
           'applicability',cs.applicability,'score',cs.score,'rationale',cs.rationale) order by s.created_at,s.id,cs.criterion_id),'[]'::jsonb),
         count(*) filter (where cs.applicability = 'not_observed'), count(*) filter (where cs.applicability = 'not_applicable')
    into v_scores, v_ne, v_na
  from public.criterion_scores cs join public.scouting_sessions s on s.id = cs.session_id
  where cs.session_id = any(p_session_ids) and cs.rubric_version_id = v_rubric_version_id;
  v_rater := private.rater_matrix(p_session_ids);

  -- Source-reported football data (Stage 2) for the same player and matches; kept apart from evaluator observations.
  select jsonb_build_object(
    'note','Source-reported data. It is not an observation made by a Vel evaluator, and statistics alone do not prove a technical or tactical quality.',
    'lineups', coalesce((select jsonb_agg(jsonb_build_object('match_id',l.match_id,'source_key',ds.source_key,'licence_status',ds.licence_status,'is_starter',l.is_starter,
                 'shirt_number',l.shirt_number,'position',l.position_label,'minutes_played',l.minutes_played,'recorded_at',l.updated_at) order by l.match_id,ds.source_key)
               from public.lineup_entries l join public.data_sources ds on ds.id = l.source_id
               where l.player_id = p_player_id and l.match_id in (select s.match_id from public.scouting_sessions s where s.id = any(p_session_ids))),'[]'::jsonb),
    'events', coalesce((select jsonb_agg(jsonb_build_object('match_id',e.match_id,'source_key',ds.source_key,'event_type',e.event_type,'minute',e.minute,
                 'as_related_player',(e.related_player_id = p_player_id),'recorded_at',e.created_at) order by e.match_id,e.period,e.minute,e.id)
               from public.match_events e join public.data_sources ds on ds.id = e.source_id
               where (e.player_id = p_player_id or e.related_player_id = p_player_id) and e.match_id in (select s.match_id from public.scouting_sessions s where s.id = any(p_session_ids))),'[]'::jsonb))
    into v_support;

  -- Deterministic, factual limitations only (no generated opinions).
  if v_rubric_status is distinct from 'active' then v_limitations := v_limitations || jsonb_build_object('code','rubric_not_active','detail',v_rubric_status); end if;
  if v_match_count < 3 then v_limitations := v_limitations || jsonb_build_object('code','fewer_than_three_matches','detail',v_match_count); end if;
  if v_evaluators = 1 then v_limitations := v_limitations || jsonb_build_object('code','single_evaluator'); end if;
  if v_evidence_grade is null then v_limitations := v_limitations || jsonb_build_object('code','evidence_grade_not_assigned');
  elsif v_evidence_grade = 'C' then v_limitations := v_limitations || jsonb_build_object('code','evidence_grade_c_limited'); end if;
  if v_general_rating is null then
    select coalesce(jsonb_agg(m->>'category_name'),'[]'::jsonb) into v_weak from jsonb_array_elements(v_category_metrics) m where not (m->>'eligible')::boolean;
    v_limitations := v_limitations || jsonb_build_object('code','general_rating_withheld','detail',
      jsonb_build_object('evidence_grade_ok', coalesce(v_evidence_grade,'') in ('A','B'), 'categories_below_coverage', v_weak));
  end if;
  if v_ne > 0 then v_limitations := v_limitations || jsonb_build_object('code','criteria_not_observed','detail',v_ne); end if;
  if v_na > 0 then v_limitations := v_limitations || jsonb_build_object('code','criteria_not_applicable','detail',v_na); end if;
  if (v_observation_counts->>'statistical')::int + (v_observation_counts->>'analytical_inference')::int > 0 then
    v_limitations := v_limitations || jsonb_build_object('code','non_observed_records_present','detail',
      jsonb_build_object('statistical',v_observation_counts->'statistical','analytical_inference',v_observation_counts->'analytical_inference'));
  end if;
  if jsonb_array_length(v_support->'lineups') = 0 and jsonb_array_length(v_support->'events') = 0 then
    v_limitations := v_limitations || jsonb_build_object('code','no_source_reported_match_data');
  end if;

  v_snapshot := coalesce(p_snapshot,'{}'::jsonb) || jsonb_build_object(
    'player_id',p_player_id,'report_date',p_report_date,'methodology_version',p_methodology_version,
    'rubric_version_id',v_rubric_version_id,'evidence_grade',v_evidence_grade,
    'full_match_count',v_full_match_count,'full_match_review_confirmed',coalesce(p_full_match_review_confirmed,false),
    'general_rating',v_general_rating,'general_rating_eligible',v_general_rating is not null,
    'category_metrics',v_category_metrics,'session_ids',to_jsonb(p_session_ids),
    'main_role_evidence',p_main_role_evidence,'report_status','draft','created_by',v_user_id,
    'observations',v_observations,'observation_type_counts',v_observation_counts,
    'snapshot_schema_version',2,'rubric',v_rubric,'rubric_categories',v_rubric_cats,'rubric_criteria',v_rubric_crit,
    'sessions',v_sessions,'criterion_scores',v_scores,'rater_comparison',v_rater,'distinct_evaluators',v_evaluators,
    'reliability_evidence',jsonb_build_object('distinct_evaluators',v_evaluators,'status',
       case when v_evaluators < 2 then 'single_evaluator' when v_evaluators = 2 then 'two_evaluators_operational_rehearsal_only' else 'three_or_more_evaluators_no_statistic_computed' end),
    'supporting_data',v_support,'limitations',v_limitations
  );

  perform set_config('vel.report_rpc', 'on', true);
  insert into public.scout_reports (
    player_id,report_date,methodology_version,evidence_grade,general_rating,main_role,
    alternative_roles,strengths,development_areas,final_verdict,report_status,created_by
  ) values (
    p_player_id,p_report_date,p_methodology_version,v_evidence_grade,v_general_rating,
    nullif(btrim(coalesce(p_main_role,'')),''),
    coalesce(p_alternative_roles,'{}'::text[]),
    nullif(btrim(coalesce(p_strengths,'')),''),
    nullif(btrim(coalesce(p_development_areas,'')),''),
    nullif(btrim(coalesce(p_final_verdict,'')),''),
    'draft',v_user_id
  ) returning id into v_report_id;
  perform set_config('vel.report_rpc', 'off', true);

  insert into public.scout_report_sessions(report_id,session_id,player_id,contribution_note)
  select v_report_id,s.id,p_player_id,'Included in the consolidated multi-match performance profile.'
  from public.scouting_sessions s where s.id = any(p_session_ids) and s.player_id = p_player_id;

  insert into public.report_versions(report_id,version_number,report_snapshot)
  values(v_report_id,1,v_snapshot);

  return jsonb_build_object(
    'report_id',v_report_id,'evidence_grade',v_evidence_grade,
    'full_match_count',v_full_match_count,'general_rating',v_general_rating,
    'general_rating_eligible',v_general_rating is not null,'category_metrics',v_category_metrics
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_multi_match_scout_report_bundle(p_player_id uuid, p_rubric_version_id uuid, p_report_date date, p_methodology_version text, p_main_role text, p_alternative_roles text[], p_main_role_evidence text, p_strengths text, p_development_areas text, p_final_verdict text, p_full_match_review_confirmed boolean, p_session_ids uuid[], p_snapshot jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_session_count integer;
  v_match_count integer;
  v_methodology_version text;
begin
  if auth.uid() is null or not private.is_vel_staff() then
    raise exception 'Only authenticated Vel Scouting staff can create multi-match reports.'
      using errcode = '42501';
  end if;

  if p_player_id is null or p_rubric_version_id is null then
    raise exception 'Player and rubric version are required.'
      using errcode = '22023';
  end if;

  if p_session_ids is null
     or cardinality(p_session_ids) < 2
     or array_position(p_session_ids, null) is not null then
    raise exception 'At least two scouting sessions are required.'
      using errcode = '22023';
  end if;

  if (
    select count(distinct selected_id)
    from unnest(p_session_ids) as selected(selected_id)
  ) <> cardinality(p_session_ids) then
    raise exception 'Duplicate scouting session IDs are not allowed.'
      using errcode = '22023';
  end if;

  select count(*), count(distinct s.match_id)
    into v_session_count, v_match_count
  from public.scouting_sessions s
  where s.id = any(p_session_ids)
    and s.player_id = p_player_id
    and s.rubric_version_id = p_rubric_version_id
    and s.status in ('completed','locked');

  if v_session_count <> cardinality(p_session_ids) then
    raise exception 'Every selected session must be completed or locked and match the player and rubric.'
      using errcode = '22023';
  end if;

  if v_match_count < 2 then
    raise exception 'At least two distinct matches are required for a multi-match report.'
      using errcode = '22023';
  end if;

  select rv.methodology_version
    into v_methodology_version
  from public.rubric_versions rv
  where rv.id = p_rubric_version_id;

  if v_methodology_version is null or p_methodology_version is distinct from v_methodology_version then
    raise exception 'The report methodology must match the selected rubric version.'
      using errcode = '22023';
  end if;

  return public.create_scout_report_bundle(
    p_player_id,
    p_report_date,
    v_methodology_version,
    p_main_role,
    p_alternative_roles,
    p_main_role_evidence,
    p_strengths,
    p_development_areas,
    p_final_verdict,
    p_full_match_review_confirmed,
    p_session_ids,
    p_snapshot
  );
end;
$function$;

revoke all on function public.create_scout_report_bundle(uuid, date, text, text, text[], text, text, text, text, boolean, uuid[], jsonb) from public, anon;
grant execute on function public.create_scout_report_bundle(uuid, date, text, text, text[], text, text, text, text, boolean, uuid[], jsonb) to authenticated;
revoke all on function public.create_multi_match_scout_report_bundle(uuid, uuid, date, text, text, text[], text, text, text, text, boolean, uuid[], jsonb) from public, anon;
grant execute on function public.create_multi_match_scout_report_bundle(uuid, uuid, date, text, text, text[], text, text, text, text, boolean, uuid[], jsonb) to authenticated;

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

create or replace function public.public_report_basis()
 returns table(report_id uuid, matches_reviewed integer, position_group text, rubric_version_code text, rubric_status text,
               observed_count integer, statistical_count integer, analytical_count integer)
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  with latest as (
    select distinct on (v.report_id) v.report_id, v.report_snapshot -> 'observation_type_counts' as counts
    from public.report_versions v
    order by v.report_id, v.version_number desc
  )
  select r.id,
         count(distinct s.match_id)::integer,
         case when count(distinct rv.id) = 1 then min(rv.position_group) end,
         case when count(distinct rv.id) = 1 then min(rv.version_code) end,
         case when count(distinct rv.id) = 1 then min(rv.status) end,
         case when jsonb_typeof(l.counts -> 'observed') = 'number' then (l.counts ->> 'observed')::integer end,
         case when jsonb_typeof(l.counts -> 'statistical') = 'number' then (l.counts ->> 'statistical')::integer end,
         case when jsonb_typeof(l.counts -> 'analytical_inference') = 'number' then (l.counts ->> 'analytical_inference')::integer end
  from public.scout_reports r
  join public.players p on p.id = r.player_id and p.profile_status = 'published'
  join public.scout_report_sessions rs on rs.report_id = r.id
  join public.scouting_sessions s on s.id = rs.session_id
  join public.rubric_versions rv on rv.id = s.rubric_version_id
  left join latest l on l.report_id = r.id
  where r.report_status = 'published'
  group by r.id, l.counts
$function$;
revoke all on function public.public_report_basis() from public;
grant execute on function public.public_report_basis() to anon, authenticated;
