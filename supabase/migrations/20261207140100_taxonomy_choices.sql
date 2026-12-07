-- B2-1 (2/4) 분류 어휘(taxonomy_terms), 사건·인물 분류어 연결(event_terms, person_terms), 선택(event_choices).
-- docs/DATABASE.md 4.1~4.3·7.2·8절, docs/TAXONOMY.md.
-- 어휘 데이터는 넣지 않는다. v1(ingestion/taxonomy/v1.json)이 승인되면 시드 마이그레이션을 따로 만든다.
-- 선택과 분류어는 self가 아닌 Person에만 단다. 사용자 기록에 붙이는 일은 D8(Phase 5) 결정 뒤에 연다.

-- ---- taxonomy_terms -------------------------------------------------------
-- 통제 어휘. 자유 태그는 쓰지 않는다. 새 어휘는 reviewer가 승인해 추가한다(B2-3 이후).
create table public.taxonomy_terms (
  id               int generated always as identity primary key,
  taxonomy_version int  not null check (taxonomy_version >= 1),
  facet            text not null check (facet in ('value', 'concern', 'trait', 'theme', 'interest')),
  slug             text not null check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  label            text not null check (char_length(label) between 1 and 40),
  definition       text check (definition is null or char_length(definition) <= 300),
  parent_id        int references public.taxonomy_terms (id) on delete restrict,
  status           text not null default 'active' check (status in ('active', 'deprecated')),
  unique (taxonomy_version, facet, slug)
);
alter table public.taxonomy_terms enable row level security;

-- ---- event_choices --------------------------------------------------------
-- 선택(choice·turning_point 사건). options: [{label, chosen}] 1개 이상.
create table public.event_choices (
  event_id  uuid primary key references public.life_events (id) on delete cascade,
  options   jsonb not null,
  rationale text check (rationale is null or char_length(rationale) between 1 and 1000),
  outcome   text check (outcome is null or char_length(outcome) between 1 and 1000),
  constraint event_choices_options_shape check (
    jsonb_typeof(options) = 'array'
    and jsonb_array_length(options) between 1 and 10
    and not jsonb_path_exists(options,
      '$[*] ? (!(@.label.type() == "string") || !(@.chosen.type() == "boolean"))'))
);
alter table public.event_choices enable row level security;

-- ---- event_terms, person_terms --------------------------------------------
-- claim_id는 이 연결의 근거다. 사건 연결의 근거는 그 사건의 claim, 인물 연결의 근거는 그 인물이나 그 인물 사건의 claim.
create table public.event_terms (
  event_id uuid not null references public.life_events (id) on delete cascade,
  term_id  int  not null references public.taxonomy_terms (id) on delete restrict,
  weight   real not null default 1 check (weight > 0 and weight <= 1),
  claim_id uuid references public.claims (id) on delete set null,
  primary key (event_id, term_id)
);
alter table public.event_terms enable row level security;
create index event_terms_term on public.event_terms (term_id, event_id);

create table public.person_terms (
  person_id uuid not null references public.people (id) on delete cascade,
  term_id   int  not null references public.taxonomy_terms (id) on delete restrict,
  weight    real not null default 1 check (weight > 0 and weight <= 1),
  claim_id  uuid references public.claims (id) on delete set null,
  primary key (person_id, term_id)
);
alter table public.person_terms enable row level security;
create index person_terms_term on public.person_terms (term_id, person_id);

-- ---- 쓰기 검사 (Person·사건을 읽으므로 definer) ------------------------------
-- 선택: self 사건 불가(42501), choice·turning_point 사건만(22023).
create function private.event_choices_before_write()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  e record;
begin
  select ev.event_type, p.kind into e
  from public.life_events ev join public.people p on p.id = ev.person_id
  where ev.id = new.event_id;
  if e.kind = 'self' then
    raise exception 'choices are not attached to self events' using errcode = '42501';
  end if;
  if e.event_type not in ('choice', 'turning_point') then
    raise exception 'choices need a choice or turning_point event (%)', e.event_type using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function private.event_choices_before_write() from public;
create trigger event_choices_before_write before insert or update on public.event_choices
  for each row execute function private.event_choices_before_write();

-- 사건 분류어: self 사건 불가, 사건당 최대 3개(TAXONOMY), 근거 claim은 같은 사건의 것.
create function private.event_terms_before_write()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_self_event(new.event_id) then
    raise exception 'terms are not attached to self events' using errcode = '42501';
  end if;
  -- 같은 사건에 동시에 넣을 때 개수 검사가 엇갈리지 않게 사건 행을 잠근다.
  perform 1 from public.life_events where id = new.event_id for update;
  if (select count(*) from public.event_terms t
      where t.event_id = new.event_id
        and (tg_op = 'INSERT' or (t.event_id, t.term_id) <> (old.event_id, old.term_id))) >= 3 then
    raise exception 'an event can have at most 3 terms' using errcode = '23514';
  end if;
  if new.claim_id is not null
     and not exists (select 1 from public.claims c where c.id = new.claim_id and c.event_id = new.event_id) then
    raise exception 'term evidence must be a claim of the same event' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function private.event_terms_before_write() from public;
create trigger event_terms_before_write before insert or update on public.event_terms
  for each row execute function private.event_terms_before_write();

-- 인물 분류어: self 불가, 근거 claim은 그 인물이나 그 인물 사건의 것.
-- "근거 사건 2개 이상" 규칙은 검토 체크리스트로 확인한다.
create function private.person_terms_before_write()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_self_person(new.person_id) then
    raise exception 'terms are not attached to self persons' using errcode = '42501';
  end if;
  if new.claim_id is not null and not exists (
       select 1 from public.claims c
       left join public.life_events e on e.id = c.event_id
       where c.id = new.claim_id and (c.person_id = new.person_id or e.person_id = new.person_id)) then
    raise exception 'term evidence must be a claim of the same person' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function private.person_terms_before_write() from public;
create trigger person_terms_before_write before insert or update on public.person_terms
  for each row execute function private.person_terms_before_write();

-- ---- 선택·분류어가 바뀌면 부모를 다시 검토 -------------------------------------
-- 사건 내용 열이 바뀔 때와 같다(events_before_update): in_review로 되돌리고 공개 버전은 유지한다.
-- 단 ai_extracted는 그대로 둔다(워커가 사건과 분류어를 함께 넣는 동안 AI 작업본으로 남도록).
-- 로그인한 사람이 바꿨으면 마지막 편집자로 기록한다(D12 자기 승인 검사에 쓰인다).
create function private.event_child_changed()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  eid uuid;
begin
  if tg_op = 'UPDATE' and new is not distinct from old then
    return null;
  end if;
  eid := case when tg_op = 'DELETE' then old.event_id else new.event_id end;
  update public.life_events
     set draft_status = case when draft_status = 'ai_extracted' then draft_status else 'in_review' end,
         last_editor_profile_id = coalesce(auth.uid(), last_editor_profile_id)
   where id = eid;
  if tg_op = 'UPDATE' and old.event_id is distinct from new.event_id then
    update public.life_events
       set draft_status = case when draft_status = 'ai_extracted' then draft_status else 'in_review' end,
           last_editor_profile_id = coalesce(auth.uid(), last_editor_profile_id)
     where id = old.event_id;
  end if;
  return null;
end;
$$;
revoke all on function private.event_child_changed() from public;
create trigger event_choices_after_write after insert or update or delete on public.event_choices
  for each row execute function private.event_child_changed();
create trigger event_terms_after_write after insert or update or delete on public.event_terms
  for each row execute function private.event_child_changed();

create function private.person_child_changed()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
begin
  if tg_op = 'UPDATE' and new is not distinct from old then
    return null;
  end if;
  pid := case when tg_op = 'DELETE' then old.person_id else new.person_id end;
  update public.people
     set draft_status = case when draft_status = 'ai_extracted' then draft_status else 'in_review' end,
         last_editor_profile_id = coalesce(auth.uid(), last_editor_profile_id)
   where id = pid;
  if tg_op = 'UPDATE' and old.person_id is distinct from new.person_id then
    update public.people
       set draft_status = case when draft_status = 'ai_extracted' then draft_status else 'in_review' end,
           last_editor_profile_id = coalesce(auth.uid(), last_editor_profile_id)
     where id = old.person_id;
  end if;
  return null;
end;
$$;
revoke all on function private.person_child_changed() from public;
create trigger person_terms_after_write after insert or update or delete on public.person_terms
  for each row execute function private.person_child_changed();

-- ---- 클라이언트: 선택만, 사건을 고칠 수 있는 사람만 ----------------------------
-- 사건을 고칠 수 있고(소유자, 또는 self가 아닌 Person의 editor) self 사건이 아닐 때.
create function private.can_edit_event(p_event uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.life_events e
    join public.people p on p.id = e.person_id
    where e.id = p_event and p.kind <> 'self' and private.can_edit_person(p.id));
$$;
revoke all on function private.can_edit_event(uuid) from public;
grant execute on function private.can_edit_event(uuid) to authenticated;

grant select on public.event_choices to authenticated;
grant insert (event_id, options, rationale, outcome) on public.event_choices to authenticated;
grant update (options, rationale, outcome) on public.event_choices to authenticated;

create policy event_choices_select_editable on public.event_choices
  for select to authenticated using (private.can_edit_event(event_id));
create policy event_choices_insert_editable on public.event_choices
  for insert to authenticated with check (private.can_edit_event(event_id));
create policy event_choices_update_editable on public.event_choices
  for update to authenticated
  using (private.can_edit_event(event_id)) with check (private.can_edit_event(event_id));
-- DELETE 권한은 주지 않는다. taxonomy_terms, event_terms, person_terms에는 클라이언트 권한이 없다(7.2절).

-- ---- 수집 워커 --------------------------------------------------------------
-- 어휘 id를 찾아야 하므로 쓰는 중인 어휘만 읽는다.
grant select (id, taxonomy_version, facet, slug, status) on public.taxonomy_terms to ingestion_writer;
create policy taxonomy_terms_ingest_select on public.taxonomy_terms
  for select to ingestion_writer using (status = 'active');

grant insert (event_id, options, rationale, outcome) on public.event_choices to ingestion_writer;
create policy event_choices_ingest_insert on public.event_choices
  for insert to ingestion_writer with check (not private.is_self_event(event_id));

grant insert (event_id, term_id, weight, claim_id) on public.event_terms to ingestion_writer;
create policy event_terms_ingest_insert on public.event_terms
  for insert to ingestion_writer with check (not private.is_self_event(event_id));

grant insert (person_id, term_id, weight, claim_id) on public.person_terms to ingestion_writer;
create policy person_terms_ingest_insert on public.person_terms
  for insert to ingestion_writer with check (not private.is_self_person(person_id));
