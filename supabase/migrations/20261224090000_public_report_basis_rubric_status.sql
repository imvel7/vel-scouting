-- Rubric status on the public report basis. public.public_report_basis() now also returns the CURRENT status of the rubric
-- version the report's sessions were scored with (draft / pilot / active / retired; null when the sessions mix several rubric versions).
-- Note: this is the rubric's status as recorded now, not a copy taken when the report was created.
-- The return type changes, so the function is dropped and recreated (same grants: anon + authenticated, read-only).
--
-- Rollback: re-apply 20261223080000_public_report_basis.sql after DROP FUNCTION IF EXISTS public.public_report_basis();

drop function if exists public.public_report_basis();
create or replace function public.public_report_basis()
 returns table(report_id uuid, matches_reviewed integer, position_group text, rubric_version_code text, rubric_status text)
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select r.id,
         count(distinct s.match_id)::integer,
         case when count(distinct rv.id) = 1 then min(rv.position_group) end,
         case when count(distinct rv.id) = 1 then min(rv.version_code) end,
         case when count(distinct rv.id) = 1 then min(rv.status) end
  from public.scout_reports r
  join public.players p on p.id = r.player_id and p.profile_status = 'published'
  join public.scout_report_sessions rs on rs.report_id = r.id
  join public.scouting_sessions s on s.id = rs.session_id
  join public.rubric_versions rv on rv.id = s.rubric_version_id
  where r.report_status = 'published'
  group by r.id
$function$;
revoke all on function public.public_report_basis() from public;
grant execute on function public.public_report_basis() to anon, authenticated;
