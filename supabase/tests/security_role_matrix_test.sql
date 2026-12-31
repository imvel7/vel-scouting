-- Stage 5: security matrix on the REAL database privileges (anon, signed-in user without a role, editor, admin).
-- Nothing here goes through the UI or a fake client. Synthetic data only. Ends with RAISE EXCEPTION 'SECURITY_ROLE_MATRIX_TESTS_PASSED'.
create function pg_temp.become(p_role text, p_uid uuid) returns void language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', case when p_uid is null then '{"role":"anon"}' else json_build_object('sub', p_uid, 'role', p_role)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  execute format('set local role %I', p_role);
end $f$;
-- Runs one statement and reports what happened: 'ok:<rows>' or the SQLSTATE.
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute p_sql; get diagnostics n = row_count; return 'ok:' || n;
exception when others then return sqlstate;
end $f$;
create function pg_temp.cnt(p_sql text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'select count(*) from (' || p_sql || ') q' into n; return 'n:' || n;
exception when others then return sqlstate;
end $f$;

do $$
declare
  v_admin uuid := gen_random_uuid(); v_admin2 uuid := gen_random_uuid(); v_ed uuid := gen_random_uuid(); v_plain uuid := gen_random_uuid(); v_other uuid := gen_random_uuid();
  v_pub uuid; v_draft uuid; v_club uuid; v_club2 uuid; v_comp uuid; v_comp2 uuid; v_m1 uuid; v_m2 uuid; v_m3 uuid; v_src uuid; v_conf uuid; v_rep_pub uuid;
  results text := ''; failed text := '';
  r text; fn text;
begin
  insert into auth.users(id,email) values (v_admin,'a1@example.invalid'),(v_admin2,'a2@example.invalid'),(v_ed,'e@example.invalid'),(v_plain,'p@example.invalid'),(v_other,'o@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_ed,'editor');
  insert into public.clubs(name) values ('ZZ Club') returning id into v_club;
  insert into public.players(full_name,date_of_birth,profile_status,main_position,current_club_id) values ('ZZ published minor','2010-05-05','published','CB',v_club) returning id into v_pub;
  insert into public.players(full_name,date_of_birth,profile_status,main_position) values ('ZZ draft player','2009-01-01','draft','CB') returning id into v_draft;
  -- public match context: one match of a published player, one of a draft player, one without any player
  insert into public.clubs(name) values ('ZZ Opponent') returning id into v_club2;
  insert into public.competitions(name) values ('ZZ Cup') returning id into v_comp;
  insert into public.competitions(name) values ('ZZ Hidden Cup') returning id into v_comp2;
  insert into public.matches(home_club_id,away_club_id,competition_id,match_status) values (v_club,v_club2,v_comp,'completed') returning id into v_m1;
  insert into public.matches(competition_id,match_status) values (v_comp2,'completed') returning id into v_m2;
  insert into public.matches(match_status) values ('completed') returning id into v_m3;
  insert into public.player_matches(player_id,match_id) values (v_pub,v_m1),(v_draft,v_m2);
  perform set_config('vel.report_rpc','on',true);
  insert into public.scout_reports(player_id,report_date,methodology_version,report_status) values (v_pub,current_date,'0.8','published') returning id into v_rep_pub;
  insert into public.scout_reports(player_id,report_date,methodology_version,report_status) values (v_pub,current_date,'0.8','draft'),(v_pub,current_date,'0.8','review'),(v_pub,current_date,'0.8','archived'),(v_draft,current_date,'0.8','published');
  insert into public.data_sources(source_key,display_name,source_type,access_method) values ('zz_sec_src','ZZ','open_data','public_api') returning id into v_src;
  insert into public.data_conflicts(entity_type,player_id,field_name) values ('player',v_pub,'height_cm') returning id into v_conf;

  -- ================================================================ anon
  perform pg_temp.become('anon', null);
  r := pg_temp.cnt($q$select 1 from public.players where full_name like 'ZZ%'$q$);
  if r = 'n:1' then results := results || 'anon_sees_only_published_player:ok '; else failed := failed || 'anon_players('||r||') ; '; end if;
  r := pg_temp.cnt(format($q$select 1 from public.matches where id in (%L,%L,%L)$q$, v_m1, v_m2, v_m3));
  if r = 'n:1' then results := results || 'anon_sees_only_match_of_published_player:ok '; else failed := failed || 'anon_matches('||r||') ; '; end if;
  r := pg_temp.cnt($q$select 1 from public.competitions where name like 'ZZ%'$q$);
  if r = 'n:1' then results := results || 'anon_sees_only_competition_of_public_match:ok '; else failed := failed || 'anon_competitions('||r||') ; '; end if;
  r := pg_temp.cnt($q$select 1 from public.clubs where name like 'ZZ%'$q$);
  if r = 'n:2' then results := results || 'anon_sees_clubs_of_public_match:ok '; else failed := failed || 'anon_clubs('||r||') ; '; end if;
  r := pg_temp.cnt(format($q$select 1 from public.player_matches where match_id in (%L,%L)$q$, v_m1, v_m2));
  if r = 'n:1' then results := results || 'anon_sees_only_published_player_matches:ok '; else failed := failed || 'anon_player_matches('||r||') ; '; end if;
  r := pg_temp.try($q$select role_played from public.player_matches$q$);
  if r = '42501' then results := results || 'anon_cannot_read_role_played:ok '; else failed := failed || 'anon_role_played('||r||') ; '; end if;
  r := pg_temp.try($q$select match_duration from public.matches$q$);
  if r = '42501' then results := results || 'anon_cannot_read_match_duration:ok '; else failed := failed || 'anon_match_duration('||r||') ; '; end if;
  r := pg_temp.try($q$select date_of_birth from public.players$q$);
  if r = '42501' then results := results || 'anon_cannot_read_dob:ok '; else failed := failed || 'anon_dob('||r||') ; '; end if;
  r := pg_temp.cnt($q$select 1 from public.scout_reports$q$);
  if r = 'n:1' then results := results || 'anon_sees_only_published_report_of_published_player:ok '; else failed := failed || 'anon_reports('||r||') ; '; end if;
  r := pg_temp.try($q$select report_snapshot from public.report_versions$q$);
  if r = '42501' then results := results || 'anon_no_report_snapshots:ok '; else failed := failed || 'anon_snapshots('||r||') ; '; end if;
  foreach fn in array array['scouting_sessions','criterion_scores','observations','user_roles','data_conflicts','data_sources','videos','rubric_criteria','lineup_entries','ingestion_runs','player_identity_candidates'] loop
    r := pg_temp.try('select 1 from public.'||fn||' limit 1');
    if r <> '42501' then failed := failed || 'anon_reads_'||fn||'('||r||') ; '; end if;
  end loop;
  results := results || 'anon_private_tables_denied:checked ';
  r := pg_temp.try($q$insert into public.players(full_name) values ('ZZ hack')$q$);
  if r = '42501' then results := results || 'anon_cannot_insert_player:ok '; else failed := failed || 'anon_insert('||r||') ; '; end if;
  r := pg_temp.try($q$update public.players set full_name = 'ZZ hacked' where full_name like 'ZZ%'$q$);
  if r = '42501' then results := results || 'anon_cannot_update_player:ok '; else failed := failed || 'anon_update('||r||') ; '; end if;
  r := pg_temp.try($q$delete from public.scout_reports$q$);
  if r = '42501' then results := results || 'anon_cannot_delete_reports:ok '; else failed := failed || 'anon_delete('||r||') ; '; end if;
  r := pg_temp.try('select public.erase_player('''||v_pub||'''::uuid, ''ZZ published minor'')');
  if r = '42501' then results := results || 'anon_cannot_erase_player:ok '; else failed := failed || 'anon_erase('||r||') ; '; end if;
  r := pg_temp.try('select public.session_rater_comparison('''||gen_random_uuid()||'''::uuid)');
  if r = '42501' then results := results || 'anon_no_rater_comparison:ok '; else failed := failed || 'anon_rater('||r||') ; '; end if;
  r := pg_temp.cnt($q$select * from public.public_report_basis() b where b.report_id not in (select id from public.scout_reports where report_status = 'published')$q$);
  if r = 'n:0' then results := results || 'public_report_basis_published_only:ok '; else failed := failed || 'basis('||r||') ; '; end if;
  -- privilege catalog: anything new that anon can execute or read must be a conscious decision
  execute 'reset role';
  if (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','private') and has_function_privilege('anon',p.oid,'execute')) = 'public_report_basis,set_updated_at'
    then results := results || 'anon_execute_allowlist:ok '; else failed := failed || 'anon_execute_allowlist ; '; end if;
  if (select string_agg(table_name,',' order by table_name) from information_schema.role_table_grants where grantee='anon' and table_schema='public') = 'clubs'
     and not has_column_privilege('anon','public.players','date_of_birth','select')
     and (select count(*) from information_schema.column_privileges where grantee='anon' and table_schema='public' and table_name not in ('clubs','players','scout_reports','player_matches','matches','competitions','seasons')) = 0
     and (select count(*) from information_schema.column_privileges where grantee='anon' and table_schema='public' and privilege_type <> 'SELECT') = 0
    then results := results || 'anon_grant_allowlist:ok '; else failed := failed || 'anon_grant_allowlist ; '; end if;

  -- ================================================================ signed-in user without any staff role
  perform pg_temp.become('authenticated', v_plain);
  r := pg_temp.cnt($q$select 1 from public.players$q$);
  if r = 'n:0' then results := results || 'plain_user_cannot_read_player_rows_or_dob:ok '; else failed := failed || 'plain_players('||r||') ; '; end if;
  r := pg_temp.cnt($q$select 1 from public.matches$q$) || pg_temp.cnt($q$select 1 from public.player_matches$q$) || pg_temp.cnt($q$select 1 from public.competitions$q$);
  if r = 'n:0n:0n:0' then results := results || 'plain_user_sees_no_match_context:ok '; else failed := failed || 'plain_match_context('||r||') ; '; end if;
  r := pg_temp.cnt($q$select 1 from public.scout_reports$q$);
  if r = 'n:0' then results := results || 'plain_user_sees_no_reports:ok '; else failed := failed || 'plain_reports('||r||') ; '; end if;
  foreach fn in array array['scouting_sessions','criterion_scores','observations','report_versions','user_roles','data_conflicts','data_sources','ingestion_runs','lineup_entries','videos','matches','rubric_criteria','clubs'] loop
    r := pg_temp.cnt('select 1 from public.'||fn);
    if r <> 'n:0' then failed := failed || 'plain_reads_'||fn||'('||r||') ; '; end if;
  end loop;
  results := results || 'plain_user_private_tables_empty:checked ';
  r := pg_temp.try($q$insert into public.players(full_name) values ('ZZ plain insert')$q$);
  if r = '42501' then results := results || 'plain_cannot_insert_player:ok '; else failed := failed || 'plain_insert('||r||') ; '; end if;
  r := pg_temp.try('insert into public.user_roles(user_id,role) values ('''||v_plain||''',''admin'')');
  if r = '42501' then results := results || 'plain_cannot_grant_self_admin:ok '; else failed := failed || 'plain_selfgrant('||r||') ; '; end if;
  r := pg_temp.try('select public.erase_player('''||v_pub||'''::uuid, ''ZZ published minor'')');
  if r <> 'ok:1' then results := results || 'plain_cannot_erase:ok '; else failed := failed || 'plain_erase ; '; end if;
  r := pg_temp.try('select public.session_rater_comparison('''||gen_random_uuid()||'''::uuid)');
  if r = '42501' then results := results || 'plain_no_rater_comparison:ok '; else failed := failed || 'plain_rater('||r||') ; '; end if;
  r := pg_temp.try('select public.create_scout_report_bundle('''||v_pub||'''::uuid, current_date, ''0.8'', null, ''{}'', null, null, null, null, false, ''{}''::uuid[], ''{}''::jsonb)');
  if r <> 'ok:1' then results := results || 'plain_cannot_create_report:ok '; else failed := failed || 'plain_create_report ; '; end if;

  -- ================================================================ editor
  perform pg_temp.become('authenticated', v_ed);
  r := pg_temp.cnt($q$select 1 from public.players where full_name like 'ZZ%'$q$);
  if r = 'n:2' then results := results || 'editor_reads_all_players:ok '; else failed := failed || 'editor_players('||r||') ; '; end if;
  r := pg_temp.try('update public.user_roles set role = ''admin'' where user_id = '''||v_ed||'''');
  if r = 'ok:0' or r = '42501' then results := results || 'editor_cannot_promote_self:ok '; else failed := failed || 'editor_promote('||r||') ; '; end if;
  r := pg_temp.try('insert into public.user_roles(user_id,role) values ('''||v_other||''',''admin'')');
  if r = '42501' then results := results || 'editor_cannot_grant_roles:ok '; else failed := failed || 'editor_grant('||r||') ; '; end if;
  r := pg_temp.try('delete from public.user_roles where user_id = '''||v_admin||'''');
  if r = 'ok:0' or r = '42501' then results := results || 'editor_cannot_remove_admin:ok '; else failed := failed || 'editor_remove_admin('||r||') ; '; end if;
  r := pg_temp.try('select public.erase_player('''||v_pub||'''::uuid, ''ZZ published minor'')');
  if r <> 'ok:1' then results := results || 'editor_cannot_erase_player:ok '; else failed := failed || 'editor_erase ; '; end if;
  r := pg_temp.try('update public.scout_reports set report_status = ''published'' where report_status = ''review''');
  if r <> 'ok:1' then results := results || 'editor_cannot_publish_report:ok('||r||') '; else failed := failed || 'editor_publish ; '; end if;
  r := pg_temp.try('update public.players set profile_status = ''published'' where id = '''||v_draft||'''');
  if r <> 'ok:1' then results := results || 'editor_cannot_publish_player:ok('||r||') '; else failed := failed || 'editor_publish_player ; '; end if;
  r := pg_temp.try('insert into public.data_sources(source_key,display_name,source_type,access_method) values (''zz_ed'',''x'',''open_data'',''public_api'')');
  if r = '42501' then results := results || 'editor_cannot_register_sources:ok '; else failed := failed || 'editor_sources('||r||') ; '; end if;
  r := pg_temp.try('update public.data_sources set licence_status = ''open'' where id = '''||v_src||'''');
  if r = 'ok:0' or r = '42501' then results := results || 'editor_cannot_change_licence:ok '; else failed := failed || 'editor_licence('||r||') ; '; end if;
  r := pg_temp.try('delete from public.source_ingest_suppressions');
  if r = 'ok:0' or r = '42501' then results := results || 'editor_cannot_clear_erasure_suppressions:ok '; else failed := failed || 'editor_suppress('||r||') ; '; end if;
  r := pg_temp.try('insert into public.ingestion_runs(source_id) values ('''||v_src||''')');
  if r = '42501' then results := results || 'editor_cannot_fake_ingestion_runs:ok '; else failed := failed || 'editor_runs('||r||') ; '; end if;
  r := pg_temp.try('update public.data_conflicts set status=''resolved'', resolution_note=''x'', resolved_by = '''||v_other||''', resolved_at=now() where id = '''||v_conf||'''');
  if r = '42501' or r = 'ok:0' then results := results || 'editor_cannot_sign_conflict_as_someone_else:ok '; else failed := failed || 'editor_conflict_forgery('||r||') ; '; end if;
  r := pg_temp.try('update public.data_conflicts set status=''resolved'', resolution_note=''checked against official register'', resolved_by = '''||v_ed||''', resolved_at=now() where id = '''||v_conf||'''');
  if r = 'ok:1' then results := results || 'editor_resolves_conflict_as_self:ok '; else failed := failed || 'editor_conflict('||r||') ; '; end if;
  r := pg_temp.try($q$update public.players set date_of_birth = '2000-01-01' where full_name like 'ZZ draft%'$q$);
  if r = 'ok:1' then results := results || 'editor_manages_player_records:ok '; else failed := failed || 'editor_manage('||r||') ; '; end if;

  -- ================================================================ admin and the last-admin guard
  -- the CI fixture keeps its own admin; remove it inside this rolled-back test so v_admin is really the only admin
  execute 'reset role';
  delete from public.user_roles where user_id not in (v_admin, v_ed);
  perform pg_temp.become('authenticated', v_admin);
  r := pg_temp.try('insert into public.user_roles(user_id,role) values ('''||v_admin2||''',''admin'')');
  if r = 'ok:1' then results := results || 'admin_can_grant_roles:ok '; else failed := failed || 'admin_grant('||r||') ; '; end if;
  r := pg_temp.try('update public.user_roles set role = ''editor'' where user_id = '''||v_admin2||'''');
  if r = 'ok:1' then results := results || 'admin_can_demote_another_admin:ok '; else failed := failed || 'admin_demote('||r||') ; '; end if;
  r := pg_temp.try('update public.user_roles set role = ''editor'' where user_id = '''||v_admin||'''');
  if r = '55000' then results := results || 'last_admin_cannot_be_demoted:ok '; else failed := failed || 'last_admin_demote('||r||') ; '; end if;
  r := pg_temp.try('delete from public.user_roles where user_id = '''||v_admin||'''');
  if r = '55000' then results := results || 'last_admin_cannot_be_deleted:ok '; else failed := failed || 'last_admin_delete('||r||') ; '; end if;
  r := pg_temp.try('update public.user_roles set role = ''admin'' where user_id = '''||v_admin2||'''');
  r := r || '/' || pg_temp.try('delete from public.user_roles where user_id = '''||v_admin2||'''');
  if r = 'ok:1/ok:1' then results := results || 'admin_can_remove_a_non_last_admin:ok '; else failed := failed || 'admin_remove_other('||r||') ; '; end if;
  -- maintenance connections (migrations, support) are not blocked by the guard
  execute 'reset role';
  r := pg_temp.try('update public.user_roles set role = ''editor'' where user_id = '''||v_admin||'''');
  if r = 'ok:1' then results := results || 'maintenance_connection_not_blocked:ok '; else failed := failed || 'maintenance('||r||') ; '; end if;

  if failed <> '' then raise exception 'SECURITY_ROLE_MATRIX_TESTS_FAILED: % | passed: %', failed, results; end if;
  raise exception 'SECURITY_ROLE_MATRIX_TESTS_PASSED: %', results;
end $$;
