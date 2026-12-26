-- Rolled-back test: a scouting session may only use a rubric whose position group fits the player's main position
-- (checked in the database, for editor and admin separately). Ends with RAISE EXCEPTION 'SESSION_RUBRIC_POSITION_TESTS_PASSED|FAILED'.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_editor uuid := gen_random_uuid(); v_u uuid; v_role text;
  v_cb_rv uuid; v_other_rv uuid; v_m uuid; v_pm_cb uuid; v_pm_gk uuid; v_pm_null uuid; v_pm_alias uuid;
  v_p_cb uuid; v_p_gk uuid; v_p_null uuid; v_p_alias uuid; v_s uuid; v_legacy uuid; v_n int; results text := ''; failed text := '';
begin
  -- own rubric rows (the CI fixture rubric has the group 'ci'); rolled back with everything else
  insert into public.rubric_versions(version_code, position_group, methodology_version, scoring_anchors_version, status, source_document)
    values ('ZZ-CB-'||left(gen_random_uuid()::text,8), 'centre_back', '0', '0', 'draft', 'zz') returning id into v_cb_rv;
  insert into public.rubric_versions(version_code, position_group, methodology_version, scoring_anchors_version, status, source_document)
    values ('ZZ-NOMAP-'||left(gen_random_uuid()::text,8), 'goalkeeper', '0', '0', 'draft', 'zz') returning id into v_other_rv;
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid'),(v_editor,'zz-editor@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_editor,'editor');
  insert into public.matches(match_date) values (now()) returning id into v_m;
  insert into public.players(full_name, main_position) values ('ZZ cb', 'CB') returning id into v_p_cb;
  insert into public.players(full_name, main_position) values ('ZZ gk', 'GK') returning id into v_p_gk;
  insert into public.players(full_name, main_position) values ('ZZ nopos', null) returning id into v_p_null;
  insert into public.players(full_name, main_position) values ('ZZ alias', ' Stoper ') returning id into v_p_alias;
  insert into public.player_matches(player_id,match_id) values (v_p_cb, v_m) returning id into v_pm_cb;
  insert into public.player_matches(player_id,match_id) values (v_p_gk, v_m) returning id into v_pm_gk;
  insert into public.player_matches(player_id,match_id) values (v_p_null, v_m) returning id into v_pm_null;
  insert into public.player_matches(player_id,match_id) values (v_p_alias, v_m) returning id into v_pm_alias;
  -- legacy mismatched session created by the maintenance role (as if it existed before this rule)
  insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
    values (v_p_gk, v_pm_gk, v_m, v_cb_rv, v_admin, 'draft') returning id into v_legacy;
  results := results || 'maintenance_insert_unrestricted:ok ';

  foreach v_role in array array['editor','admin'] loop
    v_u := case v_role when 'editor' then v_editor else v_admin end;
    perform set_config('request.jwt.claims', json_build_object('sub', v_u, 'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_u::text, true);
    execute 'set local role authenticated';
    -- compatible: CB player + centre_back rubric
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_cb, v_pm_cb, v_m, v_cb_rv, v_u, 'draft') returning id into v_s;
      results := results || v_role||'_cb_player_cb_rubric:ok ';
    exception when others then failed := failed || v_role||'_cb_ok: '||sqlerrm||' ; '; end;
    -- compatible via alias ' Stoper '
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_alias, v_pm_alias, v_m, v_cb_rv, v_u, 'draft');
      results := results || v_role||'_alias_stoper:ok ';
    exception when others then failed := failed || v_role||'_alias: '||sqlerrm||' ; '; end;
    -- incompatible: goalkeeper with centre_back rubric
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_gk, v_pm_gk, v_m, v_cb_rv, v_u, 'draft'); failed := failed || v_role||'_gk_with_cb_rubric_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_gk_cb_rubric_blocked:ok ';
              when others then failed := failed || v_role||'_gk_other_error: '||sqlstate||' ; '; end;
    -- no main position recorded
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_null, v_pm_null, v_m, v_cb_rv, v_u, 'draft'); failed := failed || v_role||'_nopos_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_nopos_blocked:ok '; end;
    -- rubric group without a mapping (fail closed), for a CB player and a GK player
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_cb, v_pm_cb, v_m, v_other_rv, v_u, 'draft'); failed := failed || v_role||'_unmapped_group_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_unmapped_group_blocked:ok '; end;
    begin insert into public.scouting_sessions(player_id,player_match_id,match_id,rubric_version_id,evaluator_user_id,status)
      values (v_p_gk, v_pm_gk, v_m, v_other_rv, v_u, 'draft'); failed := failed || v_role||'_gk_unmapped_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_gk_unmapped_blocked:ok '; end;
    -- switching an existing compatible session to an incompatible rubric / player is blocked
    begin update public.scouting_sessions set rubric_version_id = v_other_rv where id = v_s; failed := failed || v_role||'_update_rubric_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_update_rubric_blocked:ok ';
              when others then failed := failed || v_role||'_update_rubric_other: '||sqlstate||' ; '; end;
    begin update public.scouting_sessions set player_id = v_p_gk where id = v_s; failed := failed || v_role||'_update_player_allowed ; ';
    exception when sqlstate '23514' then results := results || v_role||'_update_player_blocked:ok ';
              when others then failed := failed || v_role||'_update_player_other: '||sqlstate||' ; '; end;
    -- updates that do not touch player/rubric are not affected, even on the legacy mismatched session
    begin update public.scouting_sessions set private_notes = 'zz note '||v_role where id = v_legacy;
      get diagnostics v_n = row_count;
      if v_n = 1 then results := results || v_role||'_legacy_session_other_updates_ok:ok '; else failed := failed || v_role||'_legacy_note_rows='||v_n||' ; '; end if;
    exception when others then failed := failed || v_role||'_legacy_update: '||sqlerrm||' ; '; end;
    execute 'reset role';
  end loop;

  select count(*) into v_n from public.scouting_sessions where player_id = v_p_gk;
  if v_n = 1 then results := results || 'no_gk_session_besides_legacy:ok '; else failed := failed || 'gk_sessions='||v_n||' ; '; end if;
  select count(*) into v_n from public.scouting_sessions where rubric_version_id = v_other_rv;
  if v_n = 0 then results := results || 'no_session_on_unmapped_rubric:ok '; else failed := failed || 'unmapped_sessions='||v_n||' ; '; end if;

  if failed = '' then raise exception 'SESSION_RUBRIC_POSITION_TESTS_PASSED | %', results;
  else raise exception 'SESSION_RUBRIC_POSITION_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
