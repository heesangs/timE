-- B0-3 (2/6) 클라이언트 직접 접근: 본인 행만, 바꿔도 되는 열만. docs/DATABASE.md 7.2절, ADR-010.
-- 다른 사람의 데이터는 반환 열이 고정된 함수로만 읽는다(공개 읽기 함수). 특권 작업도 함수로만 한다.
-- RLS 정책 안의 함수는 행을 읽고 쓰는 역할의 권한으로 실행되므로, 정책 함수에는 EXECUTE만 준다(스키마 USAGE는 주지 않음).

-- 행 범위: 소유자, 또는 (self가 아닌 Person이고 editor). 다른 사용자의 self는 editor·reviewer·admin도 볼 수 없다.
create function private.can_edit_person(p_person uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.people p
    where p.id = p_person
      and (p.owner_profile_id = auth.uid()
           or (p.kind <> 'self' and private.has_role(auth.uid(), 'editor'))));
$$;
revoke all on function private.can_edit_person(uuid) from public;
grant execute on function private.can_edit_person(uuid) to authenticated;

-- ---- profiles: 본인 행만 ----------------------------------------------------
grant select on public.profiles to authenticated;
grant update (display_name, life_span_pref, show_birth_year) on public.profiles to authenticated;

create policy profiles_select_own on public.profiles
  for select to authenticated using (id = auth.uid());
create policy profiles_update_own on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- ---- people: 읽기·고치기. 만들기는 함수로만(create_public_person, Phase 3의 create_self_person) ----
-- 쓸 수 없는 열: kind, owner_profile_id, slug, death_*, draft_status, published_version_id, last_editor_profile_id, deleted_at
grant select on public.people to authenticated;
grant update (display_name, birth_on, birth_precision, visibility) on public.people to authenticated;

create policy people_select_editable on public.people
  for select to authenticated using (private.can_edit_person(id));
create policy people_update_editable on public.people
  for update to authenticated
  using (private.can_edit_person(id)) with check (private.can_edit_person(id));

-- ---- life_events: 읽기·넣기·고치기. 지우기·복구는 함수로만(soft_delete_event, restore_event) ----
-- 쓸 수 없는 열: author_profile_id, last_editor_profile_id, legacy_id, age_min, age_max, draft_status,
--               published_version_id, recorded_at, deleted_at. update에서는 person_id도 바꿀 수 없다.
grant select on public.life_events to authenticated;
grant insert (person_id, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
              end_on, end_precision, title, summary, visibility, sensitive)
  on public.life_events to authenticated;
grant update (kind, event_type, anchor, start_age, end_age, start_on, start_precision,
              end_on, end_precision, title, summary, visibility, sensitive)
  on public.life_events to authenticated;

create policy events_select_editable on public.life_events
  for select to authenticated using (private.can_edit_person(person_id));
create policy events_insert_editable on public.life_events
  for insert to authenticated with check (private.can_edit_person(person_id));
create policy events_update_editable on public.life_events
  for update to authenticated
  using (private.can_edit_person(person_id)) with check (private.can_edit_person(person_id));

-- DELETE 권한은 주지 않는다. *_versions, profile_roles, audit_log에는 아무 권한도 주지 않는다.
