-- Registry of football DATA sources (not video sources: those live in public.video_sources).
-- Only sources this repository has actually read or evaluated are listed with specifics. Anything not stated is 'unknown' /
-- 'unrated'; a source is 'connected_*' only when a working adapter exists. Idempotent; apply by hand after the Stage 2 migrations.
-- Reliability tiers are Vel Scout's own assessment of the data's structure and documentation, not a claim by the provider.
insert into public.data_sources (source_key, display_name, source_type, access_method, homepage_url, documentation_url, licence_status, licence_url,
  attribution_required, redistribution_allowed, public_display_allowed, may_contain_minor_data, reliability_tier, update_frequency, coverage_notes, integration_status)
values
 ('statsbomb_open_data', 'StatsBomb Open Data', 'open_data', 'public_file_download',
  'https://github.com/hudl/open-data', 'https://github.com/hudl/open-data/tree/master/doc', 'research_only', 'https://github.com/hudl/open-data/blob/master/LICENSE.pdf',
  true, 'unknown', false, false, 'A', 'irregular (selected competitions/seasons are added by the publisher)',
  'Event data, lineups and match files for a selection of competitions only (not full national or league coverage). Intended by the publisher for research/analytics interest; attribution required if shared. No commercial licence is established for Vel Scout; no public display or redistribution until reviewed.',
  'connected_manual'),
 ('afriskaut_dynasty_2024', 'Afriskaut Dynasty Scouting League 2024 open data', 'open_data', 'public_file_download',
  'https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data', 'https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data#readme', 'open_with_attribution',
  'https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data#readme',
  true, 'unknown', false, true, 'unrated', 'single 2024 release',
  'One Nigerian youth league (reported ages 16-19). Declared Apache-2.0 by the publisher, which does not cover player/guardian consent. Parsers and a probe exist under vision/afriskaut_open_data; no database adapter yet. No public use before the privacy/safeguarding review in YOUTH_DATA_COMPLIANCE_CHECKLIST.md.',
  'not_connected'),
 ('openplay_source', 'Openplay (probe only)', 'api_provider', 'public_api',
  null, null, 'unknown', null,
  true, 'unknown', false, true, 'unrated', null,
  'Only a non-persisting one-season probe exists (vision/openplay_source). Terms and coverage have not been reviewed here.',
  'not_connected')
on conflict (source_key) do nothing;
