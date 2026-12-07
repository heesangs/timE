-- B2-3 (A) 근거 채택, 편집자의 근거 입력, 승인 조건 강화. docs/DATABASE.md 4.4·4.5·6.2·7.3절, ADR-011·017·018.
-- - 근거 채택(review_claim)은 reviewer만. AI 역할(ingestion_writer)은 채택·승인 함수를 실행할 수 없다 (AGENTS.md 9절, D10).
-- - 승인할 때 채택된 근거가 있어야 한다 (정답셋 규칙과 같다: ingestion/eval/goldset.test.ts).
-- - 자기 승인 판정을 "작성자·마지막 편집자"에서 "작성자와 이번 변경에 참여한 모든 사람"으로 넓힌다 (ADR-017).
-- - 정정 요청이 걸린 대상은 작성자·참여자·직전 승인자가 아닌 reviewer만 다시 승인한다 (ADR-017).
-- - 공개 철회에 사유를 남기고, 반려·정정 요청 사유를 작성자에게 돌려준다.
-- 병합된 함수는 create or replace(시그니처가 바뀌는 unpublish는 drop 후 create)로 바꾼다.

-- ---- claims.field 값 고정 ---------------------------------------------------
alter table public.claims
  add constraint claims_field_known check (field in (
    'display_name', 'birth', 'death', 'time', 'title', 'summary', 'event_type',
    'choice.options', 'choice.rationale', 'choice.outcome', 'term', 'other'));

-- ---- 참여자와 정정 요청 표시 ---------------------------------------------------
alter table public.people
  add column contributor_ids uuid[] not null default '{}',
  add column disputed_at     timestamptz;
alter table public.life_events
  add column contributor_ids uuid[] not null default '{}',
  add column disputed_at     timestamptz;

-- 이번 변경(직전 승인 이후)에 참여한 사람. 마지막 편집자로 기록되는 순간 더하고, 승인(verified)되면 비운다.
-- 마지막 편집자는 기존 트리거(*_before_insert/update, 선택·분류어 트리거, add_claim)가 정한다.
-- 이 트리거는 이름순으로 그 뒤에 실행된다. auth.uid()를 읽으므로 수집 워커도 실행할 수 있게 definer로 둔다.
create function private.track_contributors()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
begin
  if new.draft_status = 'verified' then
    new.contributor_ids := '{}';
  elsif uid is not null and new.last_editor_profile_id = uid and not (uid = any (new.contributor_ids)) then
    new.contributor_ids := new.contributor_ids || uid;
  end if;
  return new;
end;
$$;
revoke all on function private.track_contributors() from public;
create trigger people_track_contributors before insert or update on public.people
  for each row execute function private.track_contributors();
create trigger events_track_contributors before insert or update on public.life_events
  for each row execute function private.track_contributors();

-- ---- 승인에 필요한 근거 ---------------------------------------------------------
-- 채택된(verified) claim이 없는 field 목록. 비어 있으면 승인할 수 있다.
--   인물: birth_on이 있으면 birth, death_on이 있으면 death
--   사건: time, 그리고 선택에 이유·결과가 있으면 choice.rationale·choice.outcome
create function private.missing_evidence(p_target text, p_id uuid)
returns text[]
language sql stable security definer set search_path = '' as $$
  with need as (
    select 'birth'::text as field from public.people p where p_target = 'person' and p.id = p_id and p.birth_on is not null
    union all
    select 'death' from public.people p where p_target = 'person' and p.id = p_id and p.death_on is not null
    union all
    select 'time' where p_target = 'event'
    union all
    select 'choice.rationale' from public.life_events e join public.event_choices c on c.event_id = e.id
    where p_target = 'event' and e.id = p_id and e.event_type in ('choice', 'turning_point') and c.rationale is not null
    union all
    select 'choice.outcome' from public.life_events e join public.event_choices c on c.event_id = e.id
    where p_target = 'event' and e.id = p_id and e.event_type in ('choice', 'turning_point') and c.outcome is not null
  )
  select coalesce(array_agg(n.field order by n.field), '{}')
  from need n
  where not exists (
    select 1 from public.claims c
    where c.status = 'verified' and c.field = n.field
      and ((p_target = 'person' and c.person_id = p_id) or (p_target = 'event' and c.event_id = p_id)));
$$;
revoke all on function private.missing_evidence(text, uuid) from public;

-- ---- 근거 채택 (reviewer) ------------------------------------------------------
-- verified: 채택, superseded: 다른 근거에 밀림, rejected: 틀림(사유 필수).
-- 공개 버전에 쓰인 근거를 rejected로 바꾸면 event_sources에서 바로 빠진다(B2-1). 감사 기록에 published를 남긴다.
create function public.review_claim(p_claim uuid, p_decision text, p_reason text default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  c         public.claims;
  published boolean;
begin
  perform private.require_role('reviewer');
  if p_decision is null or p_decision not in ('verified', 'superseded', 'rejected') then
    raise exception 'decision must be verified, superseded or rejected' using errcode = '22023';
  end if;
  if p_decision = 'rejected'
     and (p_reason is null or char_length(btrim(p_reason)) = 0 or char_length(p_reason) > 500) then
    raise exception 'reason is required (1-500 chars)' using errcode = '22023';
  end if;
  if p_reason is not null and char_length(p_reason) > 500 then
    raise exception 'reason is too long (max 500 chars)' using errcode = '22023';
  end if;

  select * into c from public.claims where id = p_claim for update;
  if not found then
    raise exception 'claim not found' using errcode = 'P0002';
  end if;

  update public.claims set status = p_decision, reviewed_by = auth.uid(), reviewed_at = now() where id = c.id;

  published := exists (select 1 from public.life_event_versions v where c.id = any (v.claim_ids))
            or exists (select 1 from public.person_versions v where c.id = any (v.claim_ids));
  perform private.audit('review_claim', 'claims', c.id, jsonb_build_object(
    'decision', p_decision, 'previous_status', c.status, 'reason', p_reason, 'published', published,
    'event_id', c.event_id, 'person_id', c.person_id));
end;
$$;
revoke all on function public.review_claim(uuid, text, text) from public;
grant execute on function public.review_claim(uuid, text, text) to authenticated;

-- ---- 편집자의 출처·근거·분류어 입력 (editor, self 제외) ------------------------------
-- 출처. licensed_full은 사람이 라이선스를 확인한 것으로 보고 감사 기록에 남긴다.
create function public.add_source_document(
  p_source_type  text,
  p_title        text,
  p_license      text,
  p_author       text default null,
  p_url          text default null,
  p_published_on date default null,
  p_retention    text default 'reference_only'
)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  sid uuid;
begin
  perform private.require_role('editor');
  insert into public.source_documents (source_type, title, author, url, published_on, license, retention)
  values (p_source_type, p_title, p_author, p_url, p_published_on, p_license, coalesce(p_retention, 'reference_only'))
  returning id into sid;
  if p_retention = 'licensed_full' then
    perform private.audit('source_licensed_full', 'source_documents', sid, jsonb_build_object('license', p_license));
  end if;
  return sid;
end;
$$;
revoke all on function public.add_source_document(text, text, text, text, text, date, text) from public;
grant execute on function public.add_source_document(text, text, text, text, text, date, text) to authenticated;

-- 근거 하나. 사람이 넣은 근거(human)이고 검토 전(proposed)이다. 대상은 다시 검토로 돌아간다(ai_extracted는 그대로).
-- self 대상이나 없는 대상은 "없음"(P0002)으로 답한다.
create function public.add_claim(
  p_target  text,
  p_id      uuid,
  p_field   text,
  p_source  uuid,
  p_excerpt text,
  p_locator text default null,
  p_value   jsonb default null
)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  cid uuid;
  ok  boolean;
begin
  perform private.require_role('editor');
  perform private.require_target(p_target);

  if p_target = 'person' then
    update public.people
       set draft_status = case when draft_status = 'ai_extracted' then draft_status else 'in_review' end,
           last_editor_profile_id = auth.uid()
     where id = p_id and kind <> 'self'
    returning true into ok;
  else
    update public.life_events e
       set draft_status = case when e.draft_status = 'ai_extracted' then e.draft_status else 'in_review' end,
           last_editor_profile_id = auth.uid()
     where e.id = p_id and not private.is_self_person(e.person_id)
    returning true into ok;
  end if;
  if not coalesce(ok, false) then
    raise exception '% not found', p_target using errcode = 'P0002';
  end if;

  insert into public.claims (person_id, event_id, field, value, source_document_id, locator, excerpt, extracted_by)
  values (case when p_target = 'person' then p_id end, case when p_target = 'event' then p_id end,
          p_field, p_value, p_source, p_locator, p_excerpt, 'human')
  returning id into cid;
  return cid;
end;
$$;
revoke all on function public.add_claim(text, uuid, text, uuid, text, text, jsonb) from public;
grant execute on function public.add_claim(text, uuid, text, uuid, text, text, jsonb) to authenticated;

-- 분류어 연결 전체를 바꾼다. p_terms: [{term_id, weight, claim_id}] (weight 기본 1, claim_id 선택).
-- 최대 3개·근거 일치·self 금지·재검토는 테이블 트리거가 맡는다.
create function public.set_event_terms(p_event uuid, p_terms jsonb)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_role('editor');
  if p_terms is null or jsonb_typeof(p_terms) <> 'array' then
    raise exception 'terms must be a json array' using errcode = '22023';
  end if;
  if not exists (select 1 from public.life_events e where e.id = p_event and not private.is_self_person(e.person_id)) then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  delete from public.event_terms where event_id = p_event;
  insert into public.event_terms (event_id, term_id, weight, claim_id)
  select p_event, t.term_id, coalesce(t.weight, 1), t.claim_id
  from jsonb_to_recordset(p_terms) as t(term_id int, weight real, claim_id uuid);
end;
$$;
revoke all on function public.set_event_terms(uuid, jsonb) from public;
grant execute on function public.set_event_terms(uuid, jsonb) to authenticated;

create function public.set_person_terms(p_person uuid, p_terms jsonb)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_role('editor');
  if p_terms is null or jsonb_typeof(p_terms) <> 'array' then
    raise exception 'terms must be a json array' using errcode = '22023';
  end if;
  if not exists (select 1 from public.people p where p.id = p_person and p.kind <> 'self') then
    raise exception 'person not found' using errcode = 'P0002';
  end if;
  delete from public.person_terms where person_id = p_person;
  insert into public.person_terms (person_id, term_id, weight, claim_id)
  select p_person, t.term_id, coalesce(t.weight, 1), t.claim_id
  from jsonb_to_recordset(p_terms) as t(term_id int, weight real, claim_id uuid);
end;
$$;
revoke all on function public.set_person_terms(uuid, jsonb) from public;
grant execute on function public.set_person_terms(uuid, jsonb) to authenticated;

-- ---- 정정 요청: 표시 시각을 남긴다 ------------------------------------------------
create or replace function public.mark_disputed(p_target text, p_id uuid, p_reason text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  prev uuid;
  ok   boolean := false;
begin
  perform private.require_role('reviewer');
  perform private.require_target(p_target);
  if p_reason is null or char_length(btrim(p_reason)) = 0 or char_length(p_reason) > 500 then
    raise exception 'reason is required (1-500 chars)' using errcode = '22023';
  end if;

  if p_target = 'person' then
    select published_version_id into prev from public.people where id = p_id and kind <> 'self';
    update public.people set published_version_id = null, draft_status = 'disputed', disputed_at = now()
    where id = p_id and kind <> 'self'
    returning true into ok;
  else
    select published_version_id into prev from public.life_events where id = p_id;
    update public.life_events e set published_version_id = null, draft_status = 'disputed', disputed_at = now()
    where e.id = p_id and not private.is_self_person(e.person_id)
    returning true into ok;
  end if;
  if not coalesce(ok, false) then
    raise exception '% not found', p_target using errcode = 'P0002';
  end if;

  perform private.audit('mark_disputed', case p_target when 'person' then 'people' else 'life_events' end, p_id,
                        jsonb_build_object('reason', p_reason, 'previous_version_id', prev));
end;
$$;

-- ---- 승인: 근거 필수, 참여자 기준 D12, 정정 요청은 제3자 -----------------------------
-- 검사 순서: 역할 → 대상 → 상태 → D12(살아 있는 인물·민감 사건) → 정정 요청 제3자 → 근거.
-- 스냅샷과 나이 계산은 B2-1과 같다.
create or replace function public.review_approve(p_target text, p_id uuid)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  uid      uuid := auth.uid();
  p        public.people;
  e        public.life_events;
  pv_birth record;
  prev     uuid;
  vid      uuid;
  ages     record;
  selfapp  boolean;
  living   boolean;
  cids     uuid[];
  choice   jsonb;
  missing  text[];
  last_approver uuid;
begin
  perform private.require_role('reviewer');
  perform private.require_target(p_target);

  if p_target = 'person' then
    select * into p from public.people where id = p_id for update;
    if not found then
      raise exception 'person not found' using errcode = 'P0002';
    end if;
    if p.kind = 'self' then
      raise exception 'self is not reviewed' using errcode = '42501';
    end if;
    if p.deleted_at is not null or p.draft_status not in ('ai_extracted', 'in_review', 'disputed') then
      raise exception 'person is not waiting for review (%)', p.draft_status using errcode = '55000';
    end if;

    selfapp := p.last_editor_profile_id is not distinct from uid or uid = any (p.contributor_ids);
    living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
    if selfapp and living then
      raise exception 'living person: approver must differ from the author and every contributor' using errcode = '42501';
    end if;
    if p.disputed_at is not null then
      select v.approved_by into last_approver from public.person_versions v
      where v.person_id = p.id order by v.version_no desc limit 1;
      if selfapp or uid is not distinct from last_approver then
        raise exception 'disputed: approver must differ from the author, contributors and the last approver'
          using errcode = '42501';
      end if;
    end if;
    missing := private.missing_evidence('person', p.id);
    if cardinality(missing) > 0 then
      raise exception 'missing verified evidence: %', array_to_string(missing, ', ') using errcode = '55000';
    end if;

    prev := p.published_version_id;
    select v.birth_on, v.birth_precision into pv_birth from public.person_versions v where v.id = prev;

    select coalesce(array_agg(c.id order by c.created_at, c.id), '{}') into cids
    from public.claims c where c.person_id = p.id and c.status = 'verified';

    insert into public.person_versions
      (person_id, version_no, display_name, birth_on, birth_precision, death_on, death_precision, approved_by,
       claim_ids, terms_snapshot)
    select p.id, coalesce(max(v.version_no), 0) + 1, p.display_name, p.birth_on, p.birth_precision,
           p.death_on, p.death_precision, uid, cids, private.person_terms_snapshot(p.id)
    from public.person_versions v where v.person_id = p.id
    returning id into vid;

    update public.people set published_version_id = vid, draft_status = 'verified', disputed_at = null where id = p.id;

    if prev is null or (pv_birth.birth_on, pv_birth.birth_precision) is distinct from (p.birth_on, p.birth_precision) then
      perform private.recompute_published_ages(p.id);
    end if;

    perform private.audit('review_approve', 'people', p.id, jsonb_build_object(
      'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp, 'living', living,
      'claims', cardinality(cids), 'disputed', p.disputed_at is not null));
    return vid;
  end if;

  -- 사건
  select * into e from public.life_events where id = p_id for update;
  if not found then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  select * into p from public.people where id = e.person_id;
  if p.kind = 'self' then
    raise exception 'self is not reviewed' using errcode = '42501';
  end if;
  if e.deleted_at is not null or e.draft_status not in ('ai_extracted', 'in_review', 'disputed') then
    raise exception 'event is not waiting for review (%)', e.draft_status using errcode = '55000';
  end if;

  selfapp := uid is not distinct from e.author_profile_id or uid is not distinct from e.last_editor_profile_id
             or uid = any (e.contributor_ids);
  living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
  if selfapp and (living or e.sensitive) then
    raise exception 'living person or sensitive event: approver must differ from the author and every contributor'
      using errcode = '42501';
  end if;
  if e.disputed_at is not null then
    select v.approved_by into last_approver from public.life_event_versions v
    where v.event_id = e.id order by v.version_no desc limit 1;
    if selfapp or uid is not distinct from last_approver then
      raise exception 'disputed: approver must differ from the author, contributors and the last approver'
        using errcode = '42501';
    end if;
  end if;
  missing := private.missing_evidence('event', e.id);
  if cardinality(missing) > 0 then
    raise exception 'missing verified evidence: %', array_to_string(missing, ', ') using errcode = '55000';
  end if;

  select v.birth_on, v.birth_precision into pv_birth from public.person_versions v where v.id = p.published_version_id;
  select * into ages from private.compute_age_range(
    e.anchor, e.start_age, e.end_age, e.start_on, e.start_precision, e.end_on, e.end_precision,
    pv_birth.birth_on, pv_birth.birth_precision);

  select coalesce(array_agg(c.id order by c.created_at, c.id), '{}') into cids
  from public.claims c where c.event_id = e.id and c.status = 'verified';

  if e.event_type in ('choice', 'turning_point') then
    select jsonb_build_object('options', ch.options, 'rationale', ch.rationale, 'outcome', ch.outcome) into choice
    from public.event_choices ch where ch.event_id = e.id;
  end if;

  prev := e.published_version_id;
  insert into public.life_event_versions
    (event_id, version_no, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
     end_on, end_precision, title, summary, age_min, age_max, approved_by,
     claim_ids, choice_snapshot, terms_snapshot)
  select e.id, coalesce(max(v.version_no), 0) + 1, e.kind, e.event_type, e.anchor, e.start_age, e.end_age,
         e.start_on, e.start_precision, e.end_on, e.end_precision, e.title, e.summary,
         ages.age_min, ages.age_max, uid,
         cids, choice, private.event_terms_snapshot(e.id)
  from public.life_event_versions v where v.event_id = e.id
  returning id into vid;

  update public.life_events set published_version_id = vid, draft_status = 'verified', disputed_at = null where id = e.id;

  perform private.audit('review_approve', 'life_events', e.id, jsonb_build_object(
    'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp,
    'living', living, 'sensitive', e.sensitive, 'claims', cardinality(cids), 'disputed', e.disputed_at is not null));
  return vid;
end;
$$;

-- ---- 공개 철회: 사유 (공개 인물은 필수) -------------------------------------------
drop function public.unpublish(text, uuid);
create function public.unpublish(p_target text, p_id uuid, p_reason text default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid      uuid := auth.uid();
  person   public.people;
  prev     uuid;
  tbl      text := case p_target when 'person' then 'people' else 'life_events' end;
begin
  perform private.require_target(p_target);
  if p_reason is not null and char_length(p_reason) > 500 then
    raise exception 'reason is too long (max 500 chars)' using errcode = '22023';
  end if;
  if p_target = 'person' then
    select * into person from public.people where id = p_id;
  else
    select p.* into person from public.people p join public.life_events e on e.person_id = p.id where e.id = p_id;
  end if;
  if person.id is null then
    raise exception '% not found', p_target using errcode = 'P0002';
  end if;

  if person.kind = 'self' then
    if uid is null or person.owner_profile_id is distinct from uid then
      raise exception 'only the owner can unpublish self' using errcode = '42501';
    end if;
    if p_target = 'person' then
      update public.people set visibility = 'private' where id = p_id;
    else
      update public.life_events set visibility = 'private' where id = p_id;
    end if;
    perform private.audit('unpublish', tbl, p_id, jsonb_build_object('self', true));
    return;
  end if;

  if uid is null or not (private.has_role(uid, 'reviewer') or private.has_role(uid, 'admin')) then
    raise exception 'requires reviewer or admin role' using errcode = '42501';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) = 0 then
    raise exception 'reason is required (1-500 chars)' using errcode = '22023';
  end if;
  if p_target = 'person' then
    select published_version_id into prev from public.people where id = p_id;
    update public.people set published_version_id = null where id = p_id;
  else
    select published_version_id into prev from public.life_events where id = p_id;
    update public.life_events set published_version_id = null where id = p_id;
  end if;
  perform private.audit('unpublish', tbl, p_id,
                        jsonb_build_object('self', false, 'previous_version_id', prev, 'reason', p_reason));
end;
$$;
revoke all on function public.unpublish(text, uuid, text) from public;
grant execute on function public.unpublish(text, uuid, text) to authenticated;

-- ---- 반려·정정 요청 사유를 작성자에게 ------------------------------------------------
-- 내가 작성자이거나 이번 변경의 참여자인 공개 인물 작업본에 대한 반려·정정 요청. 행위자(검토자)는 내보내지 않는다.
create function public.my_review_feedback()
returns table (
  target    text,
  target_id uuid,
  title     text,
  action    text,
  reason    text,
  at        timestamptz
)
language sql stable security definer set search_path = '' as $$
  select case a.target_table when 'people' then 'person' else 'event' end,
         a.target_id,
         coalesce(e.title, p.display_name),
         a.action,
         a.detail ->> 'reason',
         a.at
  from public.audit_log a
  left join public.life_events e on a.target_table = 'life_events' and e.id = a.target_id
  left join public.people p on a.target_table = 'people' and p.id = a.target_id
  where auth.uid() is not null
    and a.action in ('review_reject', 'mark_disputed')
    and ((e.id is not null and (e.author_profile_id = auth.uid() or auth.uid() = any (e.contributor_ids)))
      or (p.id is not null and p.kind <> 'self'
          and (p.last_editor_profile_id = auth.uid() or auth.uid() = any (p.contributor_ids))))
  order by a.at desc
  limit 200;
$$;
revoke all on function public.my_review_feedback() from public;
grant execute on function public.my_review_feedback() to authenticated;
