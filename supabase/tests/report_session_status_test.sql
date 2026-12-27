-- Reports can only be built from completed/locked sessions (single-session and multi-match paths).
-- Runs inside one transaction and is rolled back; ends with RAISE EXCEPTION 'REPORT_SESSION_STATUS_TESTS_PASSED'.
begin;
do $$
declare
  v_rv uuid; v_meth text; v_editor uuid := gen_random_uuid(); v_ed2 uuid := gen_random_uuid(); v_player uuid; v_m uuid; v_pm uuid;
  v_draft uuid; v_done uuid; v_res jsonb; results text := ''; failed text := '';
begin
  select id, methodology_version into v_rv, v_meth from public.rubric_versions where status in ('pilot','active') order by created_at desc limit 1;
  insert into auth.users(id,email) values (v_editor,'zz-status@example.invalid'),(v_ed2,'zz-status2@example.invalid');
  insert into public.user_roles(user_id,role) values (v_editor,'editor'),(v_ed2,'editor');
  insert into public.players(full_name,profile_status) values ('ZZ status player','draft') returning id into v_player;
  insert into public.matches(match_date) values (current_date) returning id into v_m;
  insert into public.player_matches(player_id,match_id) values (v_player,v_m) returning id into v_pm;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at)
    values (v_player,v_pm,v_m,v_rv,v_editor,'draft',now()) returning id into v_draft;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at)
    values (v_player,v_pm,v_m,v_rv,v_ed2,'draft',now()) returning id into v_done;
  insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability)
    select s, v_rv, c.id, 6, 'scored' from public.rubric_criteria c, unnest(array[v_draft,v_done]) s where c.rubric_version_id = v_rv;
  update public.scouting_sessions set status='completed', completed_at=now() where id = v_done;

  perform set_config('request.jwt.claims', json_build_object('sub',v_editor,'role','authenticated')::text,true);
  perform set_config('request.jwt.claim.sub', v_editor::text,true);
  execute 'set local role authenticated';

  begin
    perform public.create_scout_report_bundle(v_player,current_date,v_meth,null,'{}',null,null,null,null,false,array[v_draft],'{}'::jsonb);
    failed := failed || 'draft_session_accepted ; ';
  exception when sqlstate '22023' then results := results || 'draft_rejected:ok '; when others then failed := failed || 'draft_wrong_error: '||sqlerrm||' ; '; end;

  begin
    perform public.create_scout_report_bundle(v_player,current_date,v_meth,null,'{}',null,null,null,null,false,array[v_done,v_draft],'{}'::jsonb);
    failed := failed || 'mixed_accepted ; ';
  exception when sqlstate '22023' then results := results || 'mixed_rejected:ok '; when others then failed := failed || 'mixed_wrong_error: '||sqlerrm||' ; '; end;

  begin
    v_res := public.create_scout_report_bundle(v_player,current_date,v_meth,null,'{}',null,null,null,null,false,array[v_done],'{}'::jsonb);
    if v_res->>'report_id' is not null then results := results || 'completed_accepted:ok '; else failed := failed || 'completed_no_id ; '; end if;
  exception when others then failed := failed || 'completed_rejected: '||sqlerrm||' ; '; end;

  execute 'reset role';
  update public.scouting_sessions set status='locked' where id = v_done;
  perform set_config('request.jwt.claims', json_build_object('sub',v_editor,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  begin
    v_res := public.create_scout_report_bundle(v_player,current_date,v_meth,null,'{}',null,null,null,null,false,array[v_done],'{}'::jsonb);
    results := results || 'locked_accepted:ok ';
  exception when others then failed := failed || 'locked_rejected: '||sqlerrm||' ; '; end;

  execute 'reset role';
  if failed <> '' then raise exception 'REPORT_SESSION_STATUS_TESTS_FAILED: % | passed: %', failed, results; end if;
  raise exception 'REPORT_SESSION_STATUS_TESTS_PASSED: %', results;
end $$;
rollback;
