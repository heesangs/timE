# DATABASE — 데이터 모델과 접근 권한

> 상태: **초안 (검토 대기)** · 작성일 2026-12-06 · 개정 2026-12-06 (같은 나이 탐색과 AI 데이터 구조 반영)
> 아직 DB는 없다. 이 문서는 Phase 2(로컬 스키마 v2)와 Phase 3 이후(Supabase)의 설계 기준이다.
> 이 문서의 SQL은 설계 예시다. 실제 변경은 `supabase/migrations/`의 마이그레이션으로만 하고, 사람이 승인해야 한다 (`AGENTS.md` 5절).

---

## 0. 이 데이터베이스가 답해야 하는 질문

서비스의 중심은 **"같은 나이"**다. 사용자가 시계 바늘을 35세에 두면 아래 질문에 답할 수 있어야 한다.

| 질문 | 필요한 것 |
| --- | --- |
| 다른 사람들은 35세에 무엇을 겪었나? | 모든 사건의 **나이 범위**를 같은 형식으로 저장하고, 범위로 빠르게 검색 |
| 35세에 진행 중이던 일은? | 점이 아니라 **기간**인 사건 |
| 나와 같은 나이에 비슷한 고민을 한 사람은? | 사건에 붙은 **고민·가치관 분류** + 의미 검색(임베딩) |
| 인생의 전환점에서 다른 사람은 무엇을 골랐나? | **선택**(고려한 선택지, 고른 것, 이유) |
| 내 미래 계획과 비슷한 경험을 한 사람은? | 사용자의 **계획**(plan)과 인물의 실제 사건 비교 |
| 이 내용은 믿을 수 있나? | 사실마다 **출처·근거·검토 상태** |

위인 데이터는 보여주기 위한 콘텐츠가 아니라, AI가 사용자의 인생을 이해하고 새로운 관점을 제시하기 위한 **지식 자산**이다. 그래서 "무엇을 보여주나"보다 **"출처가 있는 구조화된 사실"**을 저장하는 데 초점을 둔다.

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

- 기록(Trace)은 **나이에 고정**된다. 생년월일을 바꿔도 점은 같은 나이에 남는다 (`src/lib/copy.ts` `birthDateHint`: "남긴 기록은 그대로 있어요"). v2도 이 동작을 지킨다.
- 계정과 인생의 주인공이 구분되지 않는다 (한 브라우저 = 한 사람).
- version이 다르면 데이터를 버린다 (마이그레이션 없음 → ROADMAP 1-10에서 먼저 고친다).

---

## 2. 핵심 개념

| 개념 | 설명 |
| --- | --- |
| **Profile (계정)** | 로그인한 사람. Supabase `auth.users`와 1:1 |
| **Person (인생의 주인공)** | 시계와 타임라인의 대상. 나 자신(self), 위인(public_figure), 크리에이터(creator) 모두 Person이다 |
| **Life Event (사건)** | Person의 인생 위의 점 또는 기간. 지난 일(past) 또는 계획·바람(plan) |
| **Choice (선택)** | 사건 중 "고른 것"이 있는 경우의 세부: 선택지, 고른 것, 이유, 결과 |
| **Term (분류어)** | 가치관·고민·성향·주제를 표현하는 통제된 어휘 |
| **Source / Claim (출처 / 주장)** | 원천 자료와, 그 자료에서 뽑은 사실 하나하나. 검토 상태를 가진다 |
| **Reflection (관점 응답)** | 탐색 전후 느낌. 사건이 아니라 서비스 사용 경험이라 따로 둔다 |

**계정과 주인공을 분리하는 이유:** 한 계정이 자기 인생(self)을 갖고, 편집자 계정은 위인 여러 명을 관리하며, 크리에이터는 나중에 자기 Person을 본인 인증 후 직접 관리(claim)할 수 있다. 같은 시계·타임라인·비교 코드로 모두를 다룬다.

---

## 3. 나이 축 (가장 중요한 설계)

### 3.1 사건의 시간을 두 가지 기준으로 기록한다 (`anchor`)

| anchor | 쓰는 곳 | 원본 열 | 의미 |
| --- | --- | --- | --- |
| `age` | 사용자 기록, 미래 계획 | `start_age`, `end_age` | "35세의 나"처럼 나이 자체가 의미다. 생년월일을 바꿔도 나이가 유지된다 (v1 동작 보존) |
| `date` | 위인·크리에이터의 사건 | `start_on`, `start_precision`, `end_on`, `end_precision` | 실제로 일어난 날이 사실이고, 나이는 생년월일에서 계산한다 |

- 날짜 정확도 `precision`: `day | month | year | decade`. 모르는 부분은 내려서 저장한다 (연도만 알면 `YYYY-01-01` + `year`). Postgres `date`는 기원전 4713년까지 표현하므로 고대 인물도 다룰 수 있다.
- `end_*`가 있으면 **기간 사건**이다 (유학, 투병, 재직). 없으면 한 시점이다.

### 3.2 모든 사건에 나이 범위를 저장한다 (`age_min`, `age_max`)

같은 나이 탐색은 "이 사건이 몇 세에 일어났나"를 **모든 사람에 대해 같은 형식으로** 빠르게 찾아야 한다. 그래서 원본과 별도로 **나이 범위를 계산해 저장**한다. "파생 데이터는 저장하지 않는다"는 원칙의 명시적 예외다 (ADR-005).

- `anchor='age'`: `age_min = start_age`, `age_max = coalesce(end_age, start_age)`
- `anchor='date'`: 생년월일과 사건 날짜를 각각 정확도만큼의 구간으로 보고 계산한다.
  - 출생 구간 `[b_lo, b_hi]`, 사건 구간 `[e_lo, e_hi]` (예: 연도 정확도 → 1월 1일 ~ 12월 31일)
  - `age_min = years(e_lo − b_hi)`, `age_max = years(e_hi_or_end − b_lo)`
  - 예: 1879년생(연도만), 1914년 사건(연도만) → 약 34.0 ~ 36.0세 → 화면에는 "약 35세"
- 계산 함수 `public.compute_age_range(...)`를 DB와 `src/domain/time/`에 **같은 규칙으로** 두고, 같은 테스트 사례로 검증한다.
- 사건을 넣거나 고칠 때 트리거가 계산한다. Person의 생년월일·정확도가 바뀌면 그 사람의 `anchor='date'` 사건을 다시 계산한다 (`anchor='age'` 사건은 바뀌지 않는다).

### 3.3 같은 나이 조회

```sql
-- 바늘이 35세에 멈췄을 때: 공개·검증된 인물의 34.5~35.5세 사건
select e.id, e.person_id, e.title, e.event_type, e.age_min, e.age_max,
       -- 범위가 좁을수록(확실할수록) 위로
       upper(r * q) - lower(r * q) as overlap,
       e.age_max - e.age_min      as uncertainty
from public.life_events e
join public.people p on p.id = e.person_id
cross join lateral (select numrange(e.age_min, e.age_max, '[]') as r,
                           numrange(34.5, 35.5, '[)')          as q) x
where p.kind <> 'self' and p.visibility = 'public' and e.review_status = 'verified'
  and e.deleted_at is null
  and numrange(e.age_min, e.age_max, '[]') && numrange(34.5, 35.5, '[)')
order by uncertainty asc, overlap desc
limit 50;
-- 인덱스는 8절의 events_age_range (같은 식이어야 인덱스를 탄다)
```

- **비교 축은 절대 나이다** (35세 대 35세). 기준 수명(80/100)이 다르면 시계의 같은 각도라도 나이가 다르므로 각도로 비교하지 않는다 (ADR-013). 시대 차이를 보정한 "상대 생애 단계" 비교는 후속 선택지다.
- **사망한 인물:** `people.death_on`이 있으면 사망 나이 범위를 계산해 두고, 그 이후 나이에서는 "이미 생을 마친 나이"로 표시한다. 살아 있는 인물은 현재 나이 이후의 사건이 없다.
- **탐색 중 조회 시점:** 바늘을 돌리는 동안에는 조회하지 않는다. 멈췄을 때(현재의 dwell 시점) 1세 구간으로 조회한다. 정수 나이별 요약(나이 × 사건 유형 × 분류어 개수)은 materialized view `age_bucket_summary`로 미리 만들어 둔다.
  - **materialized view에는 RLS가 적용되지 않는다.** 그래서 정의 자체를 `visibility='public' and review_status='verified' and deleted_at is null` 데이터로 한정하고, API에 노출하지 않는 `private` 스키마에 둔다. 클라이언트는 `security definer` SQL 함수 `public.age_bucket_counts(age)`로만 읽는다.

### 3.4 원본 데이터와 파생 데이터

| 원본 (사람·AI가 입력) | 저장된 파생 (트리거가 유지) | 계산만 (저장 안 함) |
| --- | --- | --- |
| `people.birth_on/precision`, `death_on/precision` | `people.death_age_min/max` | 현재 나이, 남은 시간 |
| `life_events.anchor`, `start_age/end_age` 또는 `start_on/end_on/precision` | `life_events.age_min/age_max` | 시계 각도, 점 배치·겹침 |
| `claims`, `event_terms`, `event_choices` | 임베딩, `age_bucket_summary` | 추천 점수, 유사도 |
| `profiles.life_span_pref` | — | 각도·분 변환 |

---

## 4. AI 데이터 구조화를 위한 모델

자료 수집 → AI 구조화 → 인생 DB → AI 검색·비교 → 맞춤 추천의 흐름에서, DB가 담아야 하는 것을 정리한다. 파이프라인 구조는 `docs/ARCHITECTURE.md` 3.9절.

### 4.1 사건 유형 (`life_events.event_type`)

`milestone`(출생·졸업·결혼 등 이정표) · `choice`(중요한 선택) · `challenge`(도전) · `failure`(실패·좌절) · `turning_point`(전환점) · `achievement`(성취) · `loss`(상실) · `period`(기간 경험) · `memory`(사용자 기억, v1 past) · `wish`(사용자 바람, v1 future)

고정 어휘이고 `taxonomy_version`으로 버전을 관리한다. 값을 추가할 수는 있지만, 지우려면 이관이 필요하다.

`kind`와의 관계: `kind`는 "이미 일어났나(past) / 앞으로의 계획·바람인가(plan)"만 나타내고, `event_type`은 사건의 성격이다. `memory`는 `kind='past'`에서만, `wish`는 `kind='plan'`에서만 쓴다(CHECK). 나머지 유형은 둘 다 쓸 수 있다 (예: plan + choice = "앞으로 내릴 선택").

### 4.2 선택 (`event_choices`)

| 열 | 설명 |
| --- | --- |
| `event_id` | 대상 사건 (event_type = choice 또는 turning_point) |
| `options` | `jsonb` 배열: `[{label, chosen: bool}]` |
| `rationale` | 그렇게 고른 이유 (근거 claim 필요) |
| `outcome` | 알려진 결과 (선택) |

### 4.3 가치관·고민·성향·주제 (`taxonomy_terms`)

- `facet`: `value`(가치관) · `concern`(고민) · `trait`(성향) · `theme`(경험 주제) · `interest`(관심사)
- 계층 구조(`parent_id`)와 버전을 가진 **통제 어휘**다. 자유 태그는 AI 매칭을 흩뜨리므로 쓰지 않는다. 새 어휘는 편집자가 승인해서 추가한다.
- 연결: `event_terms(event_id, term_id, weight, claim_id)`, `person_terms(person_id, term_id, weight, claim_id)`. 인물의 가치관은 반드시 근거 사건이나 근거 claim에 연결한다.

### 4.4 출처와 주장 (`source_documents`, `claims`)

- `source_documents`: 원천 자료 하나 (전기, 인터뷰, 공식 프로필, 역사 자료, 크리에이터 콘텐츠).
  - 열: `source_type`, `title`, `url`, `author`, `published_on`, `license`, `retention`(`reference_only` | `excerpt` | `licensed_full`), `fetched_at`
  - **저작권 원칙:** 기본값은 `reference_only`다. 원문 전체는 라이선스가 확인된 경우(`licensed_full`)만 저장한다. 보통은 위치 정보와 짧은 인용(300자 이하), 임베딩만 남긴다.
- `claims`: 자료에서 뽑은 **사실 하나**.
  - 열: `subject_type`(person/event/choice/term_link), `subject_id`, `field`, `value jsonb`, `source_document_id`, `locator`(쪽·타임코드·문단), `excerpt`, `extracted_by`(`ai` | `human`), `extraction_run_id`, `confidence`, `review_status`, `reviewed_by`, `reviewed_at`
  - 사건 하나의 날짜, 나이, 유형, 선택지, 가치관 연결은 각각 다른 claim이 근거가 될 수 있다. 서로 다른 자료가 다른 말을 하면 claim이 여러 개 생기고, 편집자가 하나를 채택한다(`review_status='verified'`, 나머지는 `superseded`).
- `extraction_runs`: `model`, `prompt_version`, `source_document_id`, `status`, `cost`, `stats jsonb`, `started_at`. 같은 자료를 다른 모델·프롬프트로 다시 추출해 비교할 수 있게 한다.
- **공개 범위:** `claims`, `source_documents`, `extraction_runs` 원본 테이블은 편집자와 서버만 읽는다. RLS는 행 단위라 열을 골라 숨길 수 없으므로, 화면에 보여줄 출처는 공개용 뷰 `public_event_sources`(`security_invoker = true`)로만 내보낸다. 이 뷰는 `verified` claim의 사건 id, 출처 제목·URL·종류, 짧은 인용만 담는다. 신뢰도, 모델, 프롬프트, 원문 위치 같은 내부 정보는 담지 않는다.

### 4.5 검토 상태 (`review_status`)

`life_events`, `people`(kind ≠ self), `claims`, `event_terms`, `person_terms`에 둔다.

```
ai_extracted ──▶ in_review ──▶ verified
      │               │
      └──────▶ rejected ◀┘          verified ──▶ disputed (정정 요청 접수) ──▶ verified / rejected
```

- **공개 화면과 추천에는 `verified`만 쓴다** (ADR-011). AI 추출 결과는 같은 테이블에 들어가지만 RLS가 일반 사용자에게 보여주지 않는다. 즉 `review_status`가 검토 대기열 역할을 한다.
- **검토는 production DB 안에서 한다.** 수집 파이프라인은 production에 `ai_extracted`로 쓰고, 편집자가 같은 DB에서 `verified`로 올린다. staging은 파이프라인·프롬프트를 시험하고 품질을 재는 용도이며, staging의 데이터를 production으로 옮기지 않는다.
- **insert로 검토를 건너뛸 수 없다.** 편집자나 서버가 아닌 사람이 `self`가 아닌 Person에 사건을 넣으면(예: 인증된 크리에이터) 트리거가 `review_status`를 `in_review`로 강제한다 (7.1절).
- 사용자 본인 기록(self)은 검토 대상이 아니다. 기본값 `verified`이고 비공개다.

### 4.6 검색용 임베딩 (`pgvector`)

- `event_embeddings(event_id, model, dims, embedding vector(N), content_hash, created_at)`: 사건 제목·요약·선택·이유를 합쳐 만든다. 임베딩 모델을 바꾸면 새 행을 만들고, 다 만든 뒤 전환한다.
- 검색은 **구조 필터 + 의미 검색** 하이브리드: 먼저 나이 범위·사건 유형·분류어로 후보를 좁히고, 그 안에서 벡터 유사도로 순위를 매긴다 (ADR-012). 인덱스는 HNSW.
- 임베딩은 원문을 대신하지 않는다. 화면에 보여주는 근거는 항상 claim과 출처다.
- **접근:** `event_embeddings`에는 공개·검증된 인물 사건만 저장한다(사용자 본인 기록은 `user_embeddings`). 이 테이블은 RLS를 켜고 정책을 두지 않아 클라이언트가 읽을 수 없다. 서버(`service_role`)와 검색용 `security definer` 함수만 읽는다.

### 4.7 사용자 쪽 데이터 (비공개)

| 테이블 | 내용 |
| --- | --- |
| `user_signals` | 관심사·고민·가치관·계획. `facet`, `term_id`(있으면), `text`, `at_age`(고민한 나이), `created_at` |
| `user_embeddings` | 사용자 신호와 기록에서 만든 임베딩. **본인만 접근**, 비교는 서버에서만 |
| `ai_consents` | `profile_id`, `scope`(matching / external_llm), `granted_at`, `revoked_at` |

- 사용자 데이터를 AI 분석에 쓰려면 `ai_consents`에 동의가 있어야 한다. 동의를 철회하면 `user_embeddings`를 지운다.
- 초기에는 **사용자 ↔ 공개 인물** 비교만 한다. 사용자끼리의 유사도는 계산하거나 노출하지 않는다 (커뮤니티 단계에서 별도 동의를 받은 뒤).
- 지금 사용자 기록은 20자 한 줄이라 매칭 신호가 약하다. 더 받을지는 제품 결정이다 (ROADMAP 9절 D8).

---

## 5. ERD

```mermaid
erDiagram
    profiles ||--o| people : "owns (self)"
    profiles ||--o{ ai_consents : grants
    profiles ||--o{ user_signals : records
    profiles ||--o{ reflections : records
    people ||--o{ life_events : has
    people ||--o{ person_terms : "described by"
    life_events ||--o| event_choices : "may have"
    life_events ||--o{ event_terms : "tagged"
    life_events ||--o{ event_media : has
    life_events ||--o{ event_embeddings : "indexed as"
    taxonomy_terms ||--o{ event_terms : ""
    taxonomy_terms ||--o{ person_terms : ""
    taxonomy_terms ||--o{ user_signals : ""
    source_documents ||--o{ claims : "evidence for"
    extraction_runs ||--o{ claims : produced
    source_documents ||--o{ extraction_runs : "processed by"
    people ||--o{ shares : "shared via"
    profiles ||--o{ shares : grants
    profiles ||--o{ user_embeddings : "owns (private)"
    life_events ||--o{ life_event_revisions : "audited by"

    profiles {
        uuid id PK "= auth.users.id"
        text role "user | editor | admin"
        smallint life_span_pref "80 | 100"
        timestamptz deleted_at
    }
    people {
        uuid id PK
        text kind "self | public_figure | creator"
        uuid owner_profile_id FK
        text display_name
        text slug
        date birth_on
        text birth_precision
        date death_on
        text death_precision
        numeric death_age_min "derived"
        numeric death_age_max "derived"
        text visibility "private | shared | public"
        text review_status
        timestamptz deleted_at
    }
    life_events {
        uuid id PK
        uuid person_id FK
        uuid author_profile_id FK
        text kind "past | plan"
        text event_type
        text anchor "age | date"
        numeric start_age
        numeric end_age
        date start_on
        text start_precision
        date end_on
        text end_precision
        numeric age_min "derived"
        numeric age_max "derived"
        text title
        text summary
        text visibility
        text review_status
        timestamptz recorded_at
        timestamptz deleted_at
    }
    event_choices {
        uuid event_id PK
        jsonb options
        text rationale
        text outcome
    }
    taxonomy_terms {
        int id PK
        text facet "value | concern | trait | theme | interest"
        text slug
        text label
        int parent_id
        int taxonomy_version
    }
    event_terms {
        uuid event_id FK
        int term_id FK
        real weight
        uuid claim_id FK
    }
    person_terms {
        uuid person_id FK
        int term_id FK
        real weight
        uuid claim_id FK
    }
    source_documents {
        uuid id PK
        text source_type
        text url
        text license
        text retention
    }
    claims {
        uuid id PK
        text subject_type
        uuid subject_id
        text field
        jsonb value
        uuid source_document_id FK
        text locator
        text excerpt
        text extracted_by "ai | human"
        uuid extraction_run_id FK
        real confidence
        text review_status
    }
    extraction_runs {
        uuid id PK
        uuid source_document_id FK
        text model
        text prompt_version
        text status
    }
    event_embeddings {
        uuid event_id FK
        text model
        vector embedding
    }
    event_media {
        uuid id PK
        uuid event_id FK
        text storage_path
        text license
    }
    user_signals {
        uuid id PK
        uuid profile_id FK
        text facet
        int term_id FK
        text text
        numeric at_age
    }
    ai_consents {
        uuid profile_id FK
        text scope
        timestamptz granted_at
        timestamptz revoked_at
    }
    shares {
        uuid id PK
        uuid granted_by FK
        uuid person_id FK
        uuid grantee_profile_id FK
        text token_hash
        timestamptz expires_at
        timestamptz revoked_at
    }
    reflections {
        uuid id PK
        uuid profile_id FK
        text before_reaction
        text after_reaction
    }
    user_embeddings {
        uuid profile_id FK
        text model
        vector embedding
        timestamptz created_at
    }
    life_event_revisions {
        bigint id PK
        uuid event_id FK
        uuid changed_by FK
        jsonb before
        jsonb after
        timestamptz changed_at
    }
```

- `user_embeddings`는 `user_signals`와 같은 소유 규칙을 따른다 (본인만, 계산은 서버).
- `life_event_revisions`는 사건 변경을 기록하는 감사 테이블이다. 트리거만 쓰고, 편집자와 해당 Person의 소유자만 읽는다.
- `age_bucket_summary`(materialized view)와 `public_event_sources`(뷰)는 테이블이 아니라서 그림에 넣지 않았다.

---

## 6. 소유권과 권한

| 대상 | 읽기 | 쓰기 |
| --- | --- | --- |
| 내 `profiles` 행 | 본인 | 본인 (`role`은 admin만, 트리거로 보호) |
| `people` kind=self | 본인, 공유받은 사람, visibility=public이면 누구나 | 본인 |
| `people` kind=public_figure / creator | `visibility='public' and review_status='verified'`이면 누구나 | editor/admin (인증된 크리에이터는 자기 Person의 일부 열) |
| `life_events` | 부모 Person을 읽을 수 있고, 이벤트 visibility가 허용하고, 인물 사건이면 verified일 때 | 부모 Person에 쓸 수 있는 사람 |
| `claims`, `source_documents`, `extraction_runs` | editor/admin, 서버만 (공개 출처는 뷰 `public_event_sources`로) | editor/admin, 수집 파이프라인(서버) |
| `event_embeddings`, `age_bucket_summary` | 서버와 `security definer` 함수만 | 서버만 |
| `user_signals`, `user_embeddings`, `ai_consents` | 본인만 | 본인 (임베딩은 서버만) |
| `shares` | 발급자와 수신자 | 발급자 (Edge Function을 거쳐서) |
| `reflections` | 본인 | 본인 (삽입만) |

**공개 범위:** `visibility`는 `private | shared | public`. 기본값은 `private`다 (ADR-006). 실제로 보이는 범위는 **Person과 사건 중 더 좁은 쪽**을 따른다. `shared`는 `shares`에 기록된 사람(또는 링크)만 볼 수 있다. 링크 공유는 Edge Function이 토큰을 확인한 뒤 처리하고, RLS는 계정 간 공유만 다룬다.

---

## 7. RLS 정책 (예시)

모든 테이블에 RLS를 켠다. `anon` 역할은 공개·검증된 인물 데이터 읽기만 할 수 있다.

```sql
-- 헬퍼 (security definer: RLS를 우회해 판단만 한다. search_path 고정)
create function public.is_editor() returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and role in ('editor','admin') and deleted_at is null);
$$;

create function public.can_write_person(p_person uuid) returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.people p
                 where p.id = p_person and p.deleted_at is null
                   and (p.owner_profile_id = auth.uid() or public.is_editor()));
$$;

create function public.can_read_person(p_person uuid) returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.people p
    where p.id = p_person and p.deleted_at is null and (
      (p.visibility = 'public' and (p.kind = 'self' or p.review_status = 'verified'))
      or p.owner_profile_id = auth.uid()
      or public.is_editor()
      or (p.visibility = 'shared' and public.can_read_shared(p.id))
    ));
$$;

-- 이 Person을 계정 공유로 받았는가 (보는 사람 기준)
create function public.can_read_shared(p_person uuid) returns boolean
  language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (
    select 1 from public.shares s
    where s.person_id = p_person and s.grantee_profile_id = auth.uid()
      and s.revoked_at is null and (s.expires_at is null or s.expires_at > now()));
$$;

-- 서버(파이프라인·Edge Function) 판별: JWT role 또는 전용 DB 역할
create function public.is_server() returns boolean
  language sql stable set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'role', '') = 'service_role'
      or session_user in ('ingestion_writer', 'postgres');
$$;

-- people
alter table public.people enable row level security;
create policy people_select on public.people for select using (public.can_read_person(id));
create policy people_insert_self on public.people for insert
  with check (kind = 'self' and owner_profile_id = auth.uid());
create policy people_insert_editor on public.people for insert
  with check (kind <> 'self' and public.is_editor());
create policy people_update on public.people for update
  using (public.can_write_person(id)) with check (public.can_write_person(id));

-- life_events: 동작별로 나눈다
alter table public.life_events enable row level security;
create policy events_select on public.life_events for select using (
  deleted_at is null and public.can_read_person(person_id) and (
    public.can_write_person(person_id)
    or (visibility = 'public' and review_status = 'verified')
    -- shared 사건은 Person이 public이어도 공유받은 사람에게만 보인다
    or (visibility = 'shared' and review_status = 'verified' and public.can_read_shared(person_id))
  ));
create policy events_insert on public.life_events for insert
  with check (public.can_write_person(person_id) and author_profile_id = auth.uid());
create policy events_update on public.life_events for update
  using (public.can_write_person(person_id)) with check (public.can_write_person(person_id));
create policy events_delete on public.life_events for delete
  using (public.can_write_person(person_id));
```

### 7.1 보호 열은 트리거로 막는다 (ADR-010)

`with check`는 "바뀐 뒤의 행에 쓸 권한이 있는가"만 본다. 그래서 정책만으로는 소유자가 `owner_profile_id`, `kind`, `review_status`를 바꾸는 것을 막지 못한다. 보호할 열은 트리거로 막는다.

```sql
create function public.guard_protected_columns() returns trigger
  language plpgsql security definer set search_path = '' as $$
begin
  -- 편집자, 서버, 그리고 나이 재계산 중(세션 플래그)은 통과
  if public.is_editor() or public.is_server()
     or current_setting('app.recompute', true) = 'on' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    -- insert로 검토를 건너뛰지 못하게: self가 아닌 Person의 사건은 검토 대기로
    if tg_table_name = 'life_events' and not exists (
         select 1 from public.people p where p.id = new.person_id and p.kind = 'self') then
      new.review_status := 'in_review';
    end if;
    if tg_table_name = 'people' and new.kind <> 'self' then
      new.review_status := 'in_review';
    end if;
    return new;  -- age_min/age_max는 뒤이은 계산 트리거가 덮어쓴다
  end if;

  if tg_table_name = 'people' and (
       new.owner_profile_id is distinct from old.owner_profile_id
    or new.kind            is distinct from old.kind
    or new.review_status   is distinct from old.review_status) then
    raise exception 'protected column';
  end if;
  if tg_table_name = 'life_events' and (
       new.person_id         is distinct from old.person_id
    or new.author_profile_id is distinct from old.author_profile_id
    or new.review_status     is distinct from old.review_status
    or new.age_min           is distinct from old.age_min      -- 파생값은 트리거만 쓴다
    or new.age_max           is distinct from old.age_max) then
    raise exception 'protected column';
  end if;
  if tg_table_name = 'profiles' and new.role is distinct from old.role then
    raise exception 'protected column';
  end if;
  return new;
end $$;
```

- 이 트리거는 `before insert or update`로 `people`, `life_events`, `profiles`에 건다.
- **나이 재계산:** Person의 생년월일·정확도가 바뀌면 계산 함수가 `set_config('app.recompute', 'on', true)`(트랜잭션 한정)를 켠 뒤 그 사람의 `anchor='date'` 사건을 다시 계산한다. 이 플래그가 없으면 보호 트리거가 `age_min` 변경을 막는다. 플래그는 `security definer` 계산 함수 안에서만 켠다.
- **서버 판별:** `is_server()`는 JWT의 `role`(`service_role`) 또는 전용 DB 역할(`ingestion_writer`)로 판단한다. 수집 워커는 DB에 직접 연결하므로 JWT가 없어서, 전용 역할이 필요하다. 이 역할은 인물 관련 테이블에만 insert/update 권한을 받고, 사용자 테이블(`user_*`, `ai_consents`, `reflections`)에는 권한이 없다.
- **생성 순서:** 실제 마이그레이션에서는 `can_read_shared`, `is_server`를 `can_read_person`보다 먼저 만든다 (SQL 함수 본문은 만들 때 검사되기 때문).
- `author_profile_id`는 insert 때만 정해지고 바뀌지 않는다. 그래서 편집자가 다른 사람이 쓴 사건을 고쳐도 작성자는 유지된다. 수정 이력은 `life_event_revisions`(감사 테이블)에 남긴다.
- `age_min`/`age_max`를 계산하는 트리거는 이 보호 트리거보다 **나중에** 실행되도록 이름 순서를 정한다.

### 7.2 정책 테스트 (pgTAP, 필수)

- 다른 사용자의 private Person·사건이 보이지 않는다
- 공유받은 사용자는 shared Person의 shared 사건을 보고, 철회 후에는 보지 못한다
- **public Person의 shared 사건은 `anon`과 공유받지 않은 사용자에게 보이지 않는다**
- `ai_extracted`, `in_review` 상태의 인물 사건은 일반 사용자와 `anon`에게 보이지 않는다
- 일반 사용자는 `role`, `kind`, `owner_profile_id`, `review_status`, `age_min`을 바꿀 수 없다
- **인증된 크리에이터가 `review_status='verified'`로 사건을 넣어도 `in_review`로 저장된다**
- **insert 때 넣은 `age_min`/`age_max`는 계산값으로 덮어써진다**
- 생년월일을 바꾸면 날짜 기준 사건의 나이가 다시 계산된다 (재계산이 보호 트리거에 막히지 않는다)
- 편집자가 고쳐도 `author_profile_id`는 바뀌지 않는다
- `claims`, `event_embeddings`, `age_bucket_summary`는 `anon`·일반 사용자가 직접 읽을 수 없고, `public_event_sources`에는 verified 출처만 나온다

---

## 8. 제약조건과 인덱스

```sql
alter table public.people
  add constraint people_self_has_owner check (kind <> 'self' or owner_profile_id is not null),
  add constraint people_birth_before_death check (death_on is null or birth_on is null or death_on >= birth_on);
create unique index people_one_self_per_profile on public.people (owner_profile_id)
  where kind = 'self' and deleted_at is null;
create unique index people_slug_unique on public.people (slug) where slug is not null;

alter table public.life_events
  add constraint events_anchor_fields check (
    (anchor = 'age'  and start_age is not null and start_on is null and end_on is null) or
    (anchor = 'date' and start_on  is not null and start_age is null and end_age is null)),
  add constraint events_period_order check (
    (end_age is null or end_age >= start_age) and (end_on is null or end_on >= start_on)),
  add constraint events_age_bounds check (age_min >= 0 and age_max >= age_min and age_max <= 130),
  add constraint events_type_kind check (
    (event_type <> 'memory' or kind = 'past') and (event_type <> 'wish' or kind = 'plan')),
  add constraint events_title_len check (char_length(title) between 1 and 80),
  add constraint events_summary_len check (summary is null or char_length(summary) <= 2000);

-- 인덱스: 같은 나이 탐색, 사람별 타임라인, 공개 목록
create index events_age_range   on public.life_events using gist (numrange(age_min, age_max, '[]'))
  where deleted_at is null;
create index events_person_age  on public.life_events (person_id, age_min) where deleted_at is null;
create index events_public_type on public.life_events (event_type, age_min)
  where visibility = 'public' and review_status = 'verified' and deleted_at is null;
create index event_terms_term   on public.event_terms (term_id, event_id);
create index people_public_kind on public.people (kind, display_name)
  where visibility = 'public' and review_status = 'verified' and deleted_at is null;
create index claims_subject     on public.claims (subject_type, subject_id);
create index claims_review      on public.claims (review_status) where review_status in ('ai_extracted','in_review','disputed');
create index event_embeddings_hnsw on public.event_embeddings using hnsw (embedding vector_cosine_ops);
```

- **"지난 사건은 미래일 수 없다" 검사는 CHECK가 아니라 insert 트리거로 한다.** CHECK에 `current_date`를 쓰면 (1) Supabase 세션 시간대가 UTC라서 한국 시간 오전 9시 전의 "오늘" 기록이 거부되고, (2) 시간이 지나면 결과가 바뀌는 조건이라 덤프·복원이 깨질 수 있다. 트리거는 `(now() at time zone 'Asia/Seoul')::date`(또는 사용자 시간대)로 판단하고, `anchor='age'`면 현재 나이와 비교한다.
- enum 성격의 열은 처음에는 `text + check`로 두고, 값이 굳으면 enum이나 참조 테이블로 바꾼다.

---

## 9. 로컬 데이터 이관 (v1 → v2 → 서버)

1. **먼저 (Phase 1):** version이 맞지 않거나 파싱에 실패해도 데이터를 지우지 않는다. 원본을 `lifeclock:v1:backup`에 보존한다.
2. **v2 로컬 스키마 (Phase 2):** `localStorage['lifeclock:v2']`에 Person(self)과 LifeEvent 형태로 저장한다. 변환 규칙은 **근사 없이 그대로** 옮기는 것이다.
   - `anchor='age'`, `start_age = age`, `age_min = age_max = age`
   - `kind`: `past → past` (`event_type='memory'`), `future → plan` (`event_type='wish'`)
   - `text → title`, `createdAt → recorded_at`, `id` 유지
   - `birthDate → people.birth_on` (`precision='day'`), `lifeSpan → life_span_pref`
3. **첫 로그인 (Phase 3):** 로컬 v2 데이터가 있으면 "이 기기의 기록을 계정으로 옮길까요?"를 묻고, Edge Function `import-local`이 한 트랜잭션으로 넣는다. 같은 `id`가 있으면 건너뛴다 (다시 실행해도 안전).
4. 변환 함수는 순수 함수로 만들고, v1 실제 샘플로 테스트한다. 변환 전후 시계의 점 위치가 같아야 한다.

---

## 10. 삭제, 내보내기, 복구

| 작업 | 정책 |
| --- | --- |
| 사건 삭제 | `deleted_at` 설정 (soft delete). 30일 뒤 예약 작업이 hard delete와 미디어·임베딩 삭제를 한다 |
| 사건 복구 | 30일 안에는 "최근 삭제"에서 되돌린다 |
| 계정 삭제 | 즉시 로그인 차단 + 모든 개인 데이터 soft delete. 30일 뒤 hard delete(Storage, 임베딩, 동의 기록 포함). 공개 인물 편집 이력의 `author_profile_id`는 null로 바꾼다 |
| AI 동의 철회 | `user_embeddings` 즉시 삭제, 추천 캐시 무효화 |
| 내보내기 | 본인 Person·사건·신호·반응을 JSON으로 내보낸다. 로컬 모드도 같은 형식 |
| 인물 정정 요청 | 해당 사건·claim을 `disputed`로 바꾸고 공개 화면에서 숨긴 뒤 편집자가 처리한다 |

---

## 11. 미디어 (Storage)

- 버킷 `event-media`는 **private**. 경로는 `{owner_profile_id}/{event_id}/{uuid}.{ext}`. 첫 경로 조각이 `auth.uid()`와 같을 때만 업로드·삭제할 수 있다.
- 업로드: 이미지(jpeg/png/webp)만, 5MB 이하. 서버에서 EXIF(위치 정보)를 제거한다.
- 인물 이미지는 라이선스를 `event_media.license`와 출처 claim에 남긴다. 라이선스를 확인할 수 없으면 쓰지 않는다.

---

## 12. 법·개인정보 (출시 전 필수)

| 항목 | 정책 |
| --- | --- |
| 만 14세 미만 | 계정을 만들 때 생년월일로 판별한다. 법정대리인 동의 절차가 준비될 때까지 14세 미만은 계정 기능을 막고 로컬 모드만 허용한다 |
| 저장 위치 | Supabase 리전은 서울(`ap-northeast-2`). 외부 LLM·임베딩 API로 보내는 것은 처리 위탁·국외 이전으로 처리방침에 적는다 |
| 사용자 데이터 AI 활용 | 명시적 동의(`ai_consents`)가 있을 때만 쓴다. 모델 학습에 쓰지 않는 API 조건을 계약으로 확인한다 |
| 저작권 | 원문은 기본적으로 저장하지 않는다(`retention='reference_only'`). 화면에는 요약과 출처 링크, 짧은 인용만 쓴다 |
| 살아 있는 인물 | 초상권·명예훼손 위험. 정정·삭제 요청 창구, 본인 인증 후 직접 관리(claim), 검증되지 않은 사실은 공개하지 않는다 |
| 민감 정보 | 건강, 종교, 정치 성향, 성적 지향, 범죄 이력은 AI가 자동으로 추출하지 않는다. 필요하면 편집자가 공개 출처를 근거로 직접 입력하고 따로 검토한다 |
| 로그 | 생년월일, 기록 본문, 사용자 신호를 로그·분석 이벤트에 남기지 않는다 |

---

## 13. 백업과 환경

- **환경:** local(Supabase CLI) / staging / production은 각각 다른 프로젝트다. staging에는 실제 사용자 데이터를 복사하지 않는다. 인물 데이터의 검토와 공개는 production 안에서 `review_status`로 한다(4.5절). staging은 수집 파이프라인과 프롬프트를 시험하고 품질을 재는 곳이며, staging 데이터를 production으로 옮기지 않는다.
- **백업:** production은 일일 백업 + PITR(유료 플랜 전환 시점에 결정). 분기마다 staging에서 복구 리허설을 한다. 인물 지식 데이터(`people`, `life_events`, `claims`, `taxonomy_terms`)는 별도로 정기 덤프해 두어 서비스 데이터와 독립적으로 복원할 수 있게 한다.
- **마이그레이션 순서:** 로컬 `supabase db reset` → PR 리뷰(사람) → staging → production. 되돌릴 수 없는 변경은 "추가 → 이관 → 제거" 세 번의 배포로 나눈다.
