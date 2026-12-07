-- B2-3 (B 2/4) 위험도(빨강/초록), 검토 대기열, 검토 항목 읽기. ADR-017·019(제안), docs/REVIEW_CHECKLIST.md.
-- reviewer는 RLS로 작업본을 읽지 않는다(B0-3). 대신 반환 모양이 고정된 함수로 읽는다. RLS는 넓히지 않는다.
-- 빨강은 사람이 전부 보고, 초록은 표본만 본 뒤 일괄 승인한다(review_samples). 대기열은 초록부터 보여준다.

-- ---- 위험도 ------------------------------------------------------------------
-- 빨강 이유: living(살아 있는 인물), sensitive(민감 사건), disputed(정정 요청 중), interpretation(선택의 이유·결과),
--           open_flags(처리 안 된 도우미 표시), evaluative_wording(평가 표현). 이유가 없으면 초록.
create function private.review_risk(p_target text, p_id uuid)
returns table (risk text, reasons text[])
language sql stable security definer set search_path = '' as $$
  with r as (
    select array_remove(array[
      case when private.is_living(p.birth_on, p.birth_precision, p.death_on) then 'living' end,
      case when p.disputed_at is not null then 'disputed' end,
      case when exists (select 1 from public.review_flags f where f.person_id = p.id and f.resolved_at is null)
           then 'open_flags' end,
      case when cardinality(private.evaluative_hits(coalesce(p.display_name, ''))) > 0 then 'evaluative_wording' end
    ], null) as reasons
    from public.people p
    where p_target = 'person' and p.id = p_id
    union all
    select array_remove(array[
      case when private.is_living(p.birth_on, p.birth_precision, p.death_on) then 'living' end,
      case when e.sensitive then 'sensitive' end,
      case when e.disputed_at is not null then 'disputed' end,
      case when e.event_type in ('choice', 'turning_point') and exists (
             select 1 from public.event_choices c
             where c.event_id = e.id and (c.rationale is not null or c.outcome is not null))
           then 'interpretation' end,
      case when exists (select 1 from public.review_flags f where f.event_id = e.id and f.resolved_at is null)
           then 'open_flags' end,
      case when cardinality(private.evaluative_hits(e.title || ' ' || coalesce(e.summary, ''))) > 0
           then 'evaluative_wording' end
    ], null)
    from public.life_events e join public.people p on p.id = e.person_id
    where p_target = 'event' and e.id = p_id
  )
  select case when cardinality(r.reasons) > 0 then 'red' else 'green' end, r.reasons from r;
$$;
revoke all on function private.review_risk(text, uuid) from public;

-- 이 reviewer가 지금 승인할 수 있는가: 상태, D12(참여자 기준), 정정 요청 제3자, 근거 필수. review_approve와 같은 규칙.
create function private.can_approve(p_target text, p_id uuid, p_uid uuid)
returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  p       public.people;
  e       public.life_events;
  selfapp boolean;
  living  boolean;
  last_approver uuid;
begin
  if p_uid is null or not private.has_role(p_uid, 'reviewer') then
    return false;
  end if;
  if p_target = 'person' then
    select * into p from public.people where id = p_id;
    if not found or p.kind = 'self' or p.deleted_at is not null
       or p.draft_status not in ('ai_extracted', 'in_review', 'disputed') then
      return false;
    end if;
    selfapp := p.last_editor_profile_id is not distinct from p_uid or p_uid = any (p.contributor_ids);
    living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
    if selfapp and living then
      return false;
    end if;
    if p.disputed_at is not null then
      select v.approved_by into last_approver from public.person_versions v
      where v.person_id = p.id order by v.version_no desc limit 1;
      if selfapp or p_uid is not distinct from last_approver then
        return false;
      end if;
    end if;
    return cardinality(private.missing_evidence('person', p.id)) = 0;
  end if;

  select * into e from public.life_events where id = p_id;
  if not found then
    return false;
  end if;
  select * into p from public.people where id = e.person_id;
  if p.kind = 'self' or e.deleted_at is not null or e.draft_status not in ('ai_extracted', 'in_review', 'disputed') then
    return false;
  end if;
  selfapp := p_uid is not distinct from e.author_profile_id or p_uid is not distinct from e.last_editor_profile_id
             or p_uid = any (e.contributor_ids);
  living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
  if selfapp and (living or e.sensitive) then
    return false;
  end if;
  if e.disputed_at is not null then
    select v.approved_by into last_approver from public.life_event_versions v
    where v.event_id = e.id order by v.version_no desc limit 1;
    if selfapp or p_uid is not distinct from last_approver then
      return false;
    end if;
  end if;
  return cardinality(private.missing_evidence('event', e.id)) = 0;
end;
$$;
revoke all on function private.can_approve(text, uuid, uuid) from public;

-- ---- 검토 대기열 (reviewer) ------------------------------------------------------
-- 검토를 기다리는 공개 인물·사건. 초록 먼저, 오래된 순. p_risk로 한쪽만 볼 수 있다.
create function public.review_queue(p_risk text default null, p_limit int default 50)
returns table (
  target           text,
  target_id        uuid,
  person_id        uuid,
  person_name      text,
  title            text,
  draft_status     text,
  risk             text,
  risk_reasons     text[],
  claims_proposed  int,
  claims_verified  int,
  missing_evidence text[],
  open_flags       int,
  can_approve      boolean,
  created_at       timestamptz
)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  perform private.require_role('reviewer');
  if p_risk is not null and p_risk not in ('red', 'green') then
    raise exception 'risk must be red or green' using errcode = '22023';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 200 then
    raise exception 'limit must be 1-200' using errcode = '22023';
  end if;

  return query
  with items as (
    select 'person'::text as target, p.id as target_id, p.id as person_id, p.display_name as person_name,
           p.display_name as title, p.draft_status, p.created_at
    from public.people p
    where p.kind <> 'self' and p.deleted_at is null and p.draft_status in ('ai_extracted', 'in_review', 'disputed')
    union all
    select 'event', e.id, p.id, p.display_name, e.title, e.draft_status, e.created_at
    from public.life_events e join public.people p on p.id = e.person_id
    where p.kind <> 'self' and e.deleted_at is null and e.draft_status in ('ai_extracted', 'in_review', 'disputed')
  )
  select i.target, i.target_id, i.person_id, i.person_name, i.title, i.draft_status,
         r.risk, r.reasons,
         (select count(*)::int from public.claims c
          where c.status = 'proposed'
            and (c.person_id = i.target_id and i.target = 'person' or c.event_id = i.target_id and i.target = 'event')),
         (select count(*)::int from public.claims c
          where c.status = 'verified'
            and (c.person_id = i.target_id and i.target = 'person' or c.event_id = i.target_id and i.target = 'event')),
         private.missing_evidence(i.target, i.target_id),
         (select count(*)::int from public.review_flags f
          where f.resolved_at is null
            and (f.person_id = i.target_id and i.target = 'person' or f.event_id = i.target_id and i.target = 'event')),
         private.can_approve(i.target, i.target_id, auth.uid()),
         i.created_at
  from items i
  cross join lateral private.review_risk(i.target, i.target_id) r
  where p_risk is null or r.risk = p_risk
  order by (r.risk = 'red'), i.created_at, i.target_id
  limit p_limit;
end;
$$;
revoke all on function public.review_queue(text, int) from public;
grant execute on function public.review_queue(text, int) to authenticated;

-- ---- 검토 항목 하나 (reviewer) -----------------------------------------------------
-- 작업본, 직전 공개 버전, 근거(위치·출처·상태 포함), 선택, 분류어, 도우미 표시, 위험도를 jsonb 하나로 돌려준다.
-- 키는 고정이다. 작성자·편집자 id는 내보내지 않고 can_approve로만 알려준다. self는 "없음"(P0002).
create function public.review_item(p_target text, p_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  p      public.people;
  e      public.life_events;
  r      record;
  result jsonb;
begin
  perform private.require_role('reviewer');
  perform private.require_target(p_target);

  if p_target = 'person' then
    select * into p from public.people where id = p_id and kind <> 'self';
  else
    select * into e from public.life_events where id = p_id;
    select * into p from public.people where id = e.person_id and kind <> 'self';
  end if;
  if p.id is null then
    raise exception '% not found', p_target using errcode = 'P0002';
  end if;
  select * into r from private.review_risk(p_target, p_id);

  result := jsonb_build_object(
    'target', p_target,
    'id', p_id,
    'risk', r.risk,
    'risk_reasons', to_jsonb(r.reasons),
    'missing_evidence', to_jsonb(private.missing_evidence(p_target, p_id)),
    'can_approve', private.can_approve(p_target, p_id, auth.uid()),
    'person', jsonb_build_object(
      'id', p.id, 'kind', p.kind, 'display_name', p.display_name, 'slug', p.slug,
      'birth_on', p.birth_on, 'birth_precision', p.birth_precision,
      'death_on', p.death_on, 'death_precision', p.death_precision,
      'living', private.is_living(p.birth_on, p.birth_precision, p.death_on),
      'draft_status', p.draft_status, 'disputed', p.disputed_at is not null),
    'claims', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'field', c.field, 'value', c.value, 'status', c.status,
               'excerpt', c.excerpt, 'locator', c.locator, 'extracted_by', c.extracted_by, 'confidence', c.confidence,
               'source', jsonb_build_object(
                 'id', d.id, 'source_type', d.source_type, 'title', d.title, 'author', d.author, 'url', d.url,
                 'published_on', d.published_on, 'license', d.license, 'retention', d.retention))
             order by c.field, c.created_at, c.id)
      from public.claims c join public.source_documents d on d.id = c.source_document_id
      where (p_target = 'person' and c.person_id = p_id) or (p_target = 'event' and c.event_id = p_id)), '[]'::jsonb),
    'flags', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', f.id, 'kind', f.kind, 'message', f.message, 'produced_by', f.produced_by,
               'claim_id', f.claim_id, 'resolution', f.resolution)
             order by f.created_at, f.id)
      from public.review_flags f
      where (p_target = 'person' and f.person_id = p_id) or (p_target = 'event' and f.event_id = p_id)), '[]'::jsonb));

  if p_target = 'person' then
    return result || jsonb_build_object(
      'terms', private.person_terms_snapshot(p.id),
      'published', (select jsonb_build_object(
                       'version_no', v.version_no, 'display_name', v.display_name,
                       'birth_on', v.birth_on, 'birth_precision', v.birth_precision,
                       'death_on', v.death_on, 'death_precision', v.death_precision, 'approved_at', v.approved_at)
                     from public.person_versions v where v.id = p.published_version_id));
  end if;

  return result || jsonb_build_object(
    'draft', jsonb_build_object(
      'kind', e.kind, 'event_type', e.event_type, 'anchor', e.anchor,
      'start_age', e.start_age, 'end_age', e.end_age,
      'start_on', e.start_on, 'start_precision', e.start_precision,
      'end_on', e.end_on, 'end_precision', e.end_precision,
      'title', e.title, 'summary', e.summary, 'age_min', e.age_min, 'age_max', e.age_max,
      'sensitive', e.sensitive, 'visibility', e.visibility,
      'draft_status', e.draft_status, 'disputed', e.disputed_at is not null),
    'evaluative_wording', to_jsonb(private.evaluative_hits(e.title || ' ' || coalesce(e.summary, ''))),
    'choice', (select jsonb_build_object('options', c.options, 'rationale', c.rationale, 'outcome', c.outcome)
               from public.event_choices c where c.event_id = e.id),
    'terms', private.event_terms_snapshot(e.id),
    'published', (select jsonb_build_object(
                     'version_no', v.version_no, 'event_type', v.event_type, 'title', v.title, 'summary', v.summary,
                     'start_on', v.start_on, 'start_precision', v.start_precision, 'start_age', v.start_age,
                     'age_min', v.age_min, 'age_max', v.age_max, 'choice', v.choice_snapshot,
                     'terms', v.terms_snapshot, 'claim_ids', to_jsonb(v.claim_ids), 'approved_at', v.approved_at)
                   from public.life_event_versions v where v.id = e.published_version_id));
end;
$$;
revoke all on function public.review_item(text, uuid) from public;
grant execute on function public.review_item(text, uuid) to authenticated;
