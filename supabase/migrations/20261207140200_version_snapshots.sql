-- B2-1 (3/4) 승인할 때 근거·선택·분류어를 공개 버전에 고정한다. docs/DATABASE.md 4.2~4.5절, ADR-011.
-- 병합된 B0-3의 review_approve를 create or replace로 바꾼다. 권한 확인, 상태 검사, D12 검사, 나이 계산은 그대로다.
-- 채택된(status = 'verified') claim만 스냅샷한다. 근거 채택과 "근거 없는 사건 승인 불가"는 B2-3 검토 도구에서 한다.

alter table public.person_versions
  add column claim_ids      uuid[],
  add column terms_snapshot jsonb;

-- 분류어 스냅샷: [{facet, slug, label, weight}] (facet, slug 순). 없으면 빈 배열.
create function private.event_terms_snapshot(p_event uuid)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('facet', t.facet, 'slug', t.slug, 'label', t.label, 'weight', et.weight)
                            order by t.facet, t.slug), '[]'::jsonb)
  from public.event_terms et join public.taxonomy_terms t on t.id = et.term_id
  where et.event_id = p_event;
$$;
revoke all on function private.event_terms_snapshot(uuid) from public;

create function private.person_terms_snapshot(p_person uuid)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('facet', t.facet, 'slug', t.slug, 'label', t.label, 'weight', pt.weight)
                            order by t.facet, t.slug), '[]'::jsonb)
  from public.person_terms pt join public.taxonomy_terms t on t.id = pt.term_id
  where pt.person_id = p_person;
$$;
revoke all on function private.person_terms_snapshot(uuid) from public;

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

    selfapp := p.last_editor_profile_id is not distinct from uid;
    living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
    if selfapp and living then
      raise exception 'living person: approver must differ from the last editor' using errcode = '42501';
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

    update public.people set published_version_id = vid, draft_status = 'verified' where id = p.id;

    if prev is null or (pv_birth.birth_on, pv_birth.birth_precision) is distinct from (p.birth_on, p.birth_precision) then
      perform private.recompute_published_ages(p.id);
    end if;

    perform private.audit('review_approve', 'people', p.id, jsonb_build_object(
      'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp, 'living', living,
      'claims', cardinality(cids)));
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

  selfapp := uid is not distinct from e.author_profile_id or uid is not distinct from e.last_editor_profile_id;
  living := private.is_living(p.birth_on, p.birth_precision, p.death_on);
  if selfapp and (living or e.sensitive) then
    raise exception 'living person or sensitive event: approver must differ from the author and last editor'
      using errcode = '42501';
  end if;

  select v.birth_on, v.birth_precision into pv_birth from public.person_versions v where v.id = p.published_version_id;
  select * into ages from private.compute_age_range(
    e.anchor, e.start_age, e.end_age, e.start_on, e.start_precision, e.end_on, e.end_precision,
    pv_birth.birth_on, pv_birth.birth_precision);

  select coalesce(array_agg(c.id order by c.created_at, c.id), '{}') into cids
  from public.claims c where c.event_id = e.id and c.status = 'verified';

  -- 선택은 choice·turning_point 사건일 때만 고정한다 (사건 유형이 바뀌어 남은 선택은 내보내지 않는다).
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

  update public.life_events set published_version_id = vid, draft_status = 'verified' where id = e.id;

  perform private.audit('review_approve', 'life_events', e.id, jsonb_build_object(
    'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp,
    'living', living, 'sensitive', e.sensitive, 'claims', cardinality(cids)));
  return vid;
end;
$$;
-- create or replace는 기존 권한을 유지하지만, 명시해 둔다.
revoke all on function public.review_approve(text, uuid) from public;
grant execute on function public.review_approve(text, uuid) to authenticated;
