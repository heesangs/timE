-- B0-2 (3/6) 인생의 주인공(people)과 사건(life_events), 각각의 공개 버전. docs/DATABASE.md 3·4.5·5·8절.
-- 현재 행은 수정 중인 작업본이고, 다른 사람에게 보이는 것은 불변 스냅샷인 공개 버전(*_versions)뿐이다 (ADR-011).
-- enum 성격의 열은 text + check로 둔다 (8절).

-- 일부만 아는 날짜: 정확도보다 작은 단위는 내려서(01) 저장한다 (3.1절, src/domain/time/partialDate.ts isPartialDate).
-- CHECK 제약은 insert한 역할의 권한으로 실행되므로, 내부 함수를 부르지 않고 식을 그대로 적는다.
--   day: 아무 날짜, month: 1일, year: 1월 1일, decade: 10으로 나누어떨어지는 해의 1월 1일

-- ---- people -------------------------------------------------------------
create table public.people (
  id                   uuid primary key default gen_random_uuid(),
  kind                 text not null check (kind in ('self', 'public_figure', 'creator')),
  owner_profile_id     uuid references public.profiles (id) on delete cascade,
  display_name         text check (display_name is null or char_length(display_name) between 1 and 80),
  slug                 text check (slug is null or slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  birth_on             date,
  birth_precision      text,
  death_on             date,
  death_precision      text,
  visibility           text not null default 'private' check (visibility in ('private', 'shared', 'public')),
  draft_status         text not null default 'draft'
    check (draft_status in ('draft', 'ai_extracted', 'in_review', 'verified', 'rejected', 'disputed')),
  published_version_id uuid,
  created_at           timestamptz not null default now(),
  deleted_at           timestamptz,
  constraint people_self_has_owner check (kind <> 'self' or owner_profile_id is not null),
  constraint people_birth_partial check (
    (birth_on is null and birth_precision is null)
    or (birth_on is not null and birth_precision is not null and (birth_precision = 'day'
      or (birth_precision = 'month'  and extract(day from birth_on) = 1)
      or (birth_precision = 'year'   and to_char(birth_on, 'MM-DD') = '01-01')
      or (birth_precision = 'decade' and to_char(birth_on, 'MM-DD') = '01-01' and extract(year from birth_on)::int % 10 = 0)))),
  constraint people_death_partial check (
    (death_on is null and death_precision is null)
    or (death_on is not null and death_precision is not null and (death_precision = 'day'
      or (death_precision = 'month'  and extract(day from death_on) = 1)
      or (death_precision = 'year'   and to_char(death_on, 'MM-DD') = '01-01')
      or (death_precision = 'decade' and to_char(death_on, 'MM-DD') = '01-01' and extract(year from death_on)::int % 10 = 0)))),
  constraint people_birth_before_death check (death_on is null or birth_on is null or death_on >= birth_on)
);
alter table public.people enable row level security;

create unique index people_one_self_per_profile on public.people (owner_profile_id)
  where kind = 'self' and deleted_at is null;
create unique index people_slug_unique on public.people (slug) where slug is not null;

create table public.person_versions (
  id              uuid primary key default gen_random_uuid(),
  person_id       uuid not null references public.people (id) on delete cascade,
  version_no      int  not null check (version_no >= 1),
  display_name    text,
  birth_on        date,
  birth_precision text,
  death_on        date,
  death_precision text,
  approved_by     uuid references public.profiles (id) on delete set null,
  approved_at     timestamptz not null default now(),
  unique (person_id, version_no)
);
alter table public.person_versions enable row level security;

alter table public.people
  add constraint people_published_version_fk
  foreign key (published_version_id) references public.person_versions (id);

-- ---- life_events --------------------------------------------------------
create table public.life_events (
  id                   uuid primary key default gen_random_uuid(),
  person_id            uuid not null references public.people (id) on delete cascade,
  author_profile_id    uuid references public.profiles (id) on delete set null,
  legacy_id            text,
  kind                 text not null check (kind in ('past', 'plan')),
  event_type           text not null check (event_type in (
    'milestone', 'choice', 'challenge', 'failure', 'turning_point',
    'achievement', 'loss', 'period', 'memory', 'wish')),
  anchor               text not null check (anchor in ('age', 'date')),
  start_age            numeric,
  end_age              numeric,
  start_on             date,
  start_precision      text,
  end_on               date,
  end_precision        text,
  age_min              numeric,
  age_max              numeric,
  title                text not null,
  summary              text,
  visibility           text not null default 'private' check (visibility in ('private', 'shared', 'public')),
  draft_status         text not null default 'draft'
    check (draft_status in ('draft', 'ai_extracted', 'in_review', 'verified', 'rejected', 'disputed')),
  published_version_id uuid,
  recorded_at          timestamptz not null default now(),
  created_at           timestamptz not null default now(),
  deleted_at           timestamptz,
  constraint events_anchor_fields check (
    (anchor = 'age'  and start_age is not null and start_on is null and end_on is null) or
    (anchor = 'date' and start_on  is not null and start_age is null and end_age is null)),
  constraint events_start_partial check (
    (start_on is null and start_precision is null)
    or (start_on is not null and start_precision is not null and (start_precision = 'day'
      or (start_precision = 'month'  and extract(day from start_on) = 1)
      or (start_precision = 'year'   and to_char(start_on, 'MM-DD') = '01-01')
      or (start_precision = 'decade' and to_char(start_on, 'MM-DD') = '01-01' and extract(year from start_on)::int % 10 = 0)))),
  constraint events_end_partial check (
    (end_on is null and end_precision is null)
    or (end_on is not null and end_precision is not null and (end_precision = 'day'
      or (end_precision = 'month'  and extract(day from end_on) = 1)
      or (end_precision = 'year'   and to_char(end_on, 'MM-DD') = '01-01')
      or (end_precision = 'decade' and to_char(end_on, 'MM-DD') = '01-01' and extract(year from end_on)::int % 10 = 0)))),
  constraint events_period_order check (
    (end_age is null or end_age >= start_age) and (end_on is null or end_on >= start_on)),
  constraint events_age_bounds check (age_min >= 0 and age_max >= age_min and age_max <= 130),
  constraint events_type_kind check (
    (event_type <> 'memory' or kind = 'past') and (event_type <> 'wish' or kind = 'plan')),
  constraint events_title_len check (char_length(title) between 1 and 80),
  constraint events_summary_len check (summary is null or char_length(summary) <= 2000)
);
alter table public.life_events enable row level security;

create unique index events_legacy_id on public.life_events (person_id, legacy_id) where legacy_id is not null;

-- 공개 버전. 나이를 다시 계산할 수 있도록 시간 원본(anchor·나이·날짜)도 함께 스냅샷한다 (3.2절 재계산).
-- choice_snapshot, terms_snapshot, claim_ids는 B2(선택·분류어·출처)에서 채운다.
create table public.life_event_versions (
  id              uuid primary key default gen_random_uuid(),
  event_id        uuid not null references public.life_events (id) on delete cascade,
  version_no      int  not null check (version_no >= 1),
  kind            text not null,
  event_type      text not null,
  anchor          text not null,
  start_age       numeric,
  end_age         numeric,
  start_on        date,
  start_precision text,
  end_on          date,
  end_precision   text,
  title           text not null,
  summary         text,
  age_min         numeric,
  age_max         numeric,
  choice_snapshot jsonb,
  terms_snapshot  jsonb,
  claim_ids       uuid[],
  approved_by     uuid references public.profiles (id) on delete set null,
  approved_at     timestamptz not null default now(),
  unique (event_id, version_no)
);
alter table public.life_event_versions enable row level security;

alter table public.life_events
  add constraint events_published_version_fk
  foreign key (published_version_id) references public.life_event_versions (id);

-- 인덱스: 같은 나이 탐색(공개 버전), 공개 행, 사람별 작업본, 검토 대기열 (8절).
-- event_terms·claims·event_embeddings 인덱스는 그 테이블과 함께 B2에서 만든다.
create index versions_age_range on public.life_event_versions using gist (numrange(age_min, age_max, '[]'));
create index events_published   on public.life_events (published_version_id)
  where visibility = 'public' and published_version_id is not null and deleted_at is null;
create index events_person_age  on public.life_events (person_id, age_min);
create index events_draft_queue on public.life_events (draft_status)
  where draft_status in ('ai_extracted', 'in_review', 'disputed');
create index person_versions_person on public.person_versions (person_id);
create index event_versions_event   on public.life_event_versions (event_id);
