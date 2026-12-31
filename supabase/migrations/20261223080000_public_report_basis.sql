-- Public report basis (methodology transparency on the public page).
-- Returns, only for PUBLISHED reports of PUBLISHED players, what the public page may say about how a report was built:
-- number of distinct matches reviewed (from the linked sessions), and the rubric's position group and version code
-- (null when the linked sessions mix several rubric versions). Nothing else from sessions, scores, notes or videos is exposed.
-- SECURITY DEFINER is needed because anon has no access to scouting_sessions / rubric_versions; the WHERE/JOIN conditions
-- mirror the public read policies for players and scout_reports.
--
-- Rollback:
--   DROP FUNCTION IF EXISTS public.public_report_basis();

create or replace function public.public_report_basis()
 returns table(report_id uuid, matches_reviewed integer, position_group text, rubric_version_code text)
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select r.id,
         count(distinct s.match_id)::integer,
         case when count(distinct rv.id) = 1 then min(rv.position_group) end,
         case when count(distinct rv.id) = 1 then min(rv.version_code) end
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
