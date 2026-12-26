-- Information type of an observation: what kind of information a record is.
--   observed              direct observation of the match video (the only type that counts toward session completion)
--   statistical           data from a statistics provider (never recorded as a direct observation)
--   analytical_inference  an analyst's inference (never recorded as a direct observation or as certain)
-- Existing rows default to 'observed', so nothing recorded so far changes. Statistical records and inferences cannot carry
-- evidence level 'high'. Session completion now counts only 'observed' records for "scored criterion has an observation"
-- and for the two observations required by scores of 9-10; no threshold or weight changes.
--
-- Rollback: re-apply the previous body of private.validate_scouting_session_completion() (20261125202823_enforce_session_completion_rules.sql),
--   ALTER TABLE public.observations DROP CONSTRAINT observations_information_type_evidence_check, DROP CONSTRAINT observations_information_type_check,
--   DROP COLUMN information_type;

alter table public.observations add column if not exists information_type text not null default 'observed';
alter table public.observations drop constraint if exists observations_information_type_check;
alter table public.observations add constraint observations_information_type_check CHECK ((information_type = ANY (ARRAY['observed'::text, 'statistical'::text, 'analytical_inference'::text])));
alter table public.observations drop constraint if exists observations_information_type_evidence_check;
alter table public.observations add constraint observations_information_type_evidence_check CHECK (((information_type = 'observed'::text) OR (evidence_level <> 'high'::text)));

CREATE OR REPLACE FUNCTION private.validate_scouting_session_completion()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_criteria int;
  v_missing int;
  v_scored int;
  v_no_rationale int;
  v_no_observation int;
  v_high_unsupported int;
begin
  if current_user not in ('authenticated','anon') then
    return new;
  end if;
  if new.status is not distinct from old.status then
    return new;
  end if;

  if not (
       (old.status = 'draft'     and new.status = 'in_review')
    or (old.status = 'in_review' and new.status = 'completed')
    or (old.status = 'completed' and new.status in ('in_review','locked'))
  ) then
    raise exception 'Session status cannot change from % to %.', old.status, new.status using errcode = '55000';
  end if;

  if new.status not in ('in_review','completed') or old.status = 'completed' then
    return new;
  end if;

  select count(*) into v_criteria from public.rubric_criteria c where c.rubric_version_id = new.rubric_version_id;
  if v_criteria = 0 then
    raise exception 'The rubric of this session has no criteria.' using errcode = '55000';
  end if;

  select count(*) into v_missing
  from public.rubric_criteria c
  where c.rubric_version_id = new.rubric_version_id
    and not exists (
      select 1 from public.criterion_scores s
      where s.session_id = new.id and s.criterion_id = c.id and s.rubric_version_id = new.rubric_version_id
    );
  if v_missing > 0 then
    raise exception '% criteria have no saved scoring state; save all criteria first.', v_missing using errcode = '55000';
  end if;

  if new.status = 'in_review' then
    return new;
  end if;

  select count(*) into v_scored from public.criterion_scores s
  where s.session_id = new.id and s.applicability = 'scored';
  if v_scored = 0 then
    raise exception 'At least one criterion must be scored before the session is completed.' using errcode = '55000';
  end if;

  select count(*) into v_no_rationale from public.criterion_scores s
  where s.session_id = new.id and nullif(btrim(coalesce(s.rationale, '')), '') is null;
  if v_no_rationale > 0 then
    raise exception '% criteria have no rationale.', v_no_rationale using errcode = '55000';
  end if;

  select count(*) into v_no_observation from public.criterion_scores s
  where s.session_id = new.id and s.applicability = 'scored'
    and not exists (select 1 from public.observations o where o.session_id = new.id and o.criterion_id = s.criterion_id and o.information_type = 'observed');
  if v_no_observation > 0 then
    raise exception '% scored criteria have no timestamped observation.', v_no_observation using errcode = '55000';
  end if;

  select count(*) into v_high_unsupported from public.criterion_scores s
  where s.session_id = new.id and s.applicability = 'scored' and s.score >= 9
    and (char_length(btrim(coalesce(s.rationale, ''))) < 50
      or (select count(*) from public.observations o where o.session_id = new.id and o.criterion_id = s.criterion_id and o.information_type = 'observed') < 2);
  if v_high_unsupported > 0 then
    raise exception '% criteria scored 9 or 10 need a rationale of at least 50 characters and two observations.', v_high_unsupported
      using errcode = '55000';
  end if;

  return new;
end;
$function$;
