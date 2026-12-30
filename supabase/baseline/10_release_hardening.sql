-- Stage 5: last-admin guard (public read policies are narrowed to anon in 06_rls_policies_grants.sql).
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
