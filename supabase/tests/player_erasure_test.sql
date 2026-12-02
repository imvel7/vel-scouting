-- Rolled-back test for erase_player (admin-only, removes a player's whole evidence chain, guards stay in force otherwise).
-- Ends with RAISE EXCEPTION 'PLAYER_ERASURE_TESTS_PASSED|FAILED'; nothing persists. Needs a rubric with >= 1 criterion.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_editor uuid := gen_random_uuid();
  v_rv uuid; v_crit uuid;
  v_pa uuid; v_pb uuid; v_ra uuid; v_rb uuid; v_sa uuid; v_sb uuid;
  v_m uuid; v_pm uuid; v_vid uuid; v_sv uuid; v_s uuid; v_r uuid; v_p uuid; i int;
  v_res jsonb; v_n int; results text := ''; failed text := '';
begin
  select id into v_rv from public.rubric_versions where status in ('pilot','active') order by created_at desc limit 1;
  select id into v_crit from public.rubric_criteria where rubric_version_id = v_rv order by sort_order limit 1;
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid'),(v_editor,'zz-editor@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_editor,'editor');

  -- two players with a full chain each (built as the maintenance role): A is erased, B must stay untouched
  for i in 1..2 loop
    insert into public.players(full_name) values (case when i=1 then 'ZZ erase A' else 'ZZ keep B' end) returning id into v_p;
    insert into public.matches(match_date) values (now()) returning id into v_m;
    insert into public.player_matches(player_id,match_id) values (v_p,v_m) returning id into v_pm;
    insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p,v_pm,v_m,v_rv,v_admin,'draft') returning id into v_s;
    insert into public.videos(match_id,source_name,video_url) values (v_m,'zz','https://example.invalid/e') returning id into v_vid;
    insert into public.scouting_session_videos(session_id,match_id,video_id,is_primary) values (v_s,v_m,v_vid,true) returning id into v_sv;
    insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values (v_s,v_rv,v_crit,7,'scored','zz');
    insert into public.observations(player_match_id,minute,category,criterion,observation,evaluation,session_id,rubric_version_id,criterion_id,session_video_id,video_offset_seconds)
      values (v_pm,5,'c','c','zz obs','positive',v_s,v_rv,v_crit,v_sv,300);
    insert into public.scout_reports(player_id,evidence_grade,report_status) values (v_p,'C','draft') returning id into v_r;
    insert into public.scout_report_sessions(report_id,session_id,player_id) values (v_r,v_s,v_p);
    insert into public.report_versions(report_id,version_number,report_snapshot) values (v_r,1,'{}'::jsonb);
    update public.scout_reports set report_status='review' where id=v_r;
    update public.scout_reports set report_status='published' where id=v_r;
    update public.scouting_sessions set status='in_review' where id=v_s;
    update public.scouting_sessions set status='completed', completed_at=now() where id=v_s;
    update public.scouting_sessions set status='locked' where id=v_s;
    if i=1 then v_pa:=v_p; v_ra:=v_r; v_sa:=v_s; else v_pb:=v_p; v_rb:=v_r; v_sb:=v_s; end if;
  end loop;

  -- editor: cannot erase, cannot forge the flag, guards still hold
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role authenticated';
  begin perform public.erase_player(v_pa, 'ZZ erase A'); failed := failed || 'editor_erased ; ';
  exception when sqlstate '42501' then results := results || 'editor_blocked:ok '; end;
  perform set_config('vel.erasure','on',true);
  begin delete from public.scout_reports where id = v_ra; failed := failed || 'forged_flag_deleted_report ; ';
  exception when sqlstate '55000' then results := results || 'forged_flag_report_blocked:ok '; end;
  begin delete from public.scouting_sessions where id = v_sa; failed := failed || 'forged_flag_deleted_session ; ';
  exception when others then results := results || 'forged_flag_session_blocked:ok '; end;
  perform set_config('vel.erasure','off',true);
  execute 'reset role';

  -- anonymous: no execute right
  execute 'set local role anon';
  begin perform public.erase_player(v_pa, 'ZZ erase A'); failed := failed || 'anon_erased ; ';
  exception when sqlstate '42501' then results := results || 'anon_blocked:ok '; end;
  execute 'reset role';

  -- admin: wrong name, unknown player, then the real erasure
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin perform public.erase_player(v_pa, 'wrong name'); failed := failed || 'wrong_name_erased ; ';
  exception when sqlstate '22023' then results := results || 'wrong_name_blocked:ok '; end;
  begin perform public.erase_player(gen_random_uuid(), 'x'); failed := failed || 'unknown_erased ; ';
  exception when sqlstate '22023' then results := results || 'unknown_player_blocked:ok '; end;
  select count(*) into v_n from public.players where id = v_pa;
  if v_n = 1 then results := results || 'nothing_deleted_before_confirm:ok '; else failed := failed || 'deleted_before_confirm ; '; end if;

  begin
    v_res := public.erase_player(v_pa, 'ZZ erase A');
    results := results || 'admin_erase_ok:ok ';
  exception when others then failed := failed || 'admin_erase: '||sqlerrm||' ; '; end;
  execute 'reset role';

  select (select count(*) from public.players where id=v_pa) + (select count(*) from public.scout_reports where player_id=v_pa)
       + (select count(*) from public.scouting_sessions where player_id=v_pa) + (select count(*) from public.player_matches where player_id=v_pa)
       + (select count(*) from public.scout_report_sessions where player_id=v_pa)
       + (select count(*) from public.report_versions where report_id=v_ra) + (select count(*) from public.criterion_scores where session_id=v_sa)
       + (select count(*) from public.observations where session_id=v_sa) + (select count(*) from public.scouting_session_videos where session_id=v_sa)
    into v_n;
  if v_n = 0 then results := results || 'player_chain_gone:ok '; else failed := failed || 'leftovers='||v_n||' ; '; end if;

  select (select count(*) from public.players where id=v_pb) + (select count(*) from public.scout_reports where id=v_rb)
       + (select count(*) from public.scouting_sessions where id=v_sb) + (select count(*) from public.report_versions where report_id=v_rb)
       + (select count(*) from public.criterion_scores where session_id=v_sb) + (select count(*) from public.observations where session_id=v_sb)
    into v_n;
  if v_n = 6 then results := results || 'other_player_untouched:ok '; else failed := failed || 'bystander_rows='||v_n||' ; '; end if;

  select count(*) into v_n from public.player_erasure_log where erased_by = v_admin and reports_deleted=1 and sessions_deleted=1 and observations_deleted=1 and player_matches_deleted=1;
  if v_n = 1 then results := results || 'log_row_ok:ok '; else failed := failed || 'log_row_missing ; '; end if;
  if (v_res->>'reports_deleted')::int = 1 then results := results || 'result_counts_ok:ok '; else failed := failed || 'result_counts ; '; end if;

  -- after erasure the guards still protect the bystander for an admin using the API role
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin delete from public.scout_reports where id = v_rb; failed := failed || 'published_report_deletable_after ; ';
  exception when sqlstate '55000' then results := results || 'guards_still_on:ok '; end;
  execute 'reset role';

  if failed = '' then raise exception 'PLAYER_ERASURE_TESTS_PASSED | %', results;
  else raise exception 'PLAYER_ERASURE_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
