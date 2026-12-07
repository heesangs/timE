-- B0-2 (6/6) 감사 기록과 수집 워커 DB 역할. docs/DATABASE.md 4.5·5·6.1·7.2절, AGENTS.md 9절.

-- 특권 함수(승인, 역할 부여, 삭제·복구, 정정, 재계산)와 작업본 변경을 기록한다. 서버와 admin만 읽는다(B0-3 함수).
create table public.audit_log (
  id               bigint generated always as identity primary key,
  action           text not null,
  target_table     text,
  target_id        uuid,
  actor_profile_id uuid references public.profiles (id) on delete set null,
  actor_db_role    text,
  detail           jsonb,
  at               timestamptz not null default now()
);
alter table public.audit_log enable row level security;
create index audit_log_target on public.audit_log (target_table, target_id);

-- 수집 워커 전용 DB 역할. 로그인 권한과 비밀번호는 사람이 환경별로 준다 (저장소에 두지 않는다).
-- 역할은 DB 클러스터 단위라 이미 있으면 다시 만들지 않는다.
do $$
begin
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'ingestion_writer') then
    create role ingestion_writer nologin noinherit;
  end if;
end
$$;

-- 인물 테이블의 정해진 열에만 insert. id는 워커가 만든다 (그래서 select 권한이 필요 없다).
-- draft_status, published_version_id, visibility, owner_profile_id, age_*, deleted_at은 쓸 수 없다.
-- 검토 상태는 트리거가 ai_extracted로 정한다. 사용자 테이블(profiles, profile_roles, audit_log)에는 권한이 없다.
grant usage on schema public to ingestion_writer;
grant insert (id, kind, display_name, slug, birth_on, birth_precision, death_on, death_precision)
  on public.people to ingestion_writer;
grant insert (id, person_id, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
              end_on, end_precision, title, summary)
  on public.life_events to ingestion_writer;

-- self Person인지. RLS 정책이 쓴다.
create function private.is_self_person(p_person uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.people p where p.id = p_person and p.kind = 'self');
$$;
revoke all on function private.is_self_person(uuid) from public;
grant execute on function private.is_self_person(uuid) to ingestion_writer;

create policy people_ingest_insert on public.people
  for insert to ingestion_writer
  with check (kind <> 'self' and owner_profile_id is null);

create policy events_ingest_insert on public.life_events
  for insert to ingestion_writer
  with check (not private.is_self_person(person_id));

-- anon·authenticated 권한과 정책은 B0-3에서 본인 행만 연다. 그 전까지 클라이언트는 이 테이블들을 쓸 수 없다.
