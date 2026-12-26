-- Rolled-back test for players.profile_status rules (admin-only publish/archive, allowed transitions, draft on insert,
-- anonymous visibility). Ends with RAISE EXCEPTION 'PLAYER_PROFILE_STATUS_TESTS_PASSED|FAILED'; nothing persists.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_editor uuid := gen_random_uuid();
  v_p uuid; v_pub uuid; v_r uuid; v_n int; v_st text; results text := ''; failed text := '';
begin
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid'),(v_editor,'zz-editor@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_editor,'editor');
  -- fixtures built by the maintenance role: a published player with a published report
  insert into public.players(full_name,profile_status) values ('ZZ published fixture','published') returning id into v_pub;
  insert into public.scout_reports(player_id,evidence_grade,report_status) values (v_pub,'C','draft') returning id into v_r;
  update public.scout_reports set report_status='review' where id=v_r;
  update public.scout_reports set report_status='published' where id=v_r;

  ---------------- editor ----------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role authenticated';
  begin insert into public.players(full_name) values ('ZZ editor draft') returning id into v_p;
    results := results || 'editor_insert_draft:ok ';
  exception when others then failed := failed || 'editor_insert_draft: '||sqlerrm||' ; '; end;
  select profile_status into v_st from public.players where id = v_p;
  if v_st = 'draft' then results := results || 'default_is_draft:ok '; else failed := failed || 'default_status='||coalesce(v_st,'null')||' ; '; end if;
  begin insert into public.players(full_name,profile_status) values ('ZZ editor pub','published');
    failed := failed || 'editor_insert_published ; ';
  exception when sqlstate '55000' then results := results || 'insert_published_blocked:ok '; end;
  begin insert into public.players(full_name,profile_status) values ('ZZ editor arch','archived');
    failed := failed || 'editor_insert_archived ; ';
  exception when sqlstate '55000' then results := results || 'insert_archived_blocked:ok '; end;
  begin update public.players set nationality='ZZ' where id = v_p; results := results || 'editor_edit_other_columns:ok ';
  exception when others then failed := failed || 'editor_edit: '||sqlerrm||' ; '; end;
  begin update public.players set profile_status='draft' where id = v_p; results := results || 'same_status_noop:ok ';
  exception when others then failed := failed || 'same_status_noop: '||sqlerrm||' ; '; end;
  begin update public.players set profile_status='published' where id = v_p; failed := failed || 'editor_published ; ';
  exception when sqlstate '42501' then results := results || 'editor_publish_blocked:ok '; end;
  begin update public.players set profile_status='archived' where id = v_pub; failed := failed || 'editor_archived ; ';
  exception when sqlstate '42501' then results := results || 'editor_archive_blocked:ok '; end;
  begin update public.players set profile_status='draft' where id = v_pub; failed := failed || 'editor_unpublish ; ';
  exception when sqlstate '55000' or sqlstate '42501' then results := results || 'editor_unpublish_blocked:ok '; end;
  execute 'reset role';
  select count(*) into v_n from public.players where (id=v_p and profile_status='draft') or (id=v_pub and profile_status='published');
  if v_n = 2 then results := results || 'status_unchanged_after_editor:ok '; else failed := failed || 'status_changed_by_editor ; '; end if;

  ---------------- admin ----------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin update public.players set profile_status='archived' where id = v_p; failed := failed || 'admin_draft_to_archived ; ';
  exception when sqlstate '55000' then results := results || 'draft_to_archived_blocked:ok '; end;
  begin update public.players set profile_status='draft' where id = v_pub; failed := failed || 'admin_published_to_draft ; ';
  exception when sqlstate '55000' then results := results || 'published_to_draft_blocked:ok '; end;
  begin update public.players set profile_status='bogus' where id = v_p; failed := failed || 'admin_unknown_status ; ';
  exception when sqlstate '55000' or sqlstate '23514' then results := results || 'unknown_status_blocked:ok '; end;
  begin update public.players set profile_status='published' where id = v_p; results := results || 'admin_publish:ok ';
  exception when others then failed := failed || 'admin_publish: '||sqlerrm||' ; '; end;
  execute 'reset role';

  ---------------- anonymous ----------------
  insert into public.players(full_name) values ('ZZ draft hidden');  -- maintenance insert, stays draft
  execute 'set local role anon';
  select count(*) into v_n from public.players where full_name like 'ZZ%';
  if v_n = 2 then results := results || 'anon_sees_only_published:ok '; else failed := failed || 'anon_sees='||v_n||' ; '; end if;
  select count(*) into v_n from public.players where full_name = 'ZZ draft hidden';
  if v_n = 0 then results := results || 'anon_no_draft:ok '; else failed := failed || 'anon_sees_draft ; '; end if;
  select count(*) into v_n from public.scout_reports where id = v_r;
  if v_n = 1 then results := results || 'anon_sees_published_player_report:ok '; else failed := failed || 'anon_report_hidden ; '; end if;
  begin update public.players set profile_status='published' where full_name='ZZ draft hidden'; get diagnostics v_n = row_count;
    if v_n = 0 then results := results || 'anon_update_noop:ok '; else failed := failed || 'anon_updated ; '; end if;
  exception when others then results := results || 'anon_update_blocked:ok '; end;
  begin insert into public.players(full_name) values ('ZZ anon'); failed := failed || 'anon_inserted ; ';
  exception when others then results := results || 'anon_insert_blocked:ok '; end;
  execute 'reset role';

  ---------------- admin: archive / restore ----------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin update public.players set profile_status='archived' where id = v_p; results := results || 'admin_archive:ok ';
  exception when others then failed := failed || 'admin_archive: '||sqlerrm||' ; '; end;
  begin update public.players set profile_status='published' where id = v_p; failed := failed || 'archived_to_published ; ';
  exception when sqlstate '55000' then results := results || 'archived_to_published_blocked:ok '; end;
  execute 'reset role';
  execute 'set local role anon';
  select count(*) into v_n from public.players where id = v_p;
  if v_n = 0 then results := results || 'archived_leaves_public_list:ok '; else failed := failed || 'archived_visible ; '; end if;
  execute 'reset role';
  -- archiving the fixture player hides its report as well
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  update public.players set profile_status='archived' where id = v_pub;
  execute 'reset role';
  execute 'set local role anon';
  select count(*) into v_n from public.scout_reports where id = v_r;
  if v_n = 0 then results := results || 'archived_report_hidden:ok '; else failed := failed || 'archived_report_visible ; '; end if;
  execute 'reset role';
  -- editor cannot restore; admin can, then re-publish
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role authenticated';
  begin update public.players set profile_status='draft' where id = v_p; failed := failed || 'editor_restore ; ';
  exception when sqlstate '42501' then results := results || 'editor_restore_blocked:ok '; end;
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  begin update public.players set profile_status='draft' where id = v_p;
        update public.players set profile_status='published' where id = v_p;
    results := results || 'admin_restore_and_republish:ok ';
  exception when others then failed := failed || 'admin_restore: '||sqlerrm||' ; '; end;
  -- erase_player still works on a published profile
  begin perform public.erase_player(v_p, 'ZZ editor draft'); results := results || 'erase_published_player:ok ';
  exception when others then failed := failed || 'erase: '||sqlerrm||' ; '; end;
  execute 'reset role';

  -- maintenance connection is not restricted
  begin update public.players set profile_status='draft' where id = v_pub; update public.players set profile_status='published' where id = v_pub;
    results := results || 'maintenance_unrestricted:ok ';
  exception when others then failed := failed || 'maintenance: '||sqlerrm||' ; '; end;

  if failed = '' then raise exception 'PLAYER_PROFILE_STATUS_TESTS_PASSED | %', results;
  else raise exception 'PLAYER_PROFILE_STATUS_TESTS_FAILED: % | passed: %', failed, results; end if;
end $$;
