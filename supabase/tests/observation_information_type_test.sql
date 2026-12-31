-- Rolled-back test for observations.information_type: allowed values, default, evidence-level limit for non-observed
-- information, and session completion counting only direct observations. Ends with RAISE EXCEPTION
-- 'OBSERVATION_INFORMATION_TYPE_TESTS_PASSED|FAILED'; nothing persists. Needs a rubric with >= 3 criteria (ci_fixture.sql).
do $$
declare
  v_user uuid := gen_random_uuid(); v_rv uuid; v_c1 uuid; v_c2 uuid; v_c3 uuid;
  v_p uuid; v_m uuid; v_pm uuid; v_s uuid; v_o uuid; v_t text; results text := ''; failed text := '';
begin
  select id into v_rv from public.rubric_versions where status in ('pilot','active') order by created_at desc limit 1;
  select id into v_c1 from public.rubric_criteria where rubric_version_id=v_rv order by sort_order limit 1;
  select id into v_c2 from public.rubric_criteria where rubric_version_id=v_rv order by sort_order offset 1 limit 1;
  select id into v_c3 from public.rubric_criteria where rubric_version_id=v_rv order by sort_order offset 2 limit 1;
  insert into auth.users(id,email) values (v_user,'zz-admin@example.invalid');
  insert into public.user_roles(user_id,role) values (v_user,'admin');
  insert into public.players(full_name) values ('ZZ info type') returning id into v_p;
  insert into public.matches(match_date) values (now()) returning id into v_m;
  insert into public.player_matches(player_id,match_id) values (v_p,v_m) returning id into v_pm;
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
    values (v_p,v_pm,v_m,v_rv,v_user,'draft') returning id into v_s;
  insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale)
    values (v_s,v_rv,v_c1,7,'scored','zz rationale for a scored criterion'),
           (v_s,v_rv,v_c2,null,'not_observed','zz not observed in this match'),(v_s,v_rv,v_c3,null,'not_applicable','zz not applicable for this role');
  update public.scouting_sessions set status='in_review' where id=v_s;

  -- default and allowed values
  insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation)
    values (v_pm,v_s,v_rv,v_c2,'c','c','zz default type') returning id, information_type into v_o, v_t;
  if v_t = 'observed' then results := results || 'default_observed:ok '; else failed := failed || 'default='||v_t||' ; '; end if;
  begin insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,information_type)
    values (v_pm,v_s,v_rv,v_c2,'c','c','zz bad','guess'); failed := failed || 'bad_type_accepted ; ';
  exception when check_violation then results := results || 'invalid_type_blocked:ok '; end;

  -- non-observed information cannot be 'high' evidence
  begin insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,information_type,evidence_level)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz stat high','statistical','high'); failed := failed || 'statistical_high_accepted ; ';
  exception when check_violation then results := results || 'statistical_high_blocked:ok '; end;
  begin insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,information_type,evidence_level)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz inf high','analytical_inference','high'); failed := failed || 'inference_high_accepted ; ';
  exception when check_violation then results := results || 'inference_high_blocked:ok '; end;
  begin insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,information_type,evidence_level)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz stat','statistical','medium'),(v_pm,v_s,v_rv,v_c1,'c','c','zz inf','analytical_inference','low');
    results := results || 'non_observed_medium_low_ok:ok ';
  exception when others then failed := failed || 'non_observed_ok: '||sqlerrm||' ; '; end;
  begin insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation,evidence_level)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz observed high','high'); results := results || 'observed_high_still_allowed:ok ';
  exception when others then failed := failed || 'observed_high: '||sqlerrm||' ; '; end;
  delete from public.observations where observation = 'zz observed high';

  -- completion: the scored criterion has only a statistic and an inference -> blocked
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  execute 'set local role authenticated';
  begin update public.scouting_sessions set status='completed', completed_at=now() where id=v_s;
    failed := failed || 'completed_without_direct_observation ; ';
    execute 'reset role'; update public.scouting_sessions set status='in_review', completed_at=null where id=v_s; execute 'set local role authenticated';
  exception when sqlstate '55000' then results := results || 'completion_needs_direct_observation:ok '; end;
  execute 'reset role';
  -- one direct observation -> completes (score 7)
  insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz direct');
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  execute 'set local role authenticated';
  begin update public.scouting_sessions set status='completed', completed_at=now() where id=v_s;
    results := results || 'completes_with_direct_observation:ok ';
  exception when others then failed := failed || 'complete_with_direct: '||sqlerrm||' ; '; end;
  execute 'reset role';
  update public.scouting_sessions set status='in_review', completed_at=null where id=v_s;

  -- a score of 9 needs two DIRECT observations; a statistic or inference does not count as the second
  update public.criterion_scores set score=9, rationale=repeat('zz long rationale ',4) where session_id=v_s and criterion_id=v_c1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  execute 'set local role authenticated';
  begin update public.scouting_sessions set status='completed', completed_at=now() where id=v_s;
    failed := failed || 'nine_with_one_direct ; ';
    execute 'reset role'; update public.scouting_sessions set status='in_review', completed_at=null where id=v_s; execute 'set local role authenticated';
  exception when sqlstate '55000' then results := results || 'nine_needs_two_direct:ok '; end;
  execute 'reset role';
  insert into public.observations(player_match_id,session_id,rubric_version_id,criterion_id,category,criterion,observation)
    values (v_pm,v_s,v_rv,v_c1,'c','c','zz direct 2');
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  execute 'set local role authenticated';
  begin update public.scouting_sessions set status='completed', completed_at=now() where id=v_s;
    results := results || 'nine_with_two_direct:ok ';
  exception when others then failed := failed || 'nine_two_direct: '||sqlerrm||' ; '; end;
  execute 'reset role';

  if failed = '' then raise exception 'OBSERVATION_INFORMATION_TYPE_TESTS_PASSED | %', results;
  else raise exception 'OBSERVATION_INFORMATION_TYPE_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
