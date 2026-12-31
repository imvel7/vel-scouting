-- Stage 5 release hardening.
-- 1) Public read policies applied to `anon, authenticated`. An authenticated account WITHOUT a staff role (for example a self-registered
--    user, if Auth sign-ups are enabled in the project) could therefore read every column of published players, including date_of_birth
--    (the column-level restriction exists only for the anon role). The public site uses the anon role, so the public policies are narrowed
--    to anon. Staff keep full access through the existing vel_staff_manage_* policies.
-- 2) Nothing stopped an admin from removing or demoting the last admin through the API (self lock-out). A guard trigger now blocks that.
-- Forward-only, like every migration here: apply once, in order. No data is changed.

drop policy if exists vel_public_read_published_players on public.players;
create policy vel_public_read_published_players on public.players as permissive for select to anon
  using (profile_status = 'published'::text);

drop policy if exists vel_public_read_published_reports on public.scout_reports;
create policy vel_public_read_published_reports on public.scout_reports as permissive for select to anon
  using ((report_status = 'published'::text) and exists (select 1 from public.players p where p.id = scout_reports.player_id and p.profile_status = 'published'::text));

drop policy if exists vel_public_read_linked_clubs on public.clubs;
create policy vel_public_read_linked_clubs on public.clubs as permissive for select to anon
  using (exists (select 1 from public.players p where p.current_club_id = clubs.id and p.profile_status = 'published'::text));

create or replace function private.guard_last_admin()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
declare v_other_admins integer;
begin
  if current_user not in ('authenticated','anon') then
    return coalesce(new, old);
  end if;
  if old.role = 'admin' and (tg_op = 'DELETE' or new.role is distinct from 'admin' or new.user_id is distinct from old.user_id) then
    perform pg_advisory_xact_lock(hashtext('vel.user_roles.last_admin'));
    select count(*) into v_other_admins from public.user_roles r where r.role = 'admin' and r.user_id <> old.user_id;
    if v_other_admins = 0 then
      raise exception 'The last admin cannot be removed or demoted. Add another admin first.' using errcode = '55000';
    end if;
  end if;
  return coalesce(new, old);
end;
$function$;
revoke all on function private.guard_last_admin() from public, anon, authenticated;

drop trigger if exists user_roles_guard_last_admin on public.user_roles;
create trigger user_roles_guard_last_admin before update or delete on public.user_roles
  for each row execute function private.guard_last_admin();
