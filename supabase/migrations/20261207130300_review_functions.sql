-- B0-3 (4/6) 공개 인물 작업본 만들기와 검토 함수. docs/DATABASE.md 4.5·7.3절, ADR-011·015·017, D12.
-- 공통: security definer + search_path = '', 함수 안에서 private.has_role로 서비스 역할을 확인하고 audit_log에 남긴다.
-- 각 함수는 자기 권한 하나만 확인한다. self(사용자 본인 기록)는 검토 대상이 아니다.
-- 오류 코드: 42501 권한 없음, P0002 대상 없음, 22023 잘못된 인자, 55000 지금 상태에서 할 수 없음.

-- 감사 기록. 행위자는 로그인한 사용자, DB 역할은 세션 역할.
create function private.audit(p_action text, p_table text, p_id uuid, p_detail jsonb)
returns void
language sql security definer set search_path = '' as $$
  insert into public.audit_log (action, target_table, target_id, actor_profile_id, actor_db_role, detail)
  values (p_action, p_table, p_id, auth.uid(), session_user, p_detail);
$$;
revoke all on function private.audit(text, text, uuid, jsonb) from public;

create function private.require_role(p_role text)
returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not private.has_role(auth.uid(), p_role) then
    raise exception 'requires % role', p_role using errcode = '42501';
  end if;
end;
$$;
revoke all on function private.require_role(text) from public;

create function private.require_target(p_target text)
returns void
language plpgsql immutable set search_path = '' as $$
begin
  if p_target is null or p_target not in ('person', 'event') then
    raise exception 'target must be person or event' using errcode = '22023';
  end if;
end;
$$;
revoke all on function private.require_target(text) from public;

-- ---- 공개 인물 작업본 만들기 (editor) ---------------------------------------
create function public.create_public_person(
  p_display_name    text,
  p_slug            text default null,
  p_birth_on        date default null,
  p_birth_precision text default null,
  p_death_on        date default null,
  p_death_precision text default null,
  p_kind            text default 'public_figure'
)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
begin
  perform private.require_role('editor');
  if p_kind not in ('public_figure', 'creator') then
    raise exception 'kind must be public_figure or creator' using errcode = '22023';
  end if;
  insert into public.people (kind, display_name, slug, birth_on, birth_precision, death_on, death_precision)
  values (p_kind, p_display_name, p_slug, p_birth_on, p_birth_precision, p_death_on, p_death_precision)
  returning id into pid;
  perform private.audit('create_public_person', 'people', pid, jsonb_build_object('kind', p_kind));
  return pid;
end;
$$;
revoke all on function public.create_public_person(text, text, date, text, date, text, text) from public;
grant execute on function public.create_public_person(text, text, date, text, date, text, text) to authenticated;

-- ---- 승인 (reviewer) --------------------------------------------------------
-- 작업본을 불변 공개 버전으로 저장하고 published_version_id를 옮긴다.
-- 사건 버전의 나이는 그 인물의 공개 버전 생년월일로 계산한다(없으면 null, 인물이 승인될 때 다시 계산).
-- D12/ADR-017: 승인자가 작성자나 마지막 편집자면 자기 승인이다. 살아 있는 인물이나 민감 사건이면 거부하고,
-- 그 밖에는 허용하되 감사 기록에 self_approval을 남긴다.
create function public.review_approve(p_target text, p_id uuid)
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

    insert into public.person_versions
      (person_id, version_no, display_name, birth_on, birth_precision, death_on, death_precision, approved_by)
    select p.id, coalesce(max(v.version_no), 0) + 1, p.display_name, p.birth_on, p.birth_precision,
           p.death_on, p.death_precision, uid
    from public.person_versions v where v.person_id = p.id
    returning id into vid;

    update public.people set published_version_id = vid, draft_status = 'verified' where id = p.id;

    if prev is null or (pv_birth.birth_on, pv_birth.birth_precision) is distinct from (p.birth_on, p.birth_precision) then
      perform private.recompute_published_ages(p.id);
    end if;

    perform private.audit('review_approve', 'people', p.id, jsonb_build_object(
      'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp, 'living', living));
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

  prev := e.published_version_id;
  insert into public.life_event_versions
    (event_id, version_no, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
     end_on, end_precision, title, summary, age_min, age_max, approved_by)
  select e.id, coalesce(max(v.version_no), 0) + 1, e.kind, e.event_type, e.anchor, e.start_age, e.end_age,
         e.start_on, e.start_precision, e.end_on, e.end_precision, e.title, e.summary,
         ages.age_min, ages.age_max, uid
  from public.life_event_versions v where v.event_id = e.id
  returning id into vid;

  update public.life_events set published_version_id = vid, draft_status = 'verified' where id = e.id;

  perform private.audit('review_approve', 'life_events', e.id, jsonb_build_object(
    'version_id', vid, 'previous_version_id', prev, 'self_approval', selfapp,
    'living', living, 'sensitive', e.sensitive));
  return vid;
end;
$$;
revoke all on function public.review_approve(text, uuid) from public;
grant execute on function public.review_approve(text, uuid) to authenticated;

-- ---- 반려 (reviewer): 수정분을 반려한다. 이전 공개 버전은 그대로 공개된다. 사유 필수. ----
create function public.review_reject(p_target text, p_id uuid, p_reason text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  st text;
begin
  perform private.require_role('reviewer');
  perform private.require_target(p_target);
  if p_reason is null or char_length(btrim(p_reason)) = 0 or char_length(p_reason) > 500 then
    raise exception 'reason is required (1-500 chars)' using errcode = '22023';
  end if;

  if p_target = 'person' then
    update public.people set draft_status = 'rejected'
    where id = p_id and kind <> 'self' and deleted_at is null
      and draft_status in ('ai_extracted', 'in_review', 'disputed')
    returning draft_status into st;
  else
    update public.life_events e set draft_status = 'rejected'
    where e.id = p_id and e.deleted_at is null
      and e.draft_status in ('ai_extracted', 'in_review', 'disputed')
      and not private.is_self_person(e.person_id)
    returning e.draft_status into st;
  end if;
  if st is null then
    raise exception '% is not waiting for review', p_target using errcode = '55000';
  end if;

  perform private.audit('review_reject', case p_target when 'person' then 'people' else 'life_events' end, p_id,
                        jsonb_build_object('reason', p_reason));
end;
$$;
revoke all on function public.review_reject(text, uuid, text) from public;
grant execute on function public.review_reject(text, uuid, text) to authenticated;

-- ---- 정정 요청 (reviewer): 이전 승인본까지 즉시 숨기고 disputed로 둔다. 다시 승인되어야 공개된다. ----
create function public.mark_disputed(p_target text, p_id uuid, p_reason text)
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
    update public.people set published_version_id = null, draft_status = 'disputed'
    where id = p_id and kind <> 'self'
    returning true into ok;
  else
    select published_version_id into prev from public.life_events where id = p_id;
    update public.life_events e set published_version_id = null, draft_status = 'disputed'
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
revoke all on function public.mark_disputed(text, uuid, text) from public;
grant execute on function public.mark_disputed(text, uuid, text) to authenticated;

-- ---- 공개 철회 ------------------------------------------------------------
-- 공개 인물: reviewer 또는 admin이 published_version_id를 null로 (이전 승인본도 즉시 숨김).
-- self: 소유자만, visibility를 private으로 (self는 저장할 때마다 공개 버전이 다시 생기므로 visibility로 숨긴다).
-- 다른 사용자의 self는 reviewer·admin도 철회할 수 없다.
create function public.unpublish(p_target text, p_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid      uuid := auth.uid();
  person   public.people;
  prev     uuid;
  tbl      text := case p_target when 'person' then 'people' else 'life_events' end;
begin
  perform private.require_target(p_target);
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
  if p_target = 'person' then
    select published_version_id into prev from public.people where id = p_id;
    update public.people set published_version_id = null where id = p_id;
  else
    select published_version_id into prev from public.life_events where id = p_id;
    update public.life_events set published_version_id = null where id = p_id;
  end if;
  perform private.audit('unpublish', tbl, p_id, jsonb_build_object('self', false, 'previous_version_id', prev));
end;
$$;
revoke all on function public.unpublish(text, uuid) from public;
grant execute on function public.unpublish(text, uuid) to authenticated;
