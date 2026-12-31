-- Public club / competition / match pages.
-- Until now the anonymous role could read only published players, their published reports and the clubs they currently play for.
-- The public site now has club, competition and match pages. Minimal, read-only exposure, always anchored to a PUBLISHED player:
--   * player_matches : only rows of published players (no role_played, no staff notes)
--   * matches        : only matches in which a published player took part (no match_duration)
--   * competitions / seasons : only those used by such matches
--   * clubs          : the existing "current club of a published player" rule, plus clubs that played in such a match
-- Nothing about unpublished players becomes visible, date_of_birth stays hidden, observations / scores / report versions / sources stay private.
-- Policies are for `anon` only (see migration 11: a signed-in account without a staff role must not gain public reads).
-- Forward-only: apply once, in order. No data is changed.

grant select (id, player_id, match_id, club_id, position_played, minutes_played, created_at) on public.player_matches to anon;
grant select (id, home_club_id, away_club_id, competition_id, season_id, match_date, home_score, away_score, age_category, match_status, created_at, updated_at) on public.matches to anon;
grant select (id, name, country, competition_type) on public.competitions to anon;
grant select (id, name, start_date, end_date) on public.seasons to anon;

drop policy if exists vel_public_read_published_player_matches on public.player_matches;
create policy vel_public_read_published_player_matches on public.player_matches as permissive for select to anon
  using (exists (select 1 from public.players p where p.id = player_matches.player_id and p.profile_status = 'published'::text));

drop policy if exists vel_public_read_matches_of_published_players on public.matches;
create policy vel_public_read_matches_of_published_players on public.matches as permissive for select to anon
  using (exists (select 1 from public.player_matches pm join public.players p on p.id = pm.player_id
                 where pm.match_id = matches.id and p.profile_status = 'published'::text));

drop policy if exists vel_public_read_competitions_of_public_matches on public.competitions;
create policy vel_public_read_competitions_of_public_matches on public.competitions as permissive for select to anon
  using (exists (select 1 from public.matches m where m.competition_id = competitions.id));

drop policy if exists vel_public_read_seasons_of_public_matches on public.seasons;
create policy vel_public_read_seasons_of_public_matches on public.seasons as permissive for select to anon
  using (exists (select 1 from public.matches m where m.season_id = seasons.id));

drop policy if exists vel_public_read_linked_clubs on public.clubs;
create policy vel_public_read_linked_clubs on public.clubs as permissive for select to anon
  using (exists (select 1 from public.players p where p.current_club_id = clubs.id and p.profile_status = 'published'::text)
         or exists (select 1 from public.matches m where m.home_club_id = clubs.id or m.away_club_id = clubs.id));
