-- B2-1 (1/4) 출처(source_documents), 추출 실행 기록(extraction_runs), 사실 하나의 근거(claims).
-- docs/DATABASE.md 4.4·7.2절, docs/ARCHITECTURE.md 3.9절, docs/EDITORIAL_GUIDE.md 1절, AGENTS.md 9절.
-- 클라이언트(anon·authenticated)에게는 아무 권한도 주지 않는다. 공개 사건의 출처는 event_sources 함수로만 나간다.
-- 편집자의 쓰기와 근거 채택(verified·superseded)은 편집자 도구(service_role, B2-3)에서 한다.

-- ---- source_documents -----------------------------------------------------
-- 원천 자료 하나. 원문은 저장하지 않는다(위치와 300자 이하 인용만, claims). licensed_full 원문 보관은 필요할 때 Storage로.
-- source_type: 1차 자료(autobiography, letter, interview, speech, official_record, official_profile, creator_content),
--              2차 자료(biography, article, research), 위키류(reference), 그 밖(other). 작성 가이드 1.5절.
create table public.source_documents (
  id           uuid primary key default gen_random_uuid(),
  source_type  text not null check (source_type in (
    'autobiography', 'letter', 'interview', 'speech', 'official_record', 'official_profile', 'creator_content',
    'biography', 'article', 'research', 'reference', 'other')),
  title        text not null check (char_length(title) between 1 and 300),
  author       text check (author is null or char_length(author) between 1 and 200),
  url          text check (url is null or (url ~ '^https?://' and char_length(url) <= 2000)),
  published_on date,
  license      text not null check (char_length(license) between 1 and 200),
  retention    text not null default 'reference_only'
    check (retention in ('reference_only', 'excerpt', 'licensed_full')),
  content_hash text check (content_hash is null or char_length(content_hash) between 1 and 128),
  fetched_at   timestamptz,
  created_at   timestamptz not null default now()
);
alter table public.source_documents enable row level security;
-- 같은 자료를 다시 처리하지 않는다 (ARCHITECTURE 3.9 비용).
create unique index source_documents_content_hash on public.source_documents (content_hash)
  where content_hash is not null;

-- ---- extraction_runs ------------------------------------------------------
-- AI 추출 한 번. 워커는 읽기 권한이 없으므로 실행이 끝난 뒤 한 번만 insert한다(그래서 finished_at이 필수).
create table public.extraction_runs (
  id                 uuid primary key default gen_random_uuid(),
  source_document_id uuid not null references public.source_documents (id) on delete restrict,
  model              text not null check (char_length(model) between 1 and 200),
  prompt_version     text not null check (char_length(prompt_version) between 1 and 100),
  taxonomy_version   int check (taxonomy_version is null or taxonomy_version >= 1),
  status             text not null check (status in ('succeeded', 'failed', 'partial')),
  cost_usd           numeric(12, 4) check (cost_usd is null or cost_usd >= 0),
  stats              jsonb,
  started_at         timestamptz not null,
  finished_at        timestamptz not null,
  constraint extraction_runs_time_order check (finished_at >= started_at)
);
alter table public.extraction_runs enable row level security;
create index extraction_runs_source on public.extraction_runs (source_document_id);

-- ---- claims ---------------------------------------------------------------
-- 자료에서 뽑은 사실 하나. 대상은 Person 또는 사건 중 정확히 하나다.
-- 선택·분류어의 근거도 사건 claim이고 field로 구분한다 (choice.options, choice.rationale, choice.outcome, term 등).
-- 자료끼리 다르면 claim이 여러 개 생기고, reviewer가 하나를 채택한다(verified, 나머지는 superseded. B2-3).
-- 공개 버전이 claim id로 근거를 가리키므로, 만든 뒤에는 내용 열을 바꿀 수 없다(상태 열만 바뀐다).
create table public.claims (
  id                 uuid primary key default gen_random_uuid(),
  person_id          uuid references public.people (id) on delete cascade,
  event_id           uuid references public.life_events (id) on delete cascade,
  field              text not null check (char_length(field) between 1 and 64),
  value              jsonb,
  source_document_id uuid not null references public.source_documents (id) on delete restrict,
  locator            text check (locator is null or char_length(locator) between 1 and 200),
  excerpt            text not null check (char_length(excerpt) between 1 and 300),
  extracted_by       text not null default 'human' check (extracted_by in ('ai', 'human')),
  extraction_run_id  uuid references public.extraction_runs (id) on delete restrict,
  confidence         real check (confidence is null or (confidence >= 0 and confidence <= 1)),
  status             text not null default 'proposed'
    check (status in ('proposed', 'verified', 'superseded', 'rejected')),
  reviewed_by        uuid references public.profiles (id) on delete set null,
  reviewed_at        timestamptz,
  created_at         timestamptz not null default now(),
  constraint claims_one_subject check ((person_id is null) <> (event_id is null)),
  constraint claims_ai_has_run check (extracted_by <> 'ai' or extraction_run_id is not null)
);
alter table public.claims enable row level security;
create index claims_event  on public.claims (event_id) where event_id is not null;
create index claims_person on public.claims (person_id) where person_id is not null;
create index claims_source on public.claims (source_document_id);

-- 워커가 넣은 claim은 AI 추출이고 검토 전이다. 호출한 DB 역할을 보므로 invoker다.
create function private.claims_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user = 'ingestion_writer' then
    new.extracted_by := 'ai';
    new.status := 'proposed';
    new.reviewed_by := null;
    new.reviewed_at := null;
  end if;
  return new;
end;
$$;
revoke all on function private.claims_before_insert() from public;
create trigger claims_before_insert before insert on public.claims
  for each row execute function private.claims_before_insert();

-- 내용 열은 바꿀 수 없다. 고칠 일이 있으면 새 claim을 만들고 이전 것을 superseded로 둔다.
create function private.claims_before_update()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if (new.person_id, new.event_id, new.field, new.value, new.source_document_id, new.locator, new.excerpt,
      new.extracted_by, new.extraction_run_id, new.confidence, new.created_at)
     is distinct from
     (old.person_id, old.event_id, old.field, old.value, old.source_document_id, old.locator, old.excerpt,
      old.extracted_by, old.extraction_run_id, old.confidence, old.created_at)
  then
    raise exception 'claim content cannot change; add a new claim instead' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function private.claims_before_update() from public;
create trigger claims_before_update before update on public.claims
  for each row execute function private.claims_before_update();

-- ---- 수집 워커: insert만, 읽기 없음 ----------------------------------------
-- self 사건인지. RLS 정책이 쓴다 (is_self_person과 같은 방식).
create function private.is_self_event(p_event uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.life_events e
    join public.people p on p.id = e.person_id
    where e.id = p_event and p.kind = 'self');
$$;
revoke all on function private.is_self_event(uuid) from public;
grant execute on function private.is_self_event(uuid) to ingestion_writer;

-- id는 워커가 만든다. retention=licensed_full은 사람이 라이선스를 확인한 뒤에만 정한다.
grant insert (id, source_type, title, author, url, published_on, license, retention, content_hash, fetched_at)
  on public.source_documents to ingestion_writer;
create policy source_documents_ingest_insert on public.source_documents
  for insert to ingestion_writer
  with check (retention <> 'licensed_full');

grant insert (id, source_document_id, model, prompt_version, taxonomy_version, status, cost_usd, stats,
              started_at, finished_at)
  on public.extraction_runs to ingestion_writer;
create policy extraction_runs_ingest_insert on public.extraction_runs
  for insert to ingestion_writer
  with check (source_document_id is not null);

-- extracted_by·status·reviewed_*는 쓸 수 없다(트리거가 ai·proposed로 정한다). self 대상에는 넣을 수 없다.
grant insert (id, person_id, event_id, field, value, source_document_id, locator, excerpt,
              extraction_run_id, confidence)
  on public.claims to ingestion_writer;
create policy claims_ingest_insert on public.claims
  for insert to ingestion_writer
  with check (
    (person_id is null or not private.is_self_person(person_id))
    and (event_id is null or not private.is_self_event(event_id)));

-- anon·authenticated에게는 권한도 정책도 없다 (DATABASE.md 7.2절).
