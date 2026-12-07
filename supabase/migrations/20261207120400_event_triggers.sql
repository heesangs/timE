-- B0-2 (5/6) 트리거. docs/DATABASE.md 4.5·7.4절.
-- 공통 보호 트리거는 두지 않는다. 보호는 열 단위 GRANT가 맡고(B0-3), 트리거는 값을 채우거나 상태를 바꾸는 일만 한다.
-- 테이블마다 따로 만들고, 각 트리거는 한 가지 일만 한다. 같은 시점의 트리거는 이름순으로 실행된다.
--
-- 실행 권한: *_before_insert는 호출한 DB 역할(current_user)을 봐야 하므로 security invoker다.
-- 표에 접근하지 않고 current_user·auth.uid()만 쓴다. 나머지는 다른 테이블을 읽거나 써야 하므로 security definer다.
-- 세션 플래그(set_config)로 권한을 판단하지 않는다 (7.4절).

-- 사건 내용 열. 이 열이 바뀌면 공개 인물은 다시 검토를 받고, self는 새 공개 버전을 만든다.
-- (start_age, end_age, start_on, start_precision, end_on, end_precision, kind, event_type, anchor, title, summary)

-- ============================================================================
-- people
-- ============================================================================

-- 새 Person: 공개 버전 없음, 검토 상태는 누가 넣었는지로 정한다.
create function private.people_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  new.published_version_id := null;
  new.deleted_at := null;
  new.draft_status := case
    when new.kind = 'self' then 'verified'
    when current_user = 'ingestion_writer' then 'ai_extracted'
    else 'in_review'
  end;
  return new;
end;
$$;
revoke all on function private.people_before_insert() from public;

create trigger people_before_insert
  before insert on public.people
  for each row execute function private.people_before_insert();

-- 공개 인물의 내용이 바뀌면 다시 검토한다. 공개 버전(published_version_id)은 그대로라서
-- 검토가 끝날 때까지 이전 승인본이 계속 보인다 (4.5절).
create function private.people_before_update()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if new.kind <> 'self'
     and (new.display_name, new.slug, new.birth_on, new.birth_precision, new.death_on, new.death_precision)
         is distinct from
         (old.display_name, old.slug, old.birth_on, old.birth_precision, old.death_on, old.death_precision)
  then
    new.draft_status := 'in_review';
  end if;
  return new;
end;
$$;
revoke all on function private.people_before_update() from public;

create trigger people_before_update
  before update on public.people
  for each row execute function private.people_before_update();

-- 생년월일이 바뀌면 작업본의 날짜 기준 사건 나이를 다시 계산한다 (나이 기준 사건은 나이가 원본이라 그대로).
create function private.people_after_birth_change()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.life_events e
  set (age_min, age_max) = (
    select r.age_min, r.age_max
    from private.compute_age_range(
           'date', null, null, e.start_on, e.start_precision, e.end_on, e.end_precision,
           new.birth_on, new.birth_precision) r)
  where e.person_id = new.id and e.anchor = 'date';
  return null;
end;
$$;
revoke all on function private.people_after_birth_change() from public;

create trigger people_after_birth_change
  after update of birth_on, birth_precision on public.people
  for each row
  when (old.birth_on is distinct from new.birth_on or old.birth_precision is distinct from new.birth_precision)
  execute function private.people_after_birth_change();

-- self Person은 검토 대상이 아니다. 저장할 때마다 새 공개 버전을 만들고 published_version_id를 옮긴다.
-- 생년월일이 바뀌었으면 공개 버전 사건들의 나이도 다시 계산한다 (3.2절).
create function private.people_after_write_self()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  vid uuid;
begin
  insert into public.person_versions
    (person_id, version_no, display_name, birth_on, birth_precision, death_on, death_precision)
  select new.id, coalesce(max(v.version_no), 0) + 1,
         new.display_name, new.birth_on, new.birth_precision, new.death_on, new.death_precision
  from public.person_versions v
  where v.person_id = new.id
  returning id into vid;

  update public.people set published_version_id = vid where id = new.id;

  if tg_op = 'UPDATE'
     and (old.birth_on, old.birth_precision) is distinct from (new.birth_on, new.birth_precision) then
    perform private.recompute_published_ages(new.id);
  end if;
  return null;
end;
$$;
revoke all on function private.people_after_write_self() from public;

create trigger people_after_write_self
  after insert or update of display_name, birth_on, birth_precision, death_on, death_precision
  on public.people
  for each row
  when (new.kind = 'self' and new.deleted_at is null)
  execute function private.people_after_write_self();

-- ============================================================================
-- life_events
-- ============================================================================

-- 새 사건: 작성자, 검토 상태, 공개 버전 없음. 클라이언트가 보낸 값은 덮어쓴다.
-- self 사건의 verified는 events_before_write_age가 정한다 (Person을 읽어야 하므로).
create function private.events_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user = 'ingestion_writer' then
    new.author_profile_id := null;
    new.draft_status := 'ai_extracted';
  else
    new.author_profile_id := auth.uid();
    new.draft_status := 'in_review';
  end if;
  new.published_version_id := null;
  new.deleted_at := null;
  return new;
end;
$$;
revoke all on function private.events_before_insert() from public;

create trigger events_before_insert
  before insert on public.life_events
  for each row execute function private.events_before_insert();

-- 공개 인물의 사건 내용이 바뀌면 다시 검토한다. 공개 버전은 그대로 둔다 (4.5절).
create function private.events_before_update()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.kind, new.event_type, new.anchor, new.start_age, new.end_age, new.start_on, new.start_precision,
      new.end_on, new.end_precision, new.title, new.summary)
     is distinct from
     (old.kind, old.event_type, old.anchor, old.start_age, old.end_age, old.start_on, old.start_precision,
      old.end_on, old.end_precision, old.title, old.summary)
     and not exists (select 1 from public.people p where p.id = new.person_id and p.kind = 'self')
  then
    new.draft_status := 'in_review';
  end if;
  return new;
end;
$$;
revoke all on function private.events_before_update() from public;

create trigger events_before_update
  before update on public.life_events
  for each row execute function private.events_before_update();

-- 나이 범위 계산과 시간 검사. self 사건은 검토 없이 verified.
-- "지난 일은 미래일 수 없다"는 CHECK가 아니라 여기서, 서울 날짜로 판단한다 (8절).
-- 생년월일을 바꿔 기존 기록이 현재 나이를 넘는 것은 허용하므로(나이가 원본), 시간 열이 바뀔 때만 검사한다.
create function private.events_before_write_age()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  p     record;
  r     record;
  today date := (now() at time zone 'Asia/Seoul')::date;
  birth record;
begin
  select kind, birth_on, birth_precision into p from public.people where id = new.person_id;

  if tg_op = 'INSERT' and p.kind = 'self' then
    new.draft_status := 'verified';
  end if;

  select * into r from private.compute_age_range(
    new.anchor, new.start_age, new.end_age, new.start_on, new.start_precision,
    new.end_on, new.end_precision, p.birth_on, p.birth_precision);
  if new.anchor = 'date' and p.birth_on is not null and r.age_min is null then
    raise exception 'life event is before birth or ends before it starts'
      using errcode = 'check_violation';
  end if;
  new.age_min := r.age_min;
  new.age_max := r.age_max;

  if new.kind = 'past'
     and (tg_op = 'INSERT'
          or (new.kind, new.anchor, new.start_age, new.start_on)
             is distinct from (old.kind, old.anchor, old.start_age, old.start_on))
  then
    if new.anchor = 'date' and new.start_on > today then
      raise exception 'past event cannot start in the future' using errcode = 'check_violation';
    end if;
    if new.anchor = 'age' and p.birth_on is not null then
      -- 출생 구간의 시작으로 현재 나이를 넉넉히 잡고, 시간대 차이로 하루 여유를 둔다.
      select * into birth from private.date_bounds(p.birth_on, p.birth_precision);
      if new.start_age > (today - birth.lo + 1) / 365.25 then
        raise exception 'past event cannot be after the current age' using errcode = 'check_violation';
      end if;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.events_before_write_age() from public;

create trigger events_before_write_age
  before insert or update on public.life_events
  for each row execute function private.events_before_write_age();

-- self 사건은 저장할 때마다 새 공개 버전을 만들고 published_version_id를 옮긴다 (4.5절).
-- 그래서 공개 조건(3.3절)을 self와 인물에 똑같이 쓸 수 있다. 공개 여부는 visibility(기본 private)가 정한다.
create function private.events_after_write_self()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  vid uuid;
begin
  if not exists (select 1 from public.people p where p.id = new.person_id and p.kind = 'self') then
    return null;
  end if;

  insert into public.life_event_versions
    (event_id, version_no, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
     end_on, end_precision, title, summary, age_min, age_max)
  select new.id, coalesce(max(v.version_no), 0) + 1, new.kind, new.event_type, new.anchor,
         new.start_age, new.end_age, new.start_on, new.start_precision, new.end_on, new.end_precision,
         new.title, new.summary, new.age_min, new.age_max
  from public.life_event_versions v
  where v.event_id = new.id
  returning id into vid;

  update public.life_events set published_version_id = vid where id = new.id;
  return null;
end;
$$;
revoke all on function private.events_after_write_self() from public;

create trigger events_after_write_self
  after insert or update of kind, event_type, anchor, start_age, end_age, start_on, start_precision,
                            end_on, end_precision, title, summary
  on public.life_events
  for each row
  when (new.deleted_at is null)
  execute function private.events_after_write_self();

-- publication_changed(추천 캐시 무효화)는 캐시가 생기는 B3(4.8절)에서 추가한다.
