-- A scouting session may only use a rubric whose position group fits the player's main position.
-- Until now this was checked in the admin panel only; an API client could create e.g. a centre-back rubric session for a goalkeeper.
-- Rule (BEFORE INSERT, and BEFORE UPDATE of player_id / rubric_version_id, on scouting_sessions; API roles only):
--   the rubric's position_group must map to the player's players.main_position. The only mapping that exists is
--   centre_back <-> CB (also accepted, case-insensitive: stoper, centre-back, center-back, central defender - the same
--   aliases the panel uses). A position group without a mapping, or a player without a main position, is rejected (fail closed):
--   a mapping is added deliberately, together with the rubric of that group. No other rubric is assumed to exist.
-- Existing sessions and reports are not touched. Updates that do not change player_id or rubric_version_id (status changes,
-- notes, completion) do not fire the trigger, so already-existing mismatched sessions can still be completed or locked.
-- Maintenance connections (current_user not authenticated/anon: migrations, SQL editor, erase_player) are not restricted,
-- like the other guard triggers. errcode 23514 (check_violation).
--
-- Rollback:
--   DROP TRIGGER IF EXISTS scouting_sessions_validate_rubric_position ON public.scouting_sessions;
--   DROP FUNCTION IF EXISTS private.validate_session_rubric_position();

create or replace function private.validate_session_rubric_position()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare
  v_group text;
  v_position text;
begin
  if current_user not in ('authenticated','anon') then
    return new; -- maintenance connections are not restricted
  end if;
  if tg_op = 'UPDATE' and new.player_id is not distinct from old.player_id
     and new.rubric_version_id is not distinct from old.rubric_version_id then
    return new;
  end if;
  select position_group into v_group from public.rubric_versions where id = new.rubric_version_id;
  select main_position into v_position from public.players where id = new.player_id;
  -- the only mapping that exists: centre_back <-> CB (aliases as in the panel); any other group fails closed
  if not coalesce(v_group = 'centre_back'
                  and lower(btrim(coalesce(v_position,''))) in ('cb','stoper','centre-back','center-back','central defender'), false) then
    raise exception 'Rubric position group "%" does not fit the player''s main position "%".', coalesce(v_group,'?'), coalesce(v_position,'not recorded')
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

revoke all on function private.validate_session_rubric_position() from public, anon, authenticated;

drop trigger if exists scouting_sessions_validate_rubric_position on public.scouting_sessions;
create trigger scouting_sessions_validate_rubric_position
  before insert or update of player_id, rubric_version_id on public.scouting_sessions
  for each row execute function private.validate_session_rubric_position();
