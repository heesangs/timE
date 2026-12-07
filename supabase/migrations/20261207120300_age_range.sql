-- B0-2 (4/6) 나이 범위 계산. docs/DATABASE.md 3.2절, ADR-005.
-- src/domain/time/ageRange.ts computeAgeRange와 같은 규칙이어야 한다.
-- 같은 사례(src/domain/time/ageRange.cases.json)를 supabase/tests/age_range_cases.test.sql이 검사한다.
--   나이 = 일수 / 365.25, 소수 2자리 반올림.
--   날짜 기준: 최소 = 사건 구간의 시작 − 출생 구간의 끝, 최대 = 사건(또는 끝) 구간의 끝 − 출생 구간의 시작.
--   최소가 0보다 작으면 0 (출생 전 사건은 없다). 계산할 수 없으면 null.

-- 정확도만큼의 날짜 구간 [lo, hi] (양 끝 포함). 예: 1914 + year → 1914-01-01 ~ 1914-12-31.
create function private.date_bounds(p_on date, p_precision text, out lo date, out hi date)
language sql immutable set search_path = '' as $$
  select
    case p_precision
      when 'day'    then p_on
      when 'month'  then date_trunc('month', p_on)::date
      when 'year'   then make_date(extract(year from p_on)::int, 1, 1)
      when 'decade' then make_date(extract(year from p_on)::int - extract(year from p_on)::int % 10, 1, 1)
    end,
    case p_precision
      when 'day'    then p_on
      when 'month'  then (date_trunc('month', p_on) + interval '1 month - 1 day')::date
      when 'year'   then make_date(extract(year from p_on)::int, 12, 31)
      when 'decade' then make_date(extract(year from p_on)::int - extract(year from p_on)::int % 10 + 9, 12, 31)
    end;
$$;
revoke all on function private.date_bounds(date, text) from public;

create function private.compute_age_range(
  p_anchor          text,
  p_start_age       numeric,
  p_end_age         numeric,
  p_start_on        date,
  p_start_precision text,
  p_end_on          date,
  p_end_precision   text,
  p_birth_on        date,
  p_birth_precision text,
  out age_min numeric,
  out age_max numeric
)
language plpgsql immutable set search_path = '' as $$
declare
  b  record;
  s  record;
  l  record;
  mx numeric;
begin
  if p_anchor = 'age' then
    mx := coalesce(p_end_age, p_start_age);
    if p_start_age is null or mx < p_start_age then
      return;
    end if;
    age_min := round(p_start_age, 2);
    age_max := round(mx, 2);
    return;
  end if;

  if p_anchor <> 'date' or p_birth_on is null or p_start_on is null then
    return;
  end if;
  select * into b from private.date_bounds(p_birth_on, p_birth_precision);
  select * into s from private.date_bounds(p_start_on, p_start_precision);
  if p_end_on is null then
    l := s;
  else
    select * into l from private.date_bounds(p_end_on, p_end_precision);
  end if;
  if l.hi < s.lo then
    return;
  end if;
  mx := (l.hi - b.lo) / 365.25;
  if mx < 0 then
    return;
  end if;
  age_min := round(greatest(0, (s.lo - b.hi) / 365.25), 2);
  age_max := round(mx, 2);
end;
$$;
revoke all on function private.compute_age_range(text, numeric, numeric, date, text, date, text, date, text) from public;

-- 인물의 공개 버전 생년월일이 바뀌면 그 인물 사건의 공개 버전 나이 열만 다시 계산한다 (3.2절).
-- 내용 열은 바꾸지 않고, 재계산 기록을 audit_log에 남긴다. 서버(트리거·특권 함수)만 실행한다.
create function private.recompute_published_ages(p_person uuid)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  pv      public.person_versions;
  changed int;
begin
  select v.* into pv
  from public.people p
  join public.person_versions v on v.id = p.published_version_id
  where p.id = p_person;
  if not found then
    return 0;
  end if;

  with computed as (
    select v.id, r.age_min, r.age_max
    from public.life_event_versions v
    join public.life_events e on e.id = v.event_id
    cross join lateral private.compute_age_range(
      v.anchor, v.start_age, v.end_age, v.start_on, v.start_precision, v.end_on, v.end_precision,
      pv.birth_on, pv.birth_precision) r
    where e.person_id = p_person
  )
  update public.life_event_versions v
  set age_min = c.age_min, age_max = c.age_max
  from computed c
  where v.id = c.id
    and (v.age_min is distinct from c.age_min or v.age_max is distinct from c.age_max);
  get diagnostics changed = row_count;

  insert into public.audit_log (action, target_table, target_id, actor_profile_id, actor_db_role, detail)
  values ('recompute_published_ages', 'people', p_person, auth.uid(), session_user,
          jsonb_build_object('person_version_id', pv.id, 'changed_versions', changed));
  return changed;
end;
$$;
revoke all on function private.recompute_published_ages(uuid) from public;
