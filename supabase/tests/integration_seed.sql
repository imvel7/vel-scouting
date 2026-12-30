-- Synthetic seed for the real-stack integration test (CI only: PostgreSQL 17 + PostgREST + real supabase-js). Never applied to a live project.
-- Committed (not rolled back). All names are invented. Fixed UUIDs so the browser test can mint matching tokens.
do $$
declare
  v_admin uuid := '11111111-1111-4111-8111-111111111111'; v_ed uuid := '22222222-2222-4222-8222-222222222222';
  v_plain uuid := '33333333-3333-4333-8333-333333333333'; v_ed2 uuid := '44444444-4444-4444-8444-444444444444';
  v_rv uuid; v_meth text; v_crit uuid[]; v_club uuid; v_pub uuid; v_draft uuid; v_nor uuid; v_m uuid; v_pm uuid; v_vid uuid; v_s uuid[] := '{}'; v_x uuid;
  v_res jsonb; v_src uuid; v_run uuid; v_a uuid; v_b uuid; v_conf uuid; i int;
begin
  insert into auth.users(id,email) values (v_admin,'entegrasyon-admin@example.invalid'),(v_ed,'entegrasyon-editor@example.invalid'),(v_plain,'entegrasyon-user@example.invalid'),(v_ed2,'entegrasyon-editor2@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_ed,'editor'),(v_ed2,'editor');
  select id, methodology_version into v_rv, v_meth from public.rubric_versions where version_code = 'CI-FIXTURE-1';
  select array_agg(id order by sort_order) into v_crit from public.rubric_criteria where rubric_version_id = v_rv;
  insert into public.clubs(name,country,city) values ('Entegrasyon FC','Türkiye','İzmir') returning id into v_club;
  insert into public.players(full_name,date_of_birth,nationality,main_position,preferred_foot,height_cm,current_club_id,profile_status) values ('Entegrasyon Oyuncu','2010-03-03','Türkiye','CB','right',185,v_club,'published') returning id into v_pub;
  insert into public.players(full_name,date_of_birth,nationality,main_position,profile_status) values ('Entegrasyon Taslak','2009-01-01','Brezilya','CB','draft') returning id into v_draft;
  insert into public.players(full_name,date_of_birth,nationality,main_position,profile_status) values ('Entegrasyon Raporsuz','1999-09-09','Almanya','ST','published') returning id into v_nor;

  for i in 1..3 loop
    insert into public.matches(match_date) values (current_date - i) returning id into v_m;
    insert into public.player_matches(player_id, match_id) values (v_pub, v_m) returning id into v_pm;
    insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status,started_at) values (v_pub,v_pm,v_m,v_rv,v_ed,'draft',now()) returning id into v_x; v_s := v_s || v_x;
    insert into public.videos(match_id, source_name, video_url, video_type) values (v_m,'entegrasyon','https://example.invalid/e'||i,'full_match') returning id into v_vid;
    insert into public.scouting_session_videos(session_id, match_id, video_id, is_primary) values (v_x, v_m, v_vid, true);
    insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values
      (v_x,v_rv,v_crit[1],6+i%2,'scored','entegrasyon c1'),(v_x,v_rv,v_crit[2],5,'scored','entegrasyon c2');
    if i = 1 then
      insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values (v_x,v_rv,v_crit[3],null,'not_observed','kamera açısı bu aksiyonu göstermiyor');
    else
      insert into public.criterion_scores(session_id,rubric_version_id,criterion_id,score,applicability,rationale) values (v_x,v_rv,v_crit[3],6,'scored','entegrasyon c3');
    end if;
  end loop;
  update public.scouting_sessions set status = 'completed', completed_at = now() where id = any(v_s);

  -- report through the real RPC as the editor, then review (editor) and publish (admin) through the real status rules
  perform set_config('request.jwt.claims', json_build_object('sub', v_ed, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  v_res := public.create_multi_match_scout_report_bundle(v_pub, v_rv, current_date, v_meth, 'Cover Defender', array['Front-foot Defender'],
             'Üç ayrı maçta derinliği ve hat arkasındaki alanı tekrar tekrar kontrol etti; kanıt notu elli karakterden uzun.', 'Entegrasyon güçlü yön', 'Entegrasyon gelişim alanı', 'Entegrasyon genel değerlendirme', true, v_s, '{}'::jsonb);
  update public.scout_reports set report_status = 'review' where id = (v_res->>'report_id')::uuid;
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  update public.scout_reports set report_status = 'published' where id = (v_res->>'report_id')::uuid;
  execute 'reset role';
  -- a draft report on the draft player that must never be public
  perform set_config('vel.report_rpc','on',true);
  insert into public.scout_reports(player_id,report_date,methodology_version,report_status,final_verdict) values (v_draft,current_date,v_meth,'draft','Entegrasyon taslak rapor');

  -- Stage 2 data: a source, an ingestion run, a conflict with two source values
  insert into public.data_sources(source_key,display_name,source_type,access_method) values ('entegrasyon_kaynak','Entegrasyon Kaynak','open_data','public_api') returning id into v_src;
  insert into public.ingestion_runs(source_id,status,finished_at,records_received,records_created,summary) values (v_src,'succeeded',now(),3,3,'entegrasyon') returning id into v_run;
  insert into public.source_field_values(source_id,run_id,entity_type,player_id,field_name,field_value) values (v_src,v_run,'player',v_pub,'height_cm','185'::jsonb) returning id into v_a;
  insert into public.source_field_values(source_id,run_id,entity_type,player_id,field_name,field_value) values (v_src,v_run,'player',v_pub,'height_cm','188'::jsonb) returning id into v_b;
  insert into public.data_conflicts(entity_type,player_id,field_name) values ('player',v_pub,'height_cm') returning id into v_conf;
  insert into public.data_conflict_values(conflict_id,source_field_value_id) values (v_conf,v_a),(v_conf,v_b);
end $$;
