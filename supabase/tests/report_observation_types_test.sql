-- Rolled-back test: observation information types survive in report snapshots / history (single- and multi-match flows),
-- legacy snapshots stay as they were, scoring is untouched, anonymous access exposes counts only.
-- Ends with RAISE EXCEPTION 'REPORT_OBSERVATION_TYPES_TESTS_PASSED|FAILED'; nothing persists.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_editor uuid := gen_random_uuid();
  v_rv uuid; v_meth text; v_player uuid; v_c uuid;
  v_m uuid; v_pm uuid; v_s uuid; v_v uuid; v_sessions uuid[]; i int;
  v_res jsonb; v_multi uuid; v_single uuid; v_legacy uuid; v_snap jsonb; v_n int; v_txt text; v_cols text;
  v_grade text; v_rating numeric; v_o int; v_st int; v_an int;
  results text := ''; failed text := '';
begin
  select id, methodology_version into v_rv, v_meth from public.rubric_versions where status in ('pilot','active') order by created_at desc limit 1;
  select id into v_c from public.rubric_criteria where rubric_version_id = v_rv order by sort_order limit 1;
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid'),(v_editor,'zz-editor@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_editor,'editor');
  insert into public.players(full_name,profile_status) values ('ZZ obs types player','published') returning id into v_player;
  v_sessions := '{}';
  for i in 1..3 loop
    insert into public.matches(match_date) values (current_date - i) returning id into v_m;
    insert into public.player_matches(player_id,match_id) values (v_player,v_m) returning id into v_pm;
    insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at)
      values (v_player,v_pm,v_m,v_rv,v_editor,'draft',now()) returning id into v_s;
    insert into public.videos(match_id,source_name,video_url,video_type) values (v_m,'zz test','https://example.invalid/o'||i,'full_match') returning id into v_v;
    insert into public.scouting_session_videos(session_id,match_id,video_id,is_primary) values (v_s,v_m,v_v,true);
    insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability)
      select v_s,v_rv,c.id,6,'scored' from public.rubric_criteria c where c.rubric_version_id = v_rv;
    -- session 1: observed + statistical (with source); session 2: observed + analytical inference; session 3: none
    if i = 1 then
      insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation)
        values (v_pm,v_s,v_rv,v_c,'cat','crit','ZZ direct observation 1');
      insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,situation,information_type,evidence_level)
        values (v_pm,v_s,v_rv,v_c,'cat','crit','ZZ duel win rate 61%','ZZ-Provider season table','statistical','medium');
    elsif i = 2 then
      insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation)
        values (v_pm,v_s,v_rv,v_c,'cat','crit','ZZ direct observation 2');
      insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,information_type,evidence_level)
        values (v_pm,v_s,v_rv,v_c,'cat','crit','ZZ inference: likely comfortable on the ball','analytical_inference','low');
    end if;
    update public.scouting_sessions set status='completed', completed_at=now() where id = v_s;
    v_sessions := v_sessions || v_s;
  end loop;

  -- ---------- multi-match report, client sends a snapshot that omits the types and forges counts ----------
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role authenticated';
  v_res := public.create_multi_match_scout_report_bundle(v_player, v_rv, current_date, v_meth, null, '{}', null, 'multi', null, null, true, v_sessions,
            '{"observations":[{"observation":"forged, no type"}],"observation_type_counts":{"observed":99,"statistical":99,"analytical_inference":99}}'::jsonb);
  v_multi := (v_res->>'report_id')::uuid;
  v_res := public.create_scout_report_bundle(v_player, current_date, v_meth, null, '{}', null, 'single', null, null, false, array[v_sessions[1]], '{}'::jsonb);
  v_single := (v_res->>'report_id')::uuid;
  v_res := public.create_multi_match_scout_report_bundle(v_player, v_rv, current_date, v_meth, null, '{}', null, 'legacy', null, null, true, v_sessions, '{}'::jsonb);
  v_legacy := (v_res->>'report_id')::uuid;
  execute 'reset role';

  select report_snapshot into v_snap from public.report_versions where report_id = v_multi and version_number = 1;
  select (v_snap->'observation_type_counts'->>'observed')::int, (v_snap->'observation_type_counts'->>'statistical')::int, (v_snap->'observation_type_counts'->>'analytical_inference')::int into v_o, v_st, v_an;
  if (v_o, v_st, v_an) = (2,1,1) then results := results || 'multi_counts_from_database:ok '; else failed := failed || 'multi_counts='||v_o||','||v_st||','||v_an||' ; '; end if;
  if jsonb_array_length(v_snap->'observations') = 4 then results := results || 'multi_observations_from_database:ok '; else failed := failed || 'obs_len='||jsonb_array_length(v_snap->'observations')||' ; '; end if;
  if not exists (select 1 from jsonb_array_elements(v_snap->'observations') e where e ? 'information_type' is false) then results := results || 'every_record_has_type:ok '; else failed := failed || 'record_without_type ; '; end if;
  if not (v_snap::text like '%forged%') then results := results || 'forged_client_observations_replaced:ok '; else failed := failed || 'forged_kept ; '; end if;
  select e->>'situation' into v_txt from jsonb_array_elements(v_snap->'observations') e where e->>'information_type' = 'statistical';
  if v_txt = 'ZZ-Provider season table' then results := results || 'statistical_source_kept:ok '; else failed := failed || 'source='||coalesce(v_txt,'null')||' ; '; end if;
  select e->>'information_type' into v_txt from jsonb_array_elements(v_snap->'observations') e where e->>'observation' like 'ZZ inference%';
  if v_txt = 'analytical_inference' then results := results || 'inference_not_marked_observed:ok '; else failed := failed || 'inference_type='||coalesce(v_txt,'null')||' ; '; end if;

  select report_snapshot into v_snap from public.report_versions where report_id = v_single and version_number = 1;
  select (v_snap->'observation_type_counts'->>'observed')::int, (v_snap->'observation_type_counts'->>'statistical')::int, (v_snap->'observation_type_counts'->>'analytical_inference')::int into v_o, v_st, v_an;
  if (v_o, v_st, v_an) = (1,1,0) then results := results || 'single_match_flow_counts:ok '; else failed := failed || 'single_counts='||v_o||','||v_st||','||v_an||' ; '; end if;

  -- scoring is untouched: grade and rating of the reports equal what the report row stores, and types do not change them
  select evidence_grade, general_rating into v_grade, v_rating from public.scout_reports where id = v_multi;
  if v_grade = 'B' and (select (report_snapshot->>'general_rating')::numeric is not distinct from v_rating from public.report_versions where report_id = v_multi and version_number = 1)
     and (select report_snapshot->>'evidence_grade' from public.report_versions where report_id = v_multi and version_number = 1) = 'B'
  then results := results || 'scoring_unchanged:ok '; else failed := failed || 'scoring: grade='||coalesce(v_grade,'null')||' ; '; end if;
  select (select count(*) from jsonb_array_elements(report_snapshot->'category_metrics')) into v_n from public.report_versions where report_id = v_multi and version_number = 1;
  if v_n > 0 then results := results || 'category_metrics_present:ok '; else failed := failed || 'no_category_metrics ; '; end if;

  -- ---------- legacy: the third report's version loses the new keys, as if written before this change ----------
  set local session_replication_role = replica;
  update public.report_versions set report_snapshot = report_snapshot - 'observation_type_counts' - 'observations' where report_id = v_legacy;
  set local session_replication_role = origin;

  -- ---------- history is append-only, also for admin ----------
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin update public.report_versions set report_snapshot = report_snapshot - 'observation_type_counts' where report_id = v_multi;
    failed := failed || 'history_rewritten ; ';
  exception when sqlstate '55000' then results := results || 'history_append_only:ok '; end;
  -- publish all three reports
  update public.scout_reports set report_status='review' where id in (v_multi, v_single, v_legacy);
  update public.scout_reports set report_status='published' where id in (v_multi, v_legacy);
  begin update public.scout_reports set report_status='published' where id = v_single; exception when others then null; end;
  execute 'reset role';

  -- ---------- anonymous ----------
  execute 'set local role anon';
  select observed_count, statistical_count, analytical_count into v_o, v_st, v_an from public.public_report_basis() where report_id = v_multi;
  if (v_o, v_st, v_an) = (2,1,1) then results := results || 'anon_sees_counts:ok '; else failed := failed || 'anon_counts='||coalesce(v_o::text,'null')||','||coalesce(v_st::text,'null')||','||coalesce(v_an::text,'null')||' ; '; end if;
  select observed_count, statistical_count, analytical_count into v_o, v_st, v_an from public.public_report_basis() where report_id = v_legacy;
  if v_o is null and v_st is null and v_an is null then results := results || 'legacy_report_counts_not_recorded:ok '; else failed := failed || 'legacy_counts_invented ; '; end if;
  select count(*) into v_n from public.public_report_basis() where report_id = v_legacy;
  if v_n = 1 then results := results || 'legacy_report_still_listed:ok '; else failed := failed || 'legacy_not_listed ; '; end if;
  begin select count(*) into v_n from public.report_versions; if v_n = 0 then results := results || 'anon_no_report_versions:ok '; else failed := failed || 'anon_reads_versions ; '; end if;
  exception when others then results := results || 'anon_no_report_versions:ok '; end;
  begin select count(*) into v_n from public.observations; if v_n = 0 then results := results || 'anon_no_observations:ok '; else failed := failed || 'anon_reads_observations ; '; end if;
  exception when others then results := results || 'anon_no_observations:ok '; end;
  execute 'reset role';
  -- the function exposes only these columns (no observation text, source note or staff note)
  select string_agg(x, ',') into v_cols from unnest((select proargnames from pg_proc where oid = 'public.public_report_basis'::regproc)) x;
  if v_cols like '%observed_count,statistical_count,analytical_count' and v_cols not like '%observation,%' and v_cols not like '%situation%' and v_cols not like '%note%' then results := results || 'basis_exposes_counts_only:ok '; else failed := failed || 'basis_columns='||v_cols||' ; '; end if;

  if failed = '' then raise exception 'REPORT_OBSERVATION_TYPES_TESTS_PASSED | %', results;
  else raise exception 'REPORT_OBSERVATION_TYPES_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
