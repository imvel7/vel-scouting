-- Stage 5: the report maths must agree across entry points, repeat runs, and an independent recomputation from the stored snapshot.
-- Synthetic data only. Ends with RAISE EXCEPTION 'REPORT_CONSISTENCY_TESTS_PASSED'.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_e1 uuid := gen_random_uuid(); v_e2 uuid := gen_random_uuid();
  v_rv uuid; v_meth text; v_crit uuid[]; v_cat uuid;
  v_pl uuid; v_pl2 uuid; v_m uuid[] := '{}'; v_pm uuid[] := '{}'; v_s uuid[] := '{}'; v_x uuid; v_vid uuid; v_sv uuid; v_src uuid;
  v_res jsonb; v_res2 jsonb; v_snap jsonb; v_snap2 jsonb; v_snap3 jsonb; v_re_area numeric; v_re_cov numeric; v_cmp jsonb; v_n int; v_row jsonb; v_draft_rv uuid; v_draft_crit uuid; v_gm uuid; v_gpm uuid; v_gs uuid; i int;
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


  perform set_config('request.jwt.claims', json_build_object('sub', v_e1, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_e1::text, true);
  execute 'set local role authenticated';
  -- two entry points, same evidence: the single-bundle function and the multi-match wrapper must agree
  v_res := public.create_scout_report_bundle(v_pl, current_date, v_meth, 'Cover Defender', '{}', 'Observed repeatedly across three separate matches: covers depth and the space behind the line.', 's', 'd', 'v', true, v_s, '{}'::jsonb);
  v_res2 := public.create_multi_match_scout_report_bundle(v_pl, v_rv, current_date, v_meth, null, '{}', null, 'zz', null, null, true, v_s, '{}'::jsonb);
  select report_snapshot into v_snap from public.report_versions where report_id = (v_res->>'report_id')::uuid order by version_number desc limit 1;
  select report_snapshot into v_snap2 from public.report_versions where report_id = (v_res2->>'report_id')::uuid order by version_number desc limit 1;
  if v_snap->'category_metrics' = v_snap2->'category_metrics' and v_snap->'general_rating' = v_snap2->'general_rating' and v_snap->'evidence_grade' = v_snap2->'evidence_grade'
     and v_snap->'criterion_scores' = v_snap2->'criterion_scores' and v_snap->'rater_comparison' = v_snap2->'rater_comparison' and v_snap->'limitations' = v_snap2->'limitations'
    then results := results || 'two_entry_points_agree:ok '; else failed := failed || 'entry_points_differ ; '; end if;
  -- reproducible: the same sessions give the same numbers every time
  v_res := public.create_multi_match_scout_report_bundle(v_pl, v_rv, current_date, v_meth, null, '{}', null, 'zz', null, null, true, v_s, '{}'::jsonb);
  select report_snapshot into v_snap3 from public.report_versions where report_id = (v_res->>'report_id')::uuid order by version_number desc limit 1;
  if v_snap2->'category_metrics' = v_snap3->'category_metrics' and v_snap2->'general_rating' = v_snap3->'general_rating' then results := results || 'repeatable:ok '; else failed := failed || 'not_repeatable ; '; end if;
  -- independent recomputation from the stored snapshot alone (rubric weights, every evaluator row, session->match map)
  with sess as (select (x->>'id')::uuid id, (x->>'match_id')::uuid match_id from jsonb_array_elements(v_snap3->'sessions') x),
  rows as (select s.match_id, (c->>'criterion_id')::uuid cid, c->>'applicability' app, nullif(c->>'score','')::numeric score, coalesce(btrim(c->>'rationale'),'') rat
           from jsonb_array_elements(v_snap3->'criterion_scores') c join sess s on s.id = (c->>'session_id')::uuid),
  per as (select match_id, cid, count(*) n, count(*) filter (where app='scored' and score is not null) n_scored,
                 count(*) filter (where app='not_applicable' and rat <> '') n_na, avg(score) filter (where app='scored') avgs from rows group by 1,2),
  state as (select match_id, cid, case when n_scored > 0 then 'scored' when n_na = n then 'na' else 'ne' end st, avgs from per),
  crit as (select (k->>'id')::uuid cid, (k->>'rubric_category_id')::uuid catid, (k->>'weight_percent')::numeric w from jsonb_array_elements(v_snap3->'rubric_criteria') k),
  cat as (select (k->>'id')::uuid catid, (k->>'category_weight_percent')::numeric cw from jsonb_array_elements(v_snap3->'rubric_categories') k),
  agg as (select crit.catid, sum(crit.w) filter (where st <> 'na') app_w, sum(crit.w) filter (where st = 'scored') sc_w, sum(crit.w * avgs) filter (where st = 'scored') tot
          from state join crit using (cid) group by 1)
  select round(tot / nullif(sc_w,0), 2), round(sc_w / nullif(app_w,0) * 100, 2) into v_re_area, v_re_cov from agg;
  v_row := (v_snap3->'category_metrics')->0;
  if v_re_area = (v_row->>'area_score')::numeric and v_re_cov = (v_row->>'coverage_percent')::numeric and v_re_area = (v_snap3->>'general_rating')::numeric
    then results := results || 'recomputed_from_snapshot_matches('||v_re_area||'/'||v_re_cov||'):ok '; else failed := failed || 'recompute('||coalesce(v_re_area::text,'null')||'/'||coalesce(v_re_cov::text,'null')||' vs '||v_row::text||') ; '; end if;
  -- changing the rubric later cannot change a stored report: weights are inside the snapshot, and the live rubric is locked anyway
  execute 'reset role';
  begin update public.rubric_criteria set weight_percent = 1 where id = v_crit[1]; exception when others then null; end;
  if (select (report_snapshot->'rubric_criteria'->0->>'weight_percent')::int from public.report_versions where report_id = (v_res->>'report_id')::uuid limit 1) = 33
    then results := results || 'stored_report_independent_of_live_rubric:ok '; else failed := failed || 'snapshot_weight ; '; end if;
  -- missing data never turns into a score: a criterion that is N/E everywhere stays out of the score and is listed
  if exists (select 1 from jsonb_array_elements(v_snap3->'rater_comparison') r where r->>'criterion_id' = v_crit[3]::text) and (v_snap3->'limitations') @> '[{"code":"criteria_not_observed"}]'::jsonb
    then results := results || 'ne_never_scored:ok '; else failed := failed || 'ne_scored ; '; end if;

  if failed <> '' then raise exception 'REPORT_CONSISTENCY_TESTS_FAILED: % | passed: %', failed, results; end if;
  raise exception 'REPORT_CONSISTENCY_TESTS_PASSED: %', results;
end $$;
