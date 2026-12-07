-- B0-3 (1/6) 마지막 편집자, 민감 사건 표시, 살아 있는 인물 판정. ADR-015·017, D12.
-- 살아 있는 인물과 민감 사건은 작성자·마지막 편집자와 승인자가 달라야 한다(review_approve가 검사).
-- 병합된 B0-2 트리거 함수는 이 파일에서 create or replace로 바꾼다.

alter table public.people
  add column last_editor_profile_id uuid references public.profiles (id) on delete set null;

alter table public.life_events
  add column last_editor_profile_id uuid references public.profiles (id) on delete set null,
  add column sensitive boolean not null default false;

-- 살아 있는 인물: 사망일이 없고, 출생일을 모르거나 출생 구간의 끝이 120년 안이면 살아 있다고 본다.
-- 모르면 안전한 쪽(살아 있음)으로 판단한다. 날짜는 서울 기준.
create function private.is_living(p_birth_on date, p_birth_precision text, p_death_on date)
returns boolean
language sql stable set search_path = '' as $$
  select case
    when p_death_on is not null then false
    when p_birth_on is null then true
    else (select b.hi from private.date_bounds(p_birth_on, p_birth_precision) b)
         > ((now() at time zone 'Asia/Seoul')::date - interval '120 years')::date
  end;
$$;
revoke all on function private.is_living(date, text, date) from public;

-- ---- people --------------------------------------------------------------
create or replace function private.people_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  new.published_version_id := null;
  new.deleted_at := null;
  if current_user = 'ingestion_writer' then
    new.draft_status := 'ai_extracted';
    new.last_editor_profile_id := null;
  else
    new.draft_status := case when new.kind = 'self' then 'verified' else 'in_review' end;
    new.last_editor_profile_id := auth.uid();
  end if;
  return new;
end;
$$;

create or replace function private.people_before_update()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if (new.display_name, new.slug, new.birth_on, new.birth_precision, new.death_on, new.death_precision)
     is distinct from
     (old.display_name, old.slug, old.birth_on, old.birth_precision, old.death_on, old.death_precision)
  then
    new.last_editor_profile_id := auth.uid();
    if new.kind <> 'self' then
      new.draft_status := 'in_review';
    end if;
  end if;
  return new;
end;
$$;

-- ---- life_events ---------------------------------------------------------
create or replace function private.events_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user = 'ingestion_writer' then
    new.author_profile_id := null;
    new.last_editor_profile_id := null;
    new.draft_status := 'ai_extracted';
    new.sensitive := false;  -- AI는 민감 정보를 추출하지 않는다 (AGENTS.md 9절). 열 권한도 없다.
  else
    new.author_profile_id := auth.uid();
    new.last_editor_profile_id := auth.uid();
    new.draft_status := 'in_review';
  end if;
  new.published_version_id := null;
  new.deleted_at := null;
  return new;
end;
$$;

-- 내용 열(민감 표시 포함)이 바뀌면 마지막 편집자를 기록하고, 공개 인물이면 다시 검토한다.
create or replace function private.events_before_update()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.kind, new.event_type, new.anchor, new.start_age, new.end_age, new.start_on, new.start_precision,
      new.end_on, new.end_precision, new.title, new.summary, new.sensitive)
     is distinct from
     (old.kind, old.event_type, old.anchor, old.start_age, old.end_age, old.start_on, old.start_precision,
      old.end_on, old.end_precision, old.title, old.summary, old.sensitive)
  then
    new.last_editor_profile_id := auth.uid();
    if not exists (select 1 from public.people p where p.id = new.person_id and p.kind = 'self') then
      new.draft_status := 'in_review';
    end if;
  end if;
  return new;
end;
$$;
