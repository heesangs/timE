-- B0-3 (3/6) 공개 읽기 함수. docs/DATABASE.md 3.3·6.3·7.3절, ADR-014.
-- 다른 사람의 데이터는 이 함수들로만 읽는다. 반환 열은 함수 정의에 고정하고, 공개 버전 테이블만 읽는다.
-- 공개 조건 6개: Person과 사건 각각 visibility = 'public', published_version_id is not null, deleted_at is null.
-- same_age_events·same_age_counts는 B3, event_sources는 B2-1에서 같은 조건 함수를 써서 만든다.

create function private.is_public_person(p_person uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.people p
    where p.id = p_person
      and p.visibility = 'public' and p.published_version_id is not null and p.deleted_at is null);
$$;
revoke all on function private.is_public_person(uuid) from public;

create function private.is_public_event(p_event uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.life_events e
    where e.id = p_event
      and e.visibility = 'public' and e.published_version_id is not null and e.deleted_at is null
      and private.is_public_person(e.person_id));
$$;
revoke all on function private.is_public_event(uuid) from public;

-- 공개 인물 한 명. self는 6.3절의 제한된 열만: 표시 이름, 정수 나이, (켰을 때만) 출생 연도.
-- self의 생년월일 전체와 owner_profile_id는 어떤 경우에도 내보내지 않는다.
create function public.public_person(p_slug text)
returns table (
  person_id       uuid,
  kind            text,
  slug            text,
  display_name    text,
  birth_on        date,
  birth_precision text,
  death_on        date,
  death_precision text,
  birth_year      int,
  current_age     int
)
language sql stable security definer set search_path = '' as $$
  select
    p.id,
    p.kind,
    p.slug,
    v.display_name,
    case when p.kind = 'self' then null else v.birth_on end,
    case when p.kind = 'self' then null else v.birth_precision end,
    case when p.kind = 'self' then null else v.death_on end,
    case when p.kind = 'self' then null else v.death_precision end,
    case when p.kind = 'self' and pr.show_birth_year then extract(year from v.birth_on)::int end,
    case when p.kind = 'self' and v.birth_on is not null
         then extract(year from age((now() at time zone 'Asia/Seoul')::date, v.birth_on))::int end
  from public.people p
  join public.person_versions v on v.id = p.published_version_id
  left join public.profiles pr on pr.id = p.owner_profile_id
  where p.slug = p_slug
    and private.is_public_person(p.id);
$$;
revoke all on function public.public_person(text) from public;
grant execute on function public.public_person(text) to anon, authenticated;

-- 공개 인물의 공개 사건. 나이 구간(양 끝 포함)과 겹치는 것만, 나이순.
create function public.person_timeline(p_person uuid, p_age_from numeric default 0, p_age_to numeric default 130)
returns table (
  event_id   uuid,
  kind       text,
  event_type text,
  title      text,
  summary    text,
  age_min    numeric,
  age_max    numeric
)
language sql stable security definer set search_path = '' as $$
  select e.id, v.kind, v.event_type, v.title, v.summary, v.age_min, v.age_max
  from public.life_events e
  join public.life_event_versions v on v.id = e.published_version_id
  where e.person_id = p_person
    and private.is_public_event(e.id)
    and v.age_min <= p_age_to and v.age_max >= p_age_from
  order by v.age_min, v.age_max - v.age_min, e.id;
$$;
revoke all on function public.person_timeline(uuid, numeric, numeric) from public;
grant execute on function public.person_timeline(uuid, numeric, numeric) to anon, authenticated;
