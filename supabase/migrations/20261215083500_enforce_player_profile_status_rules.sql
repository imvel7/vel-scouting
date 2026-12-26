-- Player profile publication rules (draft -> published -> archived).
-- DB-level guard: only an admin may change players.profile_status; allowed transitions are exactly
--   draft -> published, published -> archived, archived -> draft (published is reachable only from draft).
-- New rows from API roles must be 'draft'. Editors keep their existing create/edit rights for every other column.
-- Public visibility is unchanged: RLS policy vel_public_read_published_players shows only 'published' players, and
-- reports of a non-published player are hidden (vel_public_read_published_reports), so archiving hides them too.
-- Maintenance connections (current_user not authenticated/anon) are not restricted, so erase_player keeps working.
--
-- Rollback:
--   DROP TRIGGER IF EXISTS players_guard_profile_status ON public.players;
--   DROP FUNCTION IF EXISTS private.guard_player_profile_status();

create or replace function private.guard_player_profile_status()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if current_user not in ('authenticated','anon') then
    return new; -- maintenance connections (migrations, SQL editor) are not restricted
  end if;
  if tg_op = 'INSERT' then
    if new.profile_status is distinct from 'draft' then
      raise exception 'New player profiles must start as drafts.' using errcode = '55000';
    end if;
    return new;
  end if;
  if new.profile_status is distinct from old.profile_status then
    if not ( (old.profile_status = 'draft'     and new.profile_status = 'published')
          or (old.profile_status = 'published' and new.profile_status = 'archived')
          or (old.profile_status = 'archived'  and new.profile_status = 'draft') ) then
      raise exception 'Player profile status change % -> % is not allowed.', old.profile_status, new.profile_status
        using errcode = '55000';
    end if;
    if not private.is_vel_admin() then
      raise exception 'Only an admin can change the publication status of a player profile.' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$function$;
revoke all on function private.guard_player_profile_status() from public, anon, authenticated;
drop trigger if exists players_guard_profile_status on public.players;
create trigger players_guard_profile_status
  before insert or update of profile_status on public.players
  for each row execute function private.guard_player_profile_status();
