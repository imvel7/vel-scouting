-- Stage 3 rolled-back test: score maths (weights, N/E vs N/A, several evaluators, several matches), snapshot evidence,
-- tamper resistance, rubric immutability, duplicate-evaluator guard, N/E-N/A reason gate, evaluator comparison, access.
-- Synthetic data only. Ends with RAISE EXCEPTION 'SCORING_REPORT_ENGINE_TESTS_PASSED'.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_e1 uuid := gen_random_uuid(); v_e2 uuid := gen_random_uuid();
  v_rv uuid; v_meth text; v_crit uuid[]; v_cat uuid;
  v_pl uuid; v_pl2 uuid; v_m uuid[] := '{}'; v_pm uuid[] := '{}'; v_s uuid[] := '{}'; v_x uuid; v_vid uuid; v_sv uuid; v_src uuid;
  v_res jsonb; v_res2 jsonb; v_snap jsonb; v_cmp jsonb; v_n int; v_row jsonb; v_draft_rv uuid; v_draft_crit uuid; v_gm uuid; v_gpm uuid; v_gs uuid; i int;
  results text := ''; failed text := '';
  -- helper to add one session and its three scores: (match index, evaluator, states as text[] of 'S:7' | 'NE' | 'NA')
begin
  select id, methodology_version into v_rv, v_meth from public.rubric_versions where version_code = 'CI-FIXTURE-1';
  select array_agg(id order by sort_order) into v_crit from public.rubric_criteria where rubric_version_id = v_rv;
  insert into auth.users(id,email) values (v_admin,'zz-admin3@example.invalid'),(v_e1,'zz-e1@example.invalid'),(v_e2,'zz-e2@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_e1,'editor'),(v_e2,'editor');
  insert into public.players(full_name) values ('ZZ engine player') returning id into v_pl;
  insert into public.data_sources(source_key, display_name, source_type, access_method, integration_status) values ('zz_engine_src','ZZ engine source','open_data','public_api','connected_manual') returning id into v_src;

  for i in 1..3 loop
    insert into public.matches(match_date) values (current_date - i) returning id into v_x; v_m := v_m || v_x;
    insert into public.player_matches(player_id, match_id) values (v_pl, v_x) returning id into v_x; v_pm := v_pm || v_x;
  end loop;
  -- sessions: m1 has two evaluators, m2 and m3 one each
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pl,v_pm[1],v_m[1],v_rv,v_e1,'draft',now()) returning id into v_x; v_s := v_s || v_x;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pl,v_pm[1],v_m[1],v_rv,v_e2,'draft',now()) returning id into v_x; v_s := v_s || v_x;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pl,v_pm[2],v_m[2],v_rv,v_e1,'draft',now()) returning id into v_x; v_s := v_s || v_x;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pl,v_pm[3],v_m[3],v_rv,v_e1,'draft',now()) returning id into v_x; v_s := v_s || v_x;
  -- one full-match video per match (evidence grade B needs three distinct matches + confirmation)
  for i in 1..3 loop
    insert into public.videos(match_id, source_name, video_url, video_type) values (v_m[i], 'zz', 'https://example.invalid/e'||i, 'full_match') returning id into v_vid;
    insert into public.scouting_session_videos(session_id, match_id, video_id, is_primary) values (case i when 1 then v_s[1] when 2 then v_s[3] else v_s[4] end, v_m[i], v_vid, true);
  end loop;
  -- scores (weights are 33/33/33): see the expected values below
  insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values
    (v_s[1],v_rv,v_crit[1],8,'scored','e1 c1'),(v_s[1],v_rv,v_crit[2],6,'scored','e1 c2'),(v_s[1],v_rv,v_crit[3],null,'not_observed','no angle on this action'),
    (v_s[2],v_rv,v_crit[1],6,'scored','e2 c1'),(v_s[2],v_rv,v_crit[2],null,'not_applicable','role does not take part in this phase'),(v_s[2],v_rv,v_crit[3],null,'not_observed','no angle on this action'),
    (v_s[3],v_rv,v_crit[1],7,'scored','m2 c1'),(v_s[3],v_rv,v_crit[2],null,'not_applicable','role does not take part in this phase'),(v_s[3],v_rv,v_crit[3],5,'scored','m2 c3'),
    (v_s[4],v_rv,v_crit[1],5,'scored','m3 c1'),(v_s[4],v_rv,v_crit[2],4,'scored','m3 c2'),(v_s[4],v_rv,v_crit[3],5,'scored','m3 c3');
  update public.scouting_sessions set status = 'completed', completed_at = now() where id = any(v_s);
  -- source-reported Stage 2 data for the same player and match 1
  insert into public.lineup_entries(match_id, player_id, source_id, is_starter, shirt_number, position_label) values (v_m[1], v_pl, v_src, true, 5, 'Center Back');
  insert into public.match_events(match_id, source_id, source_event_ref, event_type, minute, player_id) values (v_m[1], v_src, 'ev1', 'yellow_card', 33, v_pl);

  -- ---------------------------------------------------------------- report maths and snapshot (as an editor)
  perform set_config('request.jwt.claims', json_build_object('sub', v_e1, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_e1::text, true);
  execute 'set local role authenticated';
  v_res := public.create_multi_match_scout_report_bundle(v_pl, v_rv, current_date, v_meth, null, '{}', null, 'zz', null, null, true, v_s,
            '{"criterion_scores":[{"fake":true}],"rubric":{"status":"active"},"limitations":[]}'::jsonb);
  v_row := (v_res->'category_metrics')->0;
  -- expected: applicable weight 264 (N/A removes 33 twice), scored 231, coverage 87.5, area score 1287/231 = 5.57
  if (v_row->>'applicable_weight_units')::numeric = 264 and (v_row->>'scored_weight_units')::numeric = 231 and (v_row->>'coverage_percent')::numeric = 87.5
     and (v_row->>'area_score')::numeric = 5.57 and (v_res->>'general_rating')::numeric = 5.57 and v_res->>'evidence_grade' = 'B' then results := results || 'score_maths:ok ';
  else failed := failed || 'score_maths('||v_res::text||') ; '; end if;

  select report_snapshot into v_snap from public.report_versions where report_id = (v_res->>'report_id')::uuid order by version_number desc limit 1;
  if (v_snap->>'snapshot_schema_version')::int = 2 and v_snap #>> '{rubric,status}' = 'pilot' and v_snap #>> '{rubric,version_code}' = 'CI-FIXTURE-1' then results := results || 'rubric_recorded_with_status:ok '; else failed := failed || 'rubric_snapshot ; '; end if;
  if jsonb_array_length(v_snap->'criterion_scores') = 12 and not (v_snap->'criterion_scores') @> '[{"fake":true}]'::jsonb then results := results || 'client_scores_overridden_by_server:ok '; else failed := failed || 'tamper_scores ; '; end if;
  if (v_snap->'limitations') @> '[{"code":"rubric_not_active"}]'::jsonb then results := results || 'client_limitations_overridden_and_pilot_flagged:ok '; else failed := failed || 'limitations ; '; end if;
  if (v_snap->>'distinct_evaluators')::int = 2 and v_snap #>> '{reliability_evidence,status}' = 'two_evaluators_operational_rehearsal_only'
     and not (v_snap->'limitations') @> '[{"code":"single_evaluator"}]'::jsonb and not (v_snap->'limitations') @> '[{"code":"fewer_than_three_matches"}]'::jsonb then results := results || 'evaluator_info:ok '; else failed := failed || 'evaluator_info ; '; end if;
  if (v_snap->'limitations') @> '[{"code":"criteria_not_observed","detail":2}]'::jsonb and (v_snap->'limitations') @> '[{"code":"criteria_not_applicable","detail":2}]'::jsonb then results := results || 'ne_na_counts_preserved:ok '; else failed := failed || 'ne_na_counts ; '; end if;
  -- evaluator differences are kept: c1 (8 vs 6), c2 (scored vs N/A), c3 (both N/E)
  if jsonb_array_length(v_snap->'rater_comparison') = 3
     and exists (select 1 from jsonb_array_elements(v_snap->'rater_comparison') r where r->>'criterion_id' = v_crit[1]::text and (r->>'score_range')::int = 2 and (r->>'applicability_disagreement')::boolean = false)
     and exists (select 1 from jsonb_array_elements(v_snap->'rater_comparison') r where r->>'criterion_id' = v_crit[2]::text and (r->>'applicability_disagreement')::boolean = true)
     and exists (select 1 from jsonb_array_elements(v_snap->'rater_comparison') r where r->>'criterion_id' = v_crit[3]::text and r->'score_range' = 'null'::jsonb and (r->>'applicability_disagreement')::boolean = false) then results := results || 'evaluator_differences_preserved:ok '; else failed := failed || 'rater_comparison('||(v_snap->'rater_comparison')::text||') ; '; end if;
  if jsonb_array_length(v_snap #> '{supporting_data,lineups}') = 1 and v_snap #>> '{supporting_data,lineups,0,source_key}' = 'zz_engine_src'
     and jsonb_array_length(v_snap #> '{supporting_data,events}') = 1 and not (v_snap->'limitations') @> '[{"code":"no_source_reported_match_data"}]'::jsonb then results := results || 'source_data_attached_with_source:ok '; else failed := failed || 'supporting_data ; '; end if;

  -- without full-match confirmation the evidence grade is empty and no general rating is produced (missing evidence is not a low score)
  v_res2 := public.create_multi_match_scout_report_bundle(v_pl, v_rv, current_date, v_meth, null, '{}', null, 'zz2', null, null, false, v_s, '{}'::jsonb);
  select report_snapshot into v_snap from public.report_versions where report_id = (v_res2->>'report_id')::uuid limit 1;
  if v_res2->'general_rating' = 'null'::jsonb and v_res2->'evidence_grade' = 'null'::jsonb and (v_snap->'limitations') @> '[{"code":"general_rating_withheld"}]'::jsonb then results := results || 'no_rating_without_evidence:ok '; else failed := failed || 'rating_without_evidence ; '; end if;

  -- a stored report does not change when evaluators later work differently: versions are append-only and the first stays as written
  select count(*) into v_n from public.report_versions where report_id = (v_res->>'report_id')::uuid;
  begin update public.report_versions set report_snapshot = '{}'::jsonb where report_id = (v_res->>'report_id')::uuid; failed := failed || 'history_edited ; ';
  exception when others then results := results || 'history_append_only:ok '; end;

  -- evaluator comparison function
  v_cmp := public.session_rater_comparison(v_pm[1]);
  if (v_cmp->>'distinct_evaluators')::int = 2 and v_cmp->>'reliability_evidence_status' = 'two_evaluators_operational_rehearsal_only' and jsonb_array_length(v_cmp->'rows') = 3 and v_cmp ? 'note' then results := results || 'rater_comparison_function:ok '; else failed := failed || 'comparison_fn ; '; end if;
  v_cmp := public.session_rater_comparison(v_pm[2]);
  if v_cmp->>'reliability_evidence_status' = 'single_evaluator' and jsonb_array_length(v_cmp->'rows') = 0 then results := results || 'single_evaluator_status:ok '; else failed := failed || 'single_status ; '; end if;
  execute 'reset role';
  execute 'set local role anon';
  begin perform public.session_rater_comparison(v_pm[1]); failed := failed || 'anon_comparison ; '; exception when insufficient_privilege then results := results || 'anon_no_comparison:ok '; end;
  execute 'reset role';

  -- ---------------------------------------------------------------- duplicate evaluator guard
  begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status) values (v_pl,v_pm[1],v_m[1],v_rv,v_e1,'draft'); failed := failed || 'duplicate_session_allowed ; ';
  exception when unique_violation then results := results || 'duplicate_evaluator_blocked:ok '; end;
  begin update public.scouting_sessions set evaluator_user_id = v_e1 where id = v_s[2]; failed := failed || 'duplicate_via_update ; ';
  exception when unique_violation or integrity_constraint_violation then results := results || 'duplicate_via_update_blocked:ok '; end;

  -- ---------------------------------------------------------------- rubric immutability
  perform set_config('request.jwt.claims', json_build_object('sub', v_e1, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_e1::text, true);
  execute 'set local role authenticated';
  begin update public.rubric_criteria set weight_percent = 1 where id = v_crit[1]; failed := failed || 'used_weight_edited ; '; exception when sqlstate '55000' then results := results || 'used_rubric_weight_locked:ok '; end;
  begin update public.rubric_criteria set score_anchors = '{}'::jsonb where id = v_crit[1]; failed := failed || 'used_anchor_edited ; '; exception when sqlstate '55000' or check_violation then results := results || 'used_rubric_anchor_locked:ok '; end;
  begin delete from public.rubric_criteria where id = v_crit[1]; failed := failed || 'used_criterion_deleted ; '; exception when sqlstate '55000' or foreign_key_violation then results := results || 'used_criterion_delete_blocked:ok '; end;
  select id into v_cat from public.rubric_categories where rubric_version_id = v_rv limit 1;
  begin update public.rubric_categories set category_weight_percent = 50 where id = v_cat; failed := failed || 'used_category_edited ; '; exception when sqlstate '55000' then results := results || 'used_category_locked:ok '; end;
  begin insert into public.rubric_criteria(rubric_version_id, rubric_category_id, criterion_code, criterion_name, weight_percent, score_anchors, sort_order)
    select v_rv, v_cat, 'ZZNEW', 'new', 10, score_anchors, 9 from public.rubric_criteria where id = v_crit[1]; failed := failed || 'criterion_added_to_used ; '; exception when sqlstate '55000' then results := results || 'used_rubric_no_new_criteria:ok '; end;
  begin update public.rubric_versions set methodology_version = 'other' where id = v_rv; failed := failed || 'used_version_edited ; '; exception when sqlstate '55000' then results := results || 'used_version_definition_locked:ok '; end;
  begin update public.rubric_versions set status = 'active' where id = v_rv; failed := failed || 'editor_changed_status ; '; exception when insufficient_privilege then results := results || 'editor_cannot_change_status:ok '; end;
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin update public.rubric_criteria set weight_percent = 1 where id = v_crit[1]; failed := failed || 'admin_edited_used_weight ; '; exception when sqlstate '55000' then results := results || 'admin_cannot_edit_used_rubric:ok '; end;
  begin update public.rubric_versions set status = 'draft' where id = v_rv; failed := failed || 'status_went_back ; '; exception when sqlstate '55000' then results := results || 'status_cannot_go_back:ok '; end;
  update public.rubric_versions set status = 'active' where id = v_rv;
  if (select status from public.rubric_versions where id = v_rv) = 'active' then results := results || 'admin_activates_forward:ok '; else failed := failed || 'admin_activate ; '; end if;
  execute 'reset role';
  -- a draft rubric nobody used yet can still be authored through the API
  insert into public.rubric_versions(version_code, position_group, methodology_version, scoring_anchors_version, status, source_document) values ('ZZ-DRAFT-1','zz','zz','zz','draft','zz') returning id into v_draft_rv;
  insert into public.rubric_categories(rubric_version_id, category_code, category_name, category_weight_percent, sort_order) values (v_draft_rv,'D1','Draft cat',100,1) returning id into v_cat;
  insert into public.rubric_criteria(rubric_version_id, rubric_category_id, criterion_code, criterion_name, weight_percent, score_anchors, sort_order)
    select v_draft_rv, v_cat, 'D1', 'draft crit', 50, score_anchors, 1 from public.rubric_criteria where id = v_crit[1] returning id into v_draft_crit;
  perform set_config('request.jwt.claims', json_build_object('sub', v_e1, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_e1::text, true);
  execute 'set local role authenticated';
  begin update public.rubric_criteria set weight_percent = 60 where id = v_draft_crit; results := results || 'unused_draft_rubric_editable:ok ';
  exception when others then failed := failed || 'draft_rubric_not_editable: '||sqlerrm||' ; '; end;
  execute 'reset role';
  -- once a session uses it, it is locked
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status) values (v_pl,v_pm[2],v_m[2],v_draft_rv,v_e2,'draft');
  execute 'set local role authenticated';
  begin update public.rubric_criteria set weight_percent = 70 where id = v_draft_crit; failed := failed || 'draft_in_use_edited ; '; exception when sqlstate '55000' then results := results || 'draft_locks_when_used:ok '; end;
  execute 'reset role';

  -- ---------------------------------------------------------------- N/E and N/A reasons at completion (editor, API role)
  insert into public.players(full_name) values ('ZZ gate player') returning id into v_pl2;
  insert into public.matches(match_date) values (current_date) returning id into v_gm;
  insert into public.player_matches(player_id, match_id) values (v_pl2, v_gm) returning id into v_gpm;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pl2,v_gpm,v_gm,v_rv,v_e2,'draft',now()) returning id into v_gs;
  insert into public.videos(match_id, source_name, video_url, video_type) values (v_gm, 'zz', 'https://example.invalid/gate', 'full_match') returning id into v_vid;
  insert into public.scouting_session_videos(session_id, match_id, video_id, is_primary) values (v_gs, v_gm, v_vid, true) returning id into v_sv;
  -- the fixture rubric is no longer a draft, but sessions can still be created on it
  insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values
    (v_gs,v_rv,v_crit[1],6,'scored','seen clearly'),(v_gs,v_rv,v_crit[2],null,'not_observed','short'),(v_gs,v_rv,v_crit[3],null,'not_applicable','role does not take part in this phase');
  insert into public.observations(player_match_id, minute, category, criterion, observation, evaluation, session_id, rubric_version_id, criterion_id, session_video_id, video_offset_seconds)
    values (v_gpm, 12, 'c', 'c', 'observed behaviour', 'positive', v_gs, v_rv, v_crit[1], v_sv, 700);
  perform set_config('request.jwt.claims', json_build_object('sub', v_e2, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_e2::text, true);
  execute 'set local role authenticated';
  update public.scouting_sessions set status = 'in_review' where id = v_gs;
  begin update public.scouting_sessions set status = 'completed', completed_at = now() where id = v_gs; failed := failed || 'short_ne_reason_completed ; ';
  exception when sqlstate '55000' then results := results || 'short_ne_reason_blocked:ok '; end;
  update public.criterion_scores set rationale = 'no camera angle on the defensive line' where session_id = v_gs and criterion_id = v_crit[2];
  begin update public.scouting_sessions set status = 'completed', completed_at = now() where id = v_gs; results := results || 'proper_reasons_complete:ok ';
  exception when others then failed := failed || 'proper_reasons_rejected: '||sqlerrm||' ; '; end;
  execute 'reset role';

  if failed <> '' then raise exception 'SCORING_REPORT_ENGINE_TESTS_FAILED: % | passed: %', failed, results; end if;
  raise exception 'SCORING_REPORT_ENGINE_TESTS_PASSED: %', results;
end $$;
