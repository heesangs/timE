# DATABASE — 데이터 모델과 접근 권한

> 상태: **초안 (검토 대기)** · 작성일 2026-12-06
> 아직 DB는 없다. 이 문서는 Phase 2(로컬 스키마 v2)와 Phase 3(Supabase)의 설계 기준이다.
> 이 문서의 SQL은 설계 예시다. 실제 변경은 `supabase/migrations/`의 마이그레이션으로만 하고, 사람이 승인해야 한다 (`AGENTS.md` 5절).

---

## 1. 현재 데이터 (v1) [사실]

`localStorage['lifeclock:v1']`에 JSON 하나를 저장한다 (`src/lib/storage.ts`, `src/types.ts`).

```ts
AppData {
  version: 1
  birthDate: 'YYYY-MM-DD'
  lifeSpan: 100 | 80
  firstReaction: 'rushed' | 'justRight' | 'hopeful' | null
  firstReactionAskedAt: ISO | null
  traces: { id, age /*소수 1자리*/, kind: 'past'|'future', text /*1~20자*/, createdAt }[]
  reflections: { before, after, createdAt }[]
}
```

한계:
- 사건이 **나이(age)로만** 표현된다. 날짜, 날짜 정확도, 발생일과 작성일의 구분이 없다.
- 계정과 인생의 주인공이 구분되지 않는다 (한 브라우저 = 한 사람).
- version이 다르면 데이터를 버린다 (마이그레이션 없음).

---

## 2. 핵심 개념

| 개념 | 설명 |
| --- | --- |
| **Profile (계정)** | 로그인한 사람. Supabase `auth.users`와 1:1 |
| **Person (인생의 주인공)** | 인생 시계와 타임라인의 대상. 나 자신, 위인, 크리에이터 모두 Person이다 |
| **Life Event (사건)** | Person의 인생 위에 놓이는 한 점. 지난 일(past) 또는 바라는 일·계획(plan) |
| **Reflection (관점 응답)** | 탐색 전후 느낌. 사건이 아니라 "서비스를 쓴 경험"이라 따로 둔다 |

**계정과 주인공을 분리하는 이유:** 한 계정이 자기 인생(self)을 갖고, 편집자 계정은 위인 여러 명을 관리하며, 크리에이터는 나중에 자기 Person을 "인증 소유"할 수 있다. 같은 시계·타임라인·비교 코드로 모두를 다룬다.

---

## 3. ERD

```mermaid
erDiagram
    profiles ||--o| people : "owns (self)"
    profiles ||--o{ people : "manages (editor)"
    people ||--o{ life_events : has
    life_events ||--o{ event_sources : "cited by"
    life_events ||--o{ event_media : has
    life_events }o--o{ categories : "tagged (event_categories)"
    people ||--o{ shares : "shared via"
    life_events ||--o{ shares : "shared via"
    profiles ||--o{ shares : "grants"
    profiles ||--o{ reflections : records
    people ||--o{ reflections : "about"

    profiles {
        uuid id PK "= auth.users.id"
        text display_name
        text role "user | editor | admin"
        smallint life_span_pref "80 | 100"
        timestamptz created_at
        timestamptz deleted_at
    }
    people {
        uuid id PK
        text kind "self | public_figure | creator"
        uuid owner_profile_id FK "self·인증 크리에이터만"
        text display_name
        date birth_date
        text birth_precision "day | month | year"
        date death_date
        text visibility "private | link | public"
        text verification "unverified | pending | verified | disputed"
        text slug "공개 인물 URL"
        timestamptz created_at
        timestamptz updated_at
        timestamptz deleted_at
    }
    life_events {
        uuid id PK
        uuid person_id FK
        uuid author_profile_id FK
        text kind "past | plan"
        date occurred_on "precision에 맞춰 내림"
        text date_precision "day | month | year"
        numeric legacy_age "v1 이관분만"
        text title "1~80자"
        text body "선택, 2000자"
        text visibility "private | link | public"
        text verification
        timestamptz recorded_at "실제 작성 시각"
        timestamptz updated_at
        timestamptz deleted_at
    }
    event_sources {
        uuid id PK
        uuid event_id FK
        text url
        text citation
        text source_type "book | article | official | interview | other"
        timestamptz accessed_at
    }
    event_media {
        uuid id PK
        uuid event_id FK
        text storage_path "bucket/owner/..."
        text mime_type
        int width
        int height
        text alt_text
    }
    categories {
        smallint id PK
        text slug
        text label
    }
    shares {
        uuid id PK
        uuid granted_by FK
        uuid person_id FK "둘 중 하나"
        uuid event_id FK "둘 중 하나"
        uuid grantee_profile_id FK "특정인 공유"
        text token_hash "링크 공유"
        timestamptz expires_at
        timestamptz revoked_at
    }
    reflections {
        uuid id PK
        uuid profile_id FK
        uuid person_id FK
        text before_reaction
        text after_reaction
        timestamptz created_at
    }
```

---

## 4. 날짜와 나이

### 4.1 날짜 정확도
- `occurred_on`은 항상 `date`로 저장하고, 모르는 부분은 내린다: 연도만 알면 `YYYY-01-01` + `date_precision='year'`, 월까지 알면 `YYYY-MM-01` + `'month'`.
- 화면에 표시하거나 나이를 계산할 때는 정확도를 반영한다. 연도만 아는 사건은 그 해의 **중간**(7월 1일)으로 계산하고 "약"을 붙인다.
- 위인의 생년월일도 `birth_precision`을 갖는다. 기원전이나 아주 오래된 날짜가 필요해지면 그때 `date` 대신 연도 정수 + 정확도로 바꾸는 것을 검토한다 (지금은 필요 없음).

### 4.2 발생일과 작성일
- `occurred_on`: 사건이 일어난(또는 일어나길 바라는) 날
- `recorded_at`: 사용자가 실제로 기록한 시각 (서버 `now()`, 클라이언트가 바꿀 수 없음)
- `kind='plan'`이면 `occurred_on`이 미래여도 된다. `kind='past'`이면 `occurred_on <= current_date`를 제약조건으로 건다.

### 4.3 공통 시간 계산 모듈 (`src/domain/time/`)
- `ageAt(birth: PartialDate, at: PartialDate): { years: number, precision }` — 정확한 경우 달력 기준, 그렇지 않으면 근사
- `clockPosition(age, lifeSpan)` — 현재 `src/lib/lifeClock.ts`의 `ageToMinutes`/`ageToAngle`
- `alignByAge(people[], events[])` — 여러 사람을 "같은 나이" 축에 맞춰 비교
- 이 모듈은 문구를 반환하지 않는다. 표시는 `shared/copy`가 맡는다 (ARCHITECTURE A2).

### 4.4 원본 데이터와 파생 데이터

| 원본 (저장) | 파생 (계산, 저장 안 함) |
| --- | --- |
| `people.birth_date`, `birth_precision` | 현재 나이, 시계 위치, 남은 시간 |
| `life_events.occurred_on`, `date_precision` | 사건 당시 나이, 시계 각도, 점 배치·겹침 |
| `profiles.life_span_pref` | 각도·분 변환 |
| `reflections` | 반응 분포 통계 (필요하면 materialized view) |

예외: 정렬·필터에 꼭 필요한 값(예: 인물 비교용 `age_at_event`)은 **생성 열**(`generated always as`)이나 뷰로 두고 직접 쓰지 않는다.

---

## 5. 소유권과 권한

| 대상 | 읽기 | 쓰기 |
| --- | --- | --- |
| 내 `profiles` 행 | 본인 | 본인 (`role`은 관리자만) |
| `people` kind=self | 본인, 그리고 visibility·shares에 따라 | 본인 |
| `people` kind=public_figure | visibility=public이면 누구나 | editor/admin만 |
| `people` kind=creator (미인증) | public이면 누구나 | editor/admin만 |
| `people` kind=creator (인증 소유) | public이면 누구나 | 소유 크리에이터 + editor/admin |
| `life_events` | 부모 Person을 읽을 수 있고, 이벤트 visibility가 허용할 때 | 부모 Person에 쓸 수 있는 사람 |
| `event_sources` | 이벤트와 같음 | editor/admin (self 이벤트는 본인) |
| `shares` | 발급자와 수신자 | 발급자 (Edge Function을 거쳐서) |
| `reflections` | 본인 | 본인 (삽입만, 수정 불가) |

**기본값은 비공개:** `people.visibility`와 `life_events.visibility`의 기본값은 `'private'`다. 공개로 바꾸는 것은 사용자가 명시적으로 할 때만 한다.

**공개 범위는 Person과 이벤트 중 더 좁은 쪽을 따른다:** Person이 private이면 이벤트가 public이어도 보이지 않는다.

---

## 6. RLS 정책 (예시)

모든 테이블에 RLS를 켠다. `anon` 역할은 공개 인물·공개 이벤트 읽기만 할 수 있다.

```sql
-- 공통 헬퍼
create function public.is_editor() returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('editor', 'admin') and deleted_at is null
  );
$$;

create function public.can_write_person(p_person uuid) returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.people p
    where p.id = p_person and p.deleted_at is null
      and (p.owner_profile_id = auth.uid() or public.is_editor())
  );
$$;

-- people
alter table public.people enable row level security;

create policy people_select on public.people for select using (
  deleted_at is null and (
    visibility = 'public'
    or owner_profile_id = auth.uid()
    or public.is_editor()
    or exists (select 1 from public.shares s
               where s.person_id = people.id and s.grantee_profile_id = auth.uid()
                 and s.revoked_at is null and (s.expires_at is null or s.expires_at > now()))
  )
);

create policy people_insert_self on public.people for insert with check (
  kind = 'self' and owner_profile_id = auth.uid()
);
create policy people_insert_editor on public.people for insert with check (
  kind <> 'self' and public.is_editor()
);
create policy people_update on public.people for update
  using (public.can_write_person(id)) with check (public.can_write_person(id));

-- life_events
alter table public.life_events enable row level security;

create policy events_select on public.life_events for select using (
  deleted_at is null
  and exists (select 1 from public.people p where p.id = person_id)   -- people RLS가 함께 적용된다
  and (visibility = 'public' or public.can_write_person(person_id))
);
create policy events_write on public.life_events for all
  using (public.can_write_person(person_id))
  with check (public.can_write_person(person_id) and author_profile_id = auth.uid());
```

- 링크 공유(`token_hash`)는 RLS로 처리하지 않는다. Edge Function이 토큰을 확인한 뒤 `service_role`로 허용된 범위만 읽어 돌려준다.
- `security definer` 함수는 `search_path = ''`로 고정하고, 테이블 이름에 스키마를 붙인다.
- 정책을 바꿀 때마다 pgTAP 또는 SQL 테스트로 "다른 사용자의 private 이벤트가 보이지 않는다"를 확인한다.

---

## 7. 제약조건과 인덱스

```sql
-- 제약조건 예시
alter table public.people
  add constraint people_owner_matches_kind check (
    (kind = 'self' and owner_profile_id is not null) or kind <> 'self'),
  add constraint people_birth_before_death check (death_date is null or death_date >= birth_date);

create unique index people_one_self_per_profile
  on public.people (owner_profile_id) where kind = 'self' and deleted_at is null;
create unique index people_slug_unique on public.people (slug) where slug is not null;

alter table public.life_events
  add constraint events_title_len check (char_length(title) between 1 and 80),
  add constraint events_body_len check (body is null or char_length(body) <= 2000),
  add constraint events_past_not_future check (kind <> 'past' or occurred_on <= current_date),
  add constraint events_precision_floor check (
    (date_precision = 'year'  and extract(month from occurred_on) = 1 and extract(day from occurred_on) = 1) or
    (date_precision = 'month' and extract(day from occurred_on) = 1) or
     date_precision = 'day');

-- 조회 패턴에 맞춘 인덱스
create index events_person_date on public.life_events (person_id, occurred_on) where deleted_at is null;
create index events_public on public.life_events (occurred_on) where visibility = 'public' and deleted_at is null;
create index people_public_kind on public.people (kind, display_name) where visibility = 'public' and deleted_at is null;
create index shares_grantee on public.shares (grantee_profile_id) where revoked_at is null;
```

enum 성격의 열은 처음에는 `text + check`로 두고, 값이 굳으면 Postgres enum으로 바꾼다 (값을 추가하기 쉽게 하려는 것).

---

## 8. 로컬 데이터 이관 (v1 → v2 → 서버)

1. **v2 로컬 스키마 (Phase 2):** `localStorage['lifeclock:v2']`에 Person·LifeEvent 형태로 저장한다. 앱이 시작될 때 `lifeclock:v1`이 있으면 변환해서 v2로 쓰고, **v1 키는 변환이 성공한 뒤 7일 동안 백업 키로 남긴다** (`lifeclock:v1:backup`).
2. **Trace → LifeEvent 변환 규칙:**
   - `occurred_on = birthDate + age × 365.25일`, 월 1일로 내림, `date_precision='month'`
   - `legacy_age = age`를 함께 보관해 시계 위치가 바뀌지 않게 한다
   - `kind: 'future' → 'plan'`, `text → title`, `createdAt → recorded_at`
3. **첫 로그인 (Phase 3):** 로컬 v2 데이터가 있으면 "이 기기의 기록을 계정으로 옮길까요?"를 묻고, Edge Function `import-local`이 한 트랜잭션으로 넣는다. 같은 `id`(UUID)가 이미 있으면 건너뛴다 (재시도해도 안전하게).
4. 변환 함수는 순수 함수로 만들고, v1 실제 샘플로 테스트한다.

---

## 9. 삭제, 내보내기, 복구

| 작업 | 정책 |
| --- | --- |
| 이벤트 삭제 | `deleted_at` 설정 (soft delete). 30일 뒤 예약 작업이 hard delete와 미디어 삭제를 한다 |
| 이벤트 복구 | 30일 안에는 "최근 삭제"에서 되돌릴 수 있다 |
| 계정 삭제 | 즉시 로그인 차단 + 모든 Person·이벤트 soft delete. 30일 뒤 hard delete(Storage 포함). 공개 인물 편집 이력의 `author_profile_id`는 null로 바꾼다 |
| 내보내기 | 본인 Person·이벤트·출처·반응을 JSON으로 내보낸다(미디어는 서명 URL 목록). 로컬 모드에서도 같은 형식으로 제공한다 |
| 가져오기 | 내보내기 JSON을 그대로 가져올 수 있게 한다 (id 충돌 시 건너뛰기) |

---

## 10. 미디어(Storage)

- 버킷 `event-media`는 **private**. 경로는 `{owner_profile_id}/{event_id}/{uuid}.{ext}`.
- Storage 정책: 첫 경로 조각이 `auth.uid()`와 같을 때만 업로드·삭제할 수 있다. 공개 이벤트의 미디어는 서명 URL(짧은 만료)이나 공개 버킷 사본으로 제공한다.
- 업로드 제한: 이미지(jpeg/png/webp)만, 5MB 이하. 서버에서 EXIF(위치 정보)를 제거한다.
- 위인 이미지는 라이선스와 출처를 `event_sources`에 함께 남긴다.

---

## 11. 백업과 환경

- **환경:** local(Supabase CLI, Docker) / staging / production은 각각 다른 프로젝트다. staging에는 실제 사용자 데이터를 복사하지 않고 seed 데이터만 넣는다.
- **백업:** production은 Supabase 일일 백업 + PITR(유료 플랜 전환 시점에 결정). 분기마다 staging에서 복구 리허설을 한다.
- **마이그레이션 순서:** 로컬에서 `supabase db reset`으로 검증 → PR 리뷰(사람) → staging 적용 → production 적용. 되돌릴 수 없는 변경(열 삭제, 타입 변경)은 "추가 → 이관 → 제거" 세 번의 배포로 나눈다.
