-- Rolled-back test for public.public_report_basis(): only published reports of published players, correct counts,
-- anon may call it, nothing else is exposed. Ends with RAISE EXCEPTION 'PUBLIC_REPORT_BASIS_TESTS_PASSED|FAILED'.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_rv uuid; v_pub uuid; v_draftp uuid; v_r1 uuid; v_r2 uuid; v_r3 uuid;
  v_m1 uuid; v_m2 uuid; v_pm uuid; v_s uuid; i int; v_n int; v_mr int; v_pg text; v_vc text; v_rs text; st text; results text := ''; failed text := '';
begin
  select id into v_rv from public.rubric_versions where status in ('pilot','active') order by created_at desc limit 1;
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin');
  insert into public.players(full_name,profile_status) values ('ZZ basis published','published') returning id into v_pub;
  insert into public.players(full_name) values ('ZZ basis draft') returning id into v_draftp;
  -- report 1: published player, two sessions on two different matches; report 2: draft report; report 3: draft player's published report
  insert into public.scout_reports(player_id,evidence_grade,report_status) values (v_pub,'C','draft') returning id into v_r1;
  insert into public.scout_reports(player_id,evidence_grade,report_status) values (v_pub,'C','draft') returning id into v_r2;
  insert into public.scout_reports(player_id,evidence_grade,report_status) values (v_draftp,'C','draft') returning id into v_r3;
  for i in 1..3 loop
    insert into public.matches(match_date) values (now()) returning id into v_m1;
    insert into public.player_matches(player_id,match_id) values (case when i=3 then v_draftp else v_pub end, v_m1) returning id into v_pm;
    insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (case when i=3 then v_draftp else v_pub end, v_pm, v_m1, v_rv, v_admin, 'draft') returning id into v_s;
    insert into public.scout_report_sessions(report_id,session_id,player_id)
      values (case when i=1 or i=2 then v_r1 else v_r3 end, v_s, case when i=3 then v_draftp else v_pub end);
    if i=1 then insert into public.scout_report_sessions(report_id,session_id,player_id) values (v_r2, v_s, v_pub); end if;
  end loop;
  update public.scout_reports set report_status='review' where id in (v_r1,v_r3);
  update public.scout_reports set report_status='published' where id in (v_r1,v_r3);

  execute 'set local role anon';
  begin select count(*) into v_n from public.public_report_basis(); results := results || 'anon_can_call:ok ';
  exception when others then failed := failed || 'anon_call: '||sqlerrm||' ; '; end;
  select count(*) into v_n from public.public_report_basis() where report_id = v_r1;
  if v_n = 1 then results := results || 'published_report_listed:ok '; else failed := failed || 'r1_rows='||v_n||' ; '; end if;
  select matches_reviewed, position_group, rubric_version_code into v_mr, v_pg, v_vc from public.public_report_basis() where report_id = v_r1;
  if v_mr = 2 then results := results || 'matches_reviewed=2:ok '; else failed := failed || 'matches_reviewed='||coalesce(v_mr::text,'null')||' ; '; end if;
  if v_pg is not null and v_vc is not null then results := results || 'rubric_fields_present:ok '; else failed := failed || 'rubric_fields_missing ; '; end if;
  select count(*) into v_n from public.public_report_basis() where report_id = v_r2;
  if v_n = 0 then results := results || 'draft_report_not_listed:ok '; else failed := failed || 'draft_report_listed ; '; end if;
  select count(*) into v_n from public.public_report_basis() where report_id = v_r3;
  if v_n = 0 then results := results || 'draft_player_report_not_listed:ok '; else failed := failed || 'draft_player_listed ; '; end if;
  begin select count(*) into v_n from public.scouting_sessions; if v_n = 0 then results := results || 'sessions_still_private:ok '; else failed := failed || 'sessions_visible ; '; end if;
  exception when others then results := results || 'sessions_still_private:ok '; end;
  execute 'reset role';

  -- rubric status is reported as recorded, for each of the four statuses
  foreach st in array array['pilot','active','retired','draft'] loop
    update public.rubric_versions set status = st where id = v_rv;
    execute 'set local role anon';
    select rubric_status into v_rs from public.public_report_basis() where report_id = v_r1;
    execute 'reset role';
    if v_rs = st then results := results || 'rubric_status_'||st||':ok '; else failed := failed || 'rubric_status_'||st||'='||coalesce(v_rs,'null')||' ; '; end if;
  end loop;

  -- archiving the player removes the report from the public basis
  update public.players set profile_status='archived' where id = v_pub;
  execute 'set local role anon';
  select count(*) into v_n from public.public_report_basis() where report_id = v_r1;
  if v_n = 0 then results := results || 'archived_player_not_listed:ok '; else failed := failed || 'archived_listed ; '; end if;
  execute 'reset role';

  if failed = '' then raise exception 'PUBLIC_REPORT_BASIS_TESTS_PASSED | %', results;
  else raise exception 'PUBLIC_REPORT_BASIS_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
