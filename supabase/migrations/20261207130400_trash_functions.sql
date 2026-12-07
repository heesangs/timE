-- B0-3 (5/6) 휴지통: 사건 지우기와 30일 안 복구. docs/DATABASE.md 4.6·7.3절.
-- 클라이언트에는 DELETE 권한이 없다. 지우기는 deleted_at을 채우고 공개 버전을 즉시 내린다.
-- 권한은 직접 수정과 같다: 소유자, 또는 self가 아닌 인물이면 editor (private.can_edit_person).
-- 30일 지난 행의 물리 삭제 예약 작업은 3-8에서 만든다.

create function public.soft_delete_event(p_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  e public.life_events;
begin
  select * into e from public.life_events where id = p_id for update;
  if not found or not private.can_edit_person(e.person_id) then
    -- 남의 행은 있는지조차 알려주지 않는다.
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  if e.deleted_at is not null then
    raise exception 'event is already deleted' using errcode = '55000';
  end if;

  update public.life_events set deleted_at = now(), published_version_id = null where id = p_id;
  perform private.audit('soft_delete_event', 'life_events', p_id,
                        jsonb_build_object('previous_version_id', e.published_version_id));
end;
$$;
revoke all on function public.soft_delete_event(uuid) from public;
grant execute on function public.soft_delete_event(uuid) to authenticated;

-- 복구: self는 새 공개 버전을 만들어 바로 이전 상태(visibility 그대로)로 돌린다.
-- 공개 인물은 in_review로 돌려 다시 승인을 받아야 공개된다.
create function public.restore_event(p_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  e   public.life_events;
  vid uuid;
begin
  select * into e from public.life_events where id = p_id for update;
  if not found or not private.can_edit_person(e.person_id) then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  if e.deleted_at is null then
    raise exception 'event is not deleted' using errcode = '55000';
  end if;
  if e.deleted_at < now() - interval '30 days' then
    raise exception 'restore window (30 days) has passed' using errcode = '55000';
  end if;

  if private.is_self_person(e.person_id) then
    insert into public.life_event_versions
      (event_id, version_no, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
       end_on, end_precision, title, summary, age_min, age_max)
    select e.id, coalesce(max(v.version_no), 0) + 1, e.kind, e.event_type, e.anchor,
           e.start_age, e.end_age, e.start_on, e.start_precision, e.end_on, e.end_precision,
           e.title, e.summary, e.age_min, e.age_max
    from public.life_event_versions v where v.event_id = e.id
    returning id into vid;
    update public.life_events set deleted_at = null, published_version_id = vid where id = p_id;
  else
    update public.life_events set deleted_at = null, draft_status = 'in_review' where id = p_id;
  end if;

  perform private.audit('restore_event', 'life_events', p_id, jsonb_build_object('version_id', vid));
end;
$$;
revoke all on function public.restore_event(uuid) from public;
grant execute on function public.restore_event(uuid) to authenticated;
