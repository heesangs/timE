-- B2-3 (B 3/4) 초록 사건의 표본 검토와 일괄 승인. docs/REVIEW_CHECKLIST.md 2절, ADR-019(제안).
-- 초록(위험 낮음) 사건은 무작위 표본(최소 3개 또는 20% 중 큰 쪽)의 근거를 사람이 열어 보고 "통과"로 기록해야
-- 한꺼번에 승인할 수 있다. 표본을 뽑은 뒤 바뀐 사건과 빨강이 된 사건은 건너뛴다. 실패한 표본으로는 승인할 수 없다.
-- 승인은 사건마다 review_approve로 하므로 D12·근거 필수 검사가 그대로 걸린다.

create table public.review_samples (
  id                uuid primary key default gen_random_uuid(),
  person_id         uuid not null references public.people (id) on delete cascade,
  reviewer_id       uuid not null references public.profiles (id) on delete cascade,
  event_ids         uuid[] not null,
  sampled_event_ids uuid[] not null,
  claim_ids         uuid[] not null,
  event_hashes      jsonb not null,
  result            text not null default 'pending' check (result in ('pending', 'passed', 'failed')),
  note              text check (note is null or char_length(note) between 1 and 500),
  created_at        timestamptz not null default now(),
  decided_at        timestamptz,
  used_at           timestamptz
);
alter table public.review_samples enable row level security;
create index review_samples_person on public.review_samples (person_id);
-- 클라이언트 권한은 없다. 아래 함수로만 다룬다.

-- 사건 작업본의 내용 해시: 사건 열, 선택, 분류어, 근거와 그 상태, 인물의 생년월일. 하나라도 바뀌면 달라진다.
create function private.event_draft_hash(p_event uuid)
returns text
language sql stable security definer set search_path = '' as $$
  select md5(jsonb_build_object(
    'event', (select jsonb_build_object(
                'kind', e.kind, 'event_type', e.event_type, 'anchor', e.anchor,
                'start_age', e.start_age, 'end_age', e.end_age, 'start_on', e.start_on,
                'start_precision', e.start_precision, 'end_on', e.end_on, 'end_precision', e.end_precision,
                'title', e.title, 'summary', e.summary, 'sensitive', e.sensitive, 'visibility', e.visibility,
                'deleted_at', e.deleted_at, 'birth_on', p.birth_on, 'birth_precision', p.birth_precision)
              from public.life_events e join public.people p on p.id = e.person_id where e.id = p_event),
    'choice', (select jsonb_build_object('options', c.options, 'rationale', c.rationale, 'outcome', c.outcome)
               from public.event_choices c where c.event_id = p_event),
    'terms', private.event_terms_snapshot(p_event),
    'claims', (select jsonb_agg(jsonb_build_array(c.id, c.status) order by c.id)
               from public.claims c where c.event_id = p_event)
  )::text);
$$;
revoke all on function private.event_draft_hash(uuid) from public;

-- 일괄 승인 대상: 검토 대기 중(정정 요청 제외)인 초록 사건 가운데 이 reviewer가 지금 승인할 수 있는 것.
create function private.green_events(p_person uuid, p_uid uuid)
returns setof uuid
language sql stable security definer set search_path = '' as $$
  select e.id
  from public.life_events e
  cross join lateral private.review_risk('event', e.id) r
  where e.person_id = p_person
    and e.deleted_at is null
    and e.draft_status in ('ai_extracted', 'in_review')
    and r.risk = 'green'
    and private.can_approve('event', e.id, p_uid);
$$;
revoke all on function private.green_events(uuid, uuid) from public;

-- ---- 표본 뽑기 (reviewer) ----------------------------------------------------------
-- 그 인물의 초록 사건 n개 가운데 greatest(3, ceil(n * 0.2))개(최대 n)를 무작위로 뽑고, 그 사건들의 채택된 근거를 돌려준다.
create function public.review_sample_start(p_person uuid)
returns table (
  sample_id    uuid,
  event_id     uuid,
  event_title  text,
  claim_id     uuid,
  field        text,
  excerpt      text,
  locator      text,
  source_title text,
  source_url   text
)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  uid     uuid := auth.uid();
  all_ids uuid[];
  picked  uuid[];
  k       int;
  sid     uuid;
begin
  perform private.require_role('reviewer');
  if not exists (select 1 from public.people p where p.id = p_person and p.kind <> 'self' and p.deleted_at is null) then
    raise exception 'person not found' using errcode = 'P0002';
  end if;

  select coalesce(array_agg(g order by g), '{}') into all_ids from private.green_events(p_person, uid) g;
  if cardinality(all_ids) = 0 then
    raise exception 'no green events waiting for review' using errcode = '55000';
  end if;
  k := least(cardinality(all_ids), greatest(3, ceil(cardinality(all_ids) * 0.2)::int));
  select array_agg(x) into picked from (select x from unnest(all_ids) x order by random() limit k) s;

  insert into public.review_samples (person_id, reviewer_id, event_ids, sampled_event_ids, claim_ids, event_hashes)
  select p_person, uid, all_ids, picked,
         coalesce((select array_agg(c.id order by c.id) from public.claims c
                   where c.event_id = any (picked) and c.status = 'verified'), '{}'),
         (select jsonb_object_agg(x::text, private.event_draft_hash(x)) from unnest(all_ids) x)
  returning id into sid;

  perform private.audit('review_sample_start', 'people', p_person, jsonb_build_object(
    'sample_id', sid, 'events', cardinality(all_ids), 'sampled', k));

  return query
  select sid, e.id, e.title, c.id, c.field, c.excerpt, c.locator, d.title, d.url
  from public.life_events e
  join public.claims c on c.event_id = e.id and c.status = 'verified'
  join public.source_documents d on d.id = c.source_document_id
  where e.id = any (picked)
  order by e.id, c.field, c.id;
end;
$$;
revoke all on function public.review_sample_start(uuid) from public;
grant execute on function public.review_sample_start(uuid) to authenticated;

-- ---- 표본 결과 기록 (표본을 뽑은 reviewer만) ----------------------------------------------
-- 실패하면 사유를 남긴다. 실패한 표본으로는 일괄 승인할 수 없다(사건을 하나씩 보거나 반려한다).
create function public.review_sample_finish(p_sample uuid, p_passed boolean, p_note text default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  s public.review_samples;
begin
  perform private.require_role('reviewer');
  if p_passed is null then
    raise exception 'passed must be true or false' using errcode = '22023';
  end if;
  if not p_passed and (p_note is null or char_length(btrim(p_note)) = 0) then
    raise exception 'note is required when the sample fails' using errcode = '22023';
  end if;
  select * into s from public.review_samples where id = p_sample for update;
  if not found or s.reviewer_id is distinct from auth.uid() then
    raise exception 'sample not found' using errcode = 'P0002';
  end if;
  if s.result <> 'pending' then
    raise exception 'sample is already decided' using errcode = '55000';
  end if;
  update public.review_samples
     set result = case when p_passed then 'passed' else 'failed' end, note = p_note, decided_at = now()
   where id = s.id;
  perform private.audit('review_sample_finish', 'people', s.person_id, jsonb_build_object(
    'sample_id', s.id, 'passed', p_passed, 'note', p_note));
end;
$$;
revoke all on function public.review_sample_finish(uuid, boolean, text) from public;
grant execute on function public.review_sample_finish(uuid, boolean, text) to authenticated;

-- ---- 초록 일괄 승인 (표본을 통과시킨 reviewer만, 24시간 안, 한 번만) ---------------------------
create function public.review_approve_green(p_sample uuid)
returns table (approved int, skipped int)
language plpgsql security definer set search_path = '' as $$
declare
  s     public.review_samples;
  ev    uuid;
  ok    int := 0;
  skip  int := 0;
  r     record;
begin
  perform private.require_role('reviewer');
  select * into s from public.review_samples where id = p_sample for update;
  if not found or s.reviewer_id is distinct from auth.uid() then
    raise exception 'sample not found' using errcode = 'P0002';
  end if;
  if s.result <> 'passed' then
    raise exception 'sample is not passed (%)', s.result using errcode = '55000';
  end if;
  if s.used_at is not null then
    raise exception 'sample is already used' using errcode = '55000';
  end if;
  if s.created_at < now() - interval '24 hours' then
    raise exception 'sample expired (24 hours)' using errcode = '55000';
  end if;

  foreach ev in array s.event_ids loop
    select * into r from private.review_risk('event', ev);
    if r.risk is distinct from 'green'
       or private.event_draft_hash(ev) is distinct from (s.event_hashes ->> ev::text) then
      skip := skip + 1;
      continue;
    end if;
    begin
      perform public.review_approve('event', ev);
      ok := ok + 1;
    exception when others then
      skip := skip + 1;
    end;
  end loop;

  update public.review_samples set used_at = now() where id = s.id;
  perform private.audit('review_approve_batch', 'people', s.person_id, jsonb_build_object(
    'sample_id', s.id, 'approved', ok, 'skipped', skip));
  return query select ok, skip;
end;
$$;
revoke all on function public.review_approve_green(uuid) from public;
grant execute on function public.review_approve_green(uuid) to authenticated;
