-- B2-3 (B 1/4) AI 검토 도우미의 결과를 담을 자리와 규칙 기반 평가 표현 검사. ADR-019(제안).
-- 도우미는 표시만 한다. 승인·근거 채택은 사람(reviewer)만 한다 (AGENTS.md 9절, D10).
-- 인용 대조·나이·민감 정보 같은 AI 검사는 원문이 메모리에 있는 추출 시점에 B2-2 워커가 하고, 결과를 여기에 넣는다.

create table public.review_flags (
  id                uuid primary key default gen_random_uuid(),
  person_id         uuid references public.people (id) on delete cascade,
  event_id          uuid references public.life_events (id) on delete cascade,
  claim_id          uuid references public.claims (id) on delete cascade,
  kind              text not null check (kind in (
    'quote_not_found', 'age_mismatch', 'evaluative_wording', 'sensitive_info', 'other')),
  message           text not null check (char_length(message) between 1 and 300),
  produced_by       text not null default 'rule' check (produced_by in ('ai', 'rule')),
  extraction_run_id uuid references public.extraction_runs (id) on delete restrict,
  created_at        timestamptz not null default now(),
  resolved_by       uuid references public.profiles (id) on delete set null,
  resolved_at       timestamptz,
  resolution        text check (resolution in ('fixed', 'dismissed')),
  constraint review_flags_one_subject check ((person_id is null) <> (event_id is null)),
  constraint review_flags_resolved check ((resolution is null) = (resolved_at is null)),
  constraint review_flags_ai_has_run check (produced_by <> 'ai' or extraction_run_id is not null)
);
alter table public.review_flags enable row level security;
create index review_flags_open_event  on public.review_flags (event_id)  where resolved_at is null and event_id is not null;
create index review_flags_open_person on public.review_flags (person_id) where resolved_at is null and person_id is not null;

-- 워커가 넣은 표시는 AI 표시이고 처리 전이다. 호출한 DB 역할을 보므로 invoker다.
create function private.review_flags_before_insert()
returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user = 'ingestion_writer' then
    new.produced_by := 'ai';
    new.resolved_by := null;
    new.resolved_at := null;
    new.resolution := null;
  end if;
  return new;
end;
$$;
revoke all on function private.review_flags_before_insert() from public;
create trigger review_flags_before_insert before insert on public.review_flags
  for each row execute function private.review_flags_before_insert();

-- 워커: insert만. produced_by·resolved_*는 쓸 수 없다. self 대상에는 넣을 수 없다.
grant insert (id, person_id, event_id, claim_id, kind, message, extraction_run_id)
  on public.review_flags to ingestion_writer;
create policy review_flags_ingest_insert on public.review_flags
  for insert to ingestion_writer
  with check (
    (person_id is null or not private.is_self_person(person_id))
    and (event_id is null or not private.is_self_event(event_id)));
-- anon·authenticated에게는 권한이 없다. reviewer는 review_item·review_queue로 읽는다.

-- ---- 표시 처리 (reviewer) --------------------------------------------------------
-- fixed: 작업본을 고쳐 해결, dismissed: 문제가 아님. 처리한 표시는 위험도에서 빠진다.
create function public.resolve_review_flag(p_flag uuid, p_resolution text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  f public.review_flags;
begin
  perform private.require_role('reviewer');
  if p_resolution is null or p_resolution not in ('fixed', 'dismissed') then
    raise exception 'resolution must be fixed or dismissed' using errcode = '22023';
  end if;
  select * into f from public.review_flags where id = p_flag for update;
  if not found then
    raise exception 'flag not found' using errcode = 'P0002';
  end if;
  if f.resolved_at is not null then
    raise exception 'flag is already resolved' using errcode = '55000';
  end if;
  update public.review_flags
     set resolution = p_resolution, resolved_by = auth.uid(), resolved_at = now()
   where id = f.id;
  perform private.audit('resolve_review_flag', 'review_flags', f.id, jsonb_build_object(
    'resolution', p_resolution, 'kind', f.kind, 'produced_by', f.produced_by,
    'event_id', f.event_id, 'person_id', f.person_id));
end;
$$;
revoke all on function public.resolve_review_flag(uuid, text) from public;
grant execute on function public.resolve_review_flag(uuid, text) to authenticated;

-- ---- 규칙 기반 검사: 나이·사람을 평가하는 표현 (작성 가이드 2.4절) ---------------------------
-- 찾은 표현의 이름 목록. 대기열을 볼 때 계산하고 저장하지 않는다.
create function private.evaluative_hits(p_text text)
returns text[]
language sql immutable set search_path = '' as $$
  select coalesce(array_agg(v.label order by v.label), '{}')
  from (values
    ('늦은 나이', '늦은\s*나이'),
    ('고작', '고작'),
    ('이미 …세에', '이미\s+\S*세'),
    ('뒤늦게', '뒤늦게'),
    ('실패자', '실패자'),
    ('천재', '천재'),
    ('무모한', '무모한')
  ) v(label, pattern)
  where p_text ~ v.pattern;
$$;
revoke all on function private.evaluative_hits(text) from public;
