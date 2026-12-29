-- Stage 2 rolled-back test: football data model, ingestion function, identity matching, source tracking,
-- duplicate prevention, bad-record isolation, conflicts, RLS/privileges, erasure suppression.
-- All names/ids are synthetic ("ZZ ..."); nothing persists. Ends with RAISE EXCEPTION 'FOOTBALL_DATA_INGESTION_TESTS_PASSED'.
do $$
declare
  v_admin uuid := gen_random_uuid(); v_editor uuid := gen_random_uuid();
  v_a uuid; v_b uuid; v_off uuid;
  v_batch jsonb; v_res jsonb; v_res2 jsonb; v_n int; v_n2 int; v_id uuid; v_p uuid; v_exist uuid;
  results text := ''; failed text := '';
begin
  insert into auth.users(id,email) values (v_admin,'zz-admin@example.invalid'),(v_editor,'zz-editor@example.invalid');
  insert into public.user_roles(user_id,role) values (v_admin,'admin'),(v_editor,'editor');
  insert into public.data_sources(source_key, display_name, source_type, access_method, licence_status, redistribution_allowed, integration_status)
    values ('zz_src_a','ZZ source A','open_data','public_file_download','open_with_attribution','no','connected_manual') returning id into v_a;
  insert into public.data_sources(source_key, display_name, source_type, access_method, integration_status)
    values ('zz_src_b','ZZ source B','statistics_provider','public_api','connected_manual') returning id into v_b;
  insert into public.data_sources(source_key, display_name, source_type, access_method)
    values ('zz_src_off','ZZ not connected','licensed_provider','not_accessible') returning id into v_off;

  -- constraints on the registry
  begin insert into public.data_sources(source_key, display_name, source_type, access_method, public_display_allowed, redistribution_allowed) values ('zz_pub','x','open_data','public_api', true, 'unknown'); failed := failed || 'public_display_without_redistribution ; ';
  exception when check_violation then results := results || 'public_display_rule:ok '; end;
  begin insert into public.data_sources(source_key, display_name, source_type, access_method) values ('Bad Key','x','open_data','public_api'); failed := failed || 'bad_source_key ; ';
  exception when check_violation then results := results || 'source_key_format:ok '; end;

  -- an existing canonical player that a source should be able to link to
  insert into public.players(full_name, date_of_birth) values ('Ömer Çelik', date '2001-02-03') returning id into v_exist;

  v_batch := $j${
   "run": {"payload_sha256": "00"},
   "competitions": [{"ext_id":"c1","name":"ZZ League","country_name":"ZZland","gender":"female","age_group":"U19"},{"ext_id":"c_bad","name":""}],
   "seasons": [{"ext_id":"s1","name":"ZZ 2026/27"}],
   "competition_seasons": [{"competition_ext_id":"c1","season_ext_id":"s1"}],
   "clubs": [{"ext_id":"t1","name":"ZZ FC","country_name":"ZZland"},{"ext_id":"t2","name":"ZZ United","country_name":"ZZland"}],
   "players": [
     {"ext_id":"p1","full_name":"Omer Celik","date_of_birth":"2001-02-03","nationality":"ZZ"},
     {"ext_id":"p2","full_name":"Ada Test","date_of_birth":"2008-05-06"},
     {"ext_id":"p3","full_name":"Bo Test"},
     {"ext_id":"p_bad"}
   ],
   "matches": [{"ext_id":"m1","competition_ext_id":"c1","season_ext_id":"s1","match_date":"2026-09-01T18:00:00Z","home_club_ext_id":"t1","away_club_ext_id":"t2","home_score":2,"away_score":1,"status":"completed"}],
   "lineups": [
     {"match_ext_id":"m1","player_ext_id":"p1","club_ext_id":"t1","is_starter":true,"shirt_number":9,"position":"Centre Forward","minutes_played":90},
     {"match_ext_id":"m1","player_ext_id":"p2","club_ext_id":"t2","is_starter":false,"shirt_number":12,"minutes_played":20},
     {"match_ext_id":"m1","player_ext_id":"p_missing","club_ext_id":"t2","is_starter":true}
   ],
   "events": [
     {"ext_id":"e1","match_ext_id":"m1","event_type":"goal","minute":10,"player_ext_id":"p1","club_ext_id":"t1"},
     {"ext_id":"e2","match_ext_id":"m1","event_type":"yellow_card","minute":50,"player_ext_id":"p2","club_ext_id":"t2"},
     {"ext_id":"e_bad","match_ext_id":"m1","event_type":"not_a_real_type","minute":1}
   ],
   "player_stats": [{"match_ext_id":"m1","player_ext_id":"p1","stat_key":"shots","value":4,"provider_stat_name":"Shots"}],
   "team_stats": [{"match_ext_id":"m1","club_ext_id":"t1","stat_key":"possession_pct","value":55.5,"unit":"percent"}]
  }$j$::jsonb;

  -- not connected / unknown source / malformed batch
  begin perform private.ingest_batch('zz_src_off', '{}'::jsonb); failed := failed || 'unconnected_ingested ; ';
  exception when sqlstate '55000' then results := results || 'unconnected_blocked:ok '; end;
  begin perform private.ingest_batch('zz_nope', '{}'::jsonb); failed := failed || 'unknown_ingested ; ';
  exception when sqlstate '22023' then results := results || 'unknown_source_blocked:ok '; end;
  begin perform private.ingest_batch('zz_src_a', '[]'::jsonb); failed := failed || 'array_batch_ingested ; ';
  exception when sqlstate '22023' then results := results || 'malformed_batch_blocked:ok '; end;
  begin perform private.ingest_batch('zz_src_a', '{"players":{"a":1}}'::jsonb); failed := failed || 'bad_section_ingested ; ';
  exception when sqlstate '22023' then results := results || 'malformed_section_blocked:ok '; end;
  select count(*) into v_n from public.ingestion_runs where source_id in (v_a, v_off);
  if v_n = 0 then results := results || 'rejected_batches_leave_no_run:ok '; else failed := failed || 'run_left_behind ; '; end if;

  -- first import
  v_res := private.ingest_batch('zz_src_a', v_batch);
  if (v_res->>'rejected')::int = 4 and (v_res->>'created')::int > 0 then results := results || 'first_import_counts:ok '; else failed := failed || 'first_import_counts('||v_res::text||') ; '; end if;
  if (select status from public.ingestion_runs where id = (v_res->>'run_id')::uuid) = 'partial' then results := results || 'run_partial:ok '; else failed := failed || 'run_not_partial ; '; end if;
  select count(*) into v_n from public.ingestion_errors where run_id = (v_res->>'run_id')::uuid and severity = 'error';
  if v_n = 4 then results := results || 'bad_records_logged:ok '; else failed := failed || 'errors_logged='||v_n||' ; '; end if;
  -- valid records around the bad ones were stored
  if (select count(*) from public.lineup_entries where source_id = v_a) = 2
     and (select count(*) from public.match_events where source_id = v_a) = 2
     and (select count(*) from public.player_match_stats where source_id = v_a) = 1
     and (select count(*) from public.team_match_stats where source_id = v_a) = 1 then results := results || 'bad_records_isolated:ok '; else failed := failed || 'isolation ; '; end if;
  if exists (select 1 from public.player_match_stats where stat_origin <> 'provider_reported') then failed := failed || 'stat_origin ; '; end if;

  -- identity: exact name+DOB links to the existing player, no duplicate
  select player_id into v_id from public.source_entity_links where source_id = v_a and entity_type = 'player' and external_id = 'p1';
  if v_id = v_exist and (select link_status from public.source_entity_links where source_id = v_a and external_id = 'p1') = 'auto_exact'
     and (select count(*) from public.players where full_name in ('Omer Celik','Ömer Çelik')) = 1 then results := results || 'identity_exact_match:ok '; else failed := failed || 'identity_exact ; '; end if;
  -- canonical name of the existing player was not overwritten by the source spelling
  if (select full_name from public.players where id = v_exist) = 'Ömer Çelik'
     and exists (select 1 from public.source_field_values where player_id = v_exist and field_name = 'full_name' and field_value = '"Omer Celik"'::jsonb) then results := results || 'no_silent_overwrite:ok '; else failed := failed || 'overwrite ; '; end if;
  -- new players are drafts, never public, DOB only as staff-only source value
  if (select profile_status from public.players where id = (select player_id from public.source_entity_links where source_id = v_a and external_id = 'p2')) = 'draft'
     and (select date_of_birth from public.players where id = (select player_id from public.source_entity_links where source_id = v_a and external_id = 'p2')) is null then results := results || 'new_player_draft_no_dob_in_players:ok '; else failed := failed || 'new_player_privacy ; '; end if;

  -- second identical import: nothing duplicated
  select count(*) into v_n from public.players;
  v_res2 := private.ingest_batch('zz_src_a', v_batch);
  select count(*) into v_n2 from public.players;
  if (v_res2->>'created')::int = 0 and (v_res2->>'updated')::int = 0 and v_n = v_n2 then results := results || 'reimport_idempotent:ok '; else failed := failed || 'reimport('||v_res2::text||') ; '; end if;
  if (select count(*) from public.matches where match_status = 'completed' and home_score = 2) = 1
     and (select count(*) from public.competitions where name = 'ZZ League') = 1 then results := results || 'no_duplicate_rows:ok '; else failed := failed || 'duplicates ; '; end if;

  -- updated lineup data is applied and counted as an update
  v_res2 := private.ingest_batch('zz_src_a', jsonb_build_object('lineups', jsonb_build_array(jsonb_build_object('match_ext_id','m1','player_ext_id','p1','club_ext_id','t1','is_starter',true,'shirt_number',10,'minutes_played',90))));
  if (v_res2->>'updated')::int = 1 and (select shirt_number from public.lineup_entries where source_id = v_a and player_id = v_exist) = 10 then results := results || 'update_applied:ok '; else failed := failed || 'update_path('||v_res2::text||') ; '; end if;

  -- one failing source does not touch another source's data
  select count(*) into v_n from public.lineup_entries where source_id = v_a;
  begin perform private.ingest_batch('zz_src_b', '{"players":"nope"}'::jsonb); exception when others then null; end;
  perform private.record_failed_ingestion('zz_src_b', 'simulated outage');
  select count(*) into v_n2 from public.lineup_entries where source_id = v_a;
  if v_n = v_n2 and (select status from public.ingestion_runs where source_id = v_b order by started_at desc limit 1) = 'failed' then results := results || 'source_failure_isolated:ok '; else failed := failed || 'source_isolation ; '; end if;

  -- second source: same person under another id links to the same player; conflicting value is kept, not merged
  v_res := private.ingest_batch('zz_src_b', '{"players":[{"ext_id":"b-77","full_name":"OMER ÇELİK","date_of_birth":"2001-02-03","nationality":"YY"}]}'::jsonb);
  if (select player_id from public.source_entity_links where source_id = v_b and external_id = 'b-77') = v_exist then results := results || 'cross_source_identity:ok '; else failed := failed || 'cross_source_identity ; '; end if;
  if (v_res->>'conflicts_opened')::int = 1
     and (select count(*) from public.data_conflicts where player_id = v_exist and field_name = 'nationality' and status = 'open') = 1
     and (select count(*) from public.data_conflict_values cv join public.data_conflicts c on c.id = cv.conflict_id where c.player_id = v_exist and c.field_name = 'nationality') = 2 then results := results || 'conflict_recorded:ok '; else failed := failed || 'conflict_recorded('||v_res::text||') ; '; end if;
  v_res := private.ingest_batch('zz_src_b', '{"players":[{"ext_id":"b-77","full_name":"OMER ÇELİK","date_of_birth":"2001-02-03","nationality":"YY"}]}'::jsonb);
  if (v_res->>'conflicts_opened')::int = 0 then results := results || 'conflict_not_duplicated:ok '; else failed := failed || 'conflict_duplicated ; '; end if;
  -- same name without DOB certainty: new draft player + review candidate, never auto-merged
  v_res := private.ingest_batch('zz_src_b', '{"players":[{"ext_id":"b-88","full_name":"Bo Test"}]}'::jsonb);
  select player_id into v_p from public.source_entity_links where source_id = v_b and external_id = 'b-88';
  if v_p is not null and v_p <> (select player_id from public.source_entity_links where source_id = v_a and external_id = 'p3')
     and exists (select 1 from public.player_identity_candidates c join public.source_entity_links l on l.id = c.link_id where l.source_id = v_b and l.external_id = 'b-88' and c.status = 'pending') then results := results || 'uncertain_identity_goes_to_review:ok '; else failed := failed || 'uncertain_identity ; '; end if;

  -- ---------------- RLS / privileges
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role anon';
  begin perform 1 from public.data_sources limit 1; failed := failed || 'anon_read_sources ; '; exception when insufficient_privilege then results := results || 'anon_no_access:ok '; end;
  begin perform 1 from public.lineup_entries limit 1; failed := failed || 'anon_read_lineups ; '; exception when insufficient_privilege then null; end;
  begin perform private.ingest_batch('zz_src_a', '{}'::jsonb); failed := failed || 'anon_ingest ; '; exception when insufficient_privilege then null; end;
  execute 'reset role';
  execute 'set local role authenticated';
  select count(*) into v_n from public.data_sources;
  if v_n >= 3 then results := results || 'editor_reads:ok '; else failed := failed || 'editor_read_sources='||v_n||' ; '; end if;
  begin perform private.ingest_batch('zz_src_a', '{}'::jsonb); failed := failed || 'editor_ingest ; '; exception when insufficient_privilege then results := results || 'editor_cannot_ingest:ok '; end;
  begin insert into public.lineup_entries(match_id, player_id, source_id, is_starter) select match_id, player_id, source_id, true from public.lineup_entries limit 1; failed := failed || 'editor_write_lineup ; '; exception when insufficient_privilege then null; end;
  begin update public.player_match_stats set stat_value = 99; failed := failed || 'editor_update_stats ; '; exception when insufficient_privilege then null; end;
  begin insert into public.data_sources(source_key, display_name, source_type, access_method) values ('zz_editor','x','open_data','public_api'); failed := failed || 'editor_created_source ; ';
  exception when insufficient_privilege or others then if sqlstate in ('42501') then results := results || 'editor_cannot_edit_sources:ok '; else failed := failed || 'editor_source_err '||sqlerrm||' ; '; end if; end;
  -- editor resolves the conflict (needs note + own uid)
  select id into v_id from public.data_conflicts where player_id = v_exist and field_name = 'nationality' and status = 'open';
  begin update public.data_conflicts set status = 'resolved', resolved_at = now(), resolved_by = v_editor where id = v_id; failed := failed || 'resolved_without_note ; ';
  exception when check_violation then results := results || 'resolution_needs_note:ok '; end;
  begin update public.data_conflicts set status = 'resolved', resolution_note = 'ZZ checked', resolved_at = now(), resolved_by = v_admin where id = v_id; failed := failed || 'resolved_as_someone_else ; ';
  exception when insufficient_privilege then results := results || 'resolver_must_be_self:ok '; end;
  update public.data_conflicts set status = 'resolved', resolution_note = 'ZZ checked', resolved_at = now(), resolved_by = v_editor where id = v_id;
  if (select status from public.data_conflicts where id = v_id) = 'resolved' then results := results || 'editor_resolves_conflict:ok '; else failed := failed || 'resolve_failed ; '; end if;
  begin update public.data_conflicts set field_name = 'x' where id = v_id; failed := failed || 'conflict_field_edited ; '; exception when insufficient_privilege then null; end;
  execute 'reset role';
  -- resolving kept both source values
  if (select count(*) from public.source_field_values where player_id = v_exist and field_name = 'nationality') = 2 then results := results || 'values_kept_after_resolution:ok '; else failed := failed || 'values_lost ; '; end if;

  -- admin may edit the source registry
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';
  update public.data_sources set reliability_tier = 'B' where id = v_b;
  if (select reliability_tier from public.data_sources where id = v_b) = 'B' then results := results || 'admin_edits_sources:ok '; else failed := failed || 'admin_edit ; '; end if;

  -- regression guard: staff (editor) can still delete a player directly; the deletion is remembered for ingestion
  select id into v_p from public.players where full_name = 'Bo Test' limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_editor::text, true);
  execute 'set local role authenticated';
  begin
    delete from public.players where id = v_p;
    execute 'reset role';
    if not exists (select 1 from public.players where id = v_p) and exists (select 1 from public.source_ingest_suppressions where external_id in ('p3','b-88')) then results := results || 'editor_delete_player_still_works:ok ';
    else failed := failed || 'editor_delete_not_remembered ; '; end if;
  exception when others then execute 'reset role'; failed := failed || 'editor_delete_player_broken: '||sqlerrm||' ; '; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  execute 'set local role authenticated';

  -- erasure: links/values disappear and the source cannot silently bring the person back
  perform public.erase_player(v_exist, 'Ömer Çelik');
  execute 'reset role';
  if not exists (select 1 from public.source_entity_links where player_id = v_exist) and not exists (select 1 from public.source_field_values where player_id = v_exist)
     and not exists (select 1 from public.lineup_entries where player_id = v_exist) then results := results || 'erasure_cascades:ok '; else failed := failed || 'erasure_leftovers ; '; end if;
  if exists (select 1 from public.source_ingest_suppressions where source_id = v_a and external_id = 'p1') then results := results || 'erasure_remembered:ok '; else failed := failed || 'no_suppression ; '; end if;
  select count(*) into v_n from public.players;
  perform private.ingest_batch('zz_src_a', v_batch);
  select count(*) into v_n2 from public.players;
  if v_n = v_n2 and not exists (select 1 from public.players where full_name = 'Omer Celik') then results := results || 'erased_player_not_reimported:ok '; else failed := failed || 'reimported ; '; end if;

  -- constraint spot checks
  begin insert into public.player_match_stats(match_id, player_id, source_id, stat_key, stat_value, stat_origin)
    select match_id, player_id, source_id, 'x_derived', 1, 'derived' from public.lineup_entries limit 1; failed := failed || 'derived_stat_allowed ; ';
  exception when check_violation then results := results || 'derived_stats_rejected:ok '; end;
  begin insert into public.source_entity_links(source_id, entity_type, external_id, club_id, link_status) select v_a, 'player', 'zz-mismatch', id, 'auto_new' from public.clubs limit 1; failed := failed || 'link_type_mismatch ; ';
  exception when check_violation then results := results || 'link_type_checked:ok '; end;

  if failed <> '' then raise exception 'FOOTBALL_DATA_INGESTION_TESTS_FAILED: % | passed: %', failed, results; end if;
  raise exception 'FOOTBALL_DATA_INGESTION_TESTS_PASSED: %', results;
end $$;
