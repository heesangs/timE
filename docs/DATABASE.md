# DATABASE — 데이터 모델과 접근 권한

> 상태: **초안 (검토 대기)** · 작성일 2026-12-06 · 개정 2026-12-06 (같은 나이 탐색, AI 데이터 구조, 권한 모델 재설계)
> 아직 DB는 없다. 이 문서는 Phase 2(로컬 스키마 v2)와 트랙 B·Phase 3(Supabase)의 설계 기준이다.
> 이 문서의 SQL은 설계 예시이며 실제 DB에서 실행해 검증하지 않았다. 실제 변경은 `supabase/migrations/`의 마이그레이션으로만 하고, 사람이 승인해야 한다 (`AGENTS.md` 5절). 권한 규칙은 B0 단계에서 pgTAP 정책 테스트로 검증한다.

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
| 이 내용은 믿을 수 있나? | 사실마다 **출처·근거·검토 상태**, 그리고 **승인된 버전만 공개** |

위인 데이터는 보여주기 위한 콘텐츠가 아니라, AI가 사용자의 인생을 이해하고 새로운 관점을 제시하기 위한 **지식 자산**이다. 그래서 "무엇을 보여주나"보다 **"출처가 있고 승인된 구조화된 사실"**을 저장하는 데 초점을 둔다.

---

## 1. 이전 데이터 (v1) [사실]

Phase 2 전까지 `localStorage['lifeclock:v1']`에 JSON 하나를 저장했다. 지금은 v2로 옮길 때 읽기만 한다 (`src/data/local/v1.ts`). 현재 형식(v2)은 9절 2항.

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

- 기록(Trace)은 **나이에 고정**된다. 생년월일을 바꿔도 점은 같은 나이에 남는다 (`src/shared/copy/copy.ts` `birthDateHint`: "남긴 기록은 그대로 있어요"). v2도 이 동작을 지킨다.
- `Trace.id`는 보통 UUID지만, 비보안 환경에서는 UUID가 아닌 문자열이다 (`src/shared/lib/id.ts` `newId()`). 서버 이관 때 처리한다 (9절).
- 계정과 인생의 주인공이 구분되지 않는다 (한 브라우저 = 한 사람).
- version이 다르거나 읽을 수 없으면 원본을 `lifeclock:v1:backup`에 보존한 뒤 첫 화면으로 간다 (ROADMAP 1-10 반영). 백업이 이미 있으면 덮어쓰지 않고, 백업 저장에 실패하면 원본을 지우지 않는다. "모든 기록 지우기"는 백업도 지운다. 백업을 되살리는 화면은 아직 없다.

---

## 2. 핵심 개념

| 개념 | 설명 |
| --- | --- |
| **Profile (계정)** | 로그인한 사람. Supabase `auth.users`와 1:1 |
| **서비스 역할** | 계정이 가진 운영 권한: `editor`, `reviewer`, `admin`. 한 계정이 여러 개를 가질 수 있다 (`profile_roles`) |
| **Person (인생의 주인공)** | 시계와 타임라인의 대상. 나 자신(self), 위인(public_figure), 크리에이터(creator) 모두 Person이다 |
| **Life Event (사건)** | Person의 인생 위의 점 또는 기간. 지난 일(past) 또는 계획·바람(plan) |
| **작업본과 공개 버전** | `life_events`/`people`의 현재 행은 수정 중인 **작업본**이다. 다른 사람에게 보이는 것은 승인 시점의 불변 스냅샷인 **공개 버전**(`*_versions`)뿐이다 |
| **Choice (선택)** | 사건 중 "고른 것"이 있는 경우의 세부: 선택지, 고른 것, 이유, 결과 |
| **Term (분류어)** | 가치관·고민·성향·주제를 표현하는 통제된 어휘 |
| **Source / Claim (출처 / 주장)** | 원천 자료와, 그 자료에서 뽑은 사실 하나하나. 검토 상태를 가진다 |
| **Reflection (관점 응답)** | 탐색 전후 느낌. 사건이 아니라 서비스 사용 경험이라 따로 둔다 |

**계정과 주인공을 분리하는 이유:** 한 계정이 자기 인생(self)을 갖고, 편집자는 위인 여러 명을 관리하며, 크리에이터는 나중에 자기 Person을 본인 인증 후 직접 관리(claim)할 수 있다. 같은 시계·타임라인·비교 코드로 모두를 다룬다.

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
- 계산 함수 `private.compute_age_range(...)`를 DB와 `src/domain/time/`에 **같은 규칙으로** 두고, 같은 테스트 사례로 검증한다. **[사실, B0-2]** 사례는 `src/domain/time/ageRange.cases.json`, DB 쪽 pgTAP 테스트는 `node scripts/gen-age-range-sql.mjs`가 만든다(`supabase/tests/age_range_cases.test.sql`). 둘이 다르면 Vitest가 실패한다.
- 공개 버전(`life_event_versions`)에도 시간 원본(`anchor`, 나이, 날짜와 정확도)을 스냅샷한다. 공개 생년월일이 바뀌었을 때 나이를 다시 계산하려면 필요하다.
- 작업본(`life_events`)의 나이 열은 insert·update 트리거가 계산한다. 클라이언트에게는 이 열의 쓰기 권한이 없다 (7.2절).
- **공개 버전의 나이:** `life_event_versions`의 `age_min`/`age_max`는 승인할 때 그 인물의 **공개 버전** 생년월일로 계산해 저장한다. 인물의 생년월일 공개 버전이 바뀌면 재계산 함수(`private.recompute_published_ages`, 서버만 실행)가 공개 버전들의 나이 열만 다시 계산한다. 내용 열은 바꾸지 않으며, 재계산 기록을 남긴다.

### 3.3 공개 조건 (모든 공개 읽기에 쓰는 하나의 정의)

다른 사람의 데이터는 아래 **6가지 조건을 모두 만족할 때만** 공개된다. 공개 읽기 함수, 검색, 추천, 집계, 지식 덤프가 모두 이 정의를 쓴다. SQL에서는 `private.is_public_event(event_id)` 하나로 묶어 재사용한다.

| | Person (부모) | 사건 |
| --- | --- | --- |
| 공개 여부 | `p.visibility = 'public'` | `e.visibility = 'public'` |
| 승인된 공개 버전 | `p.published_version_id is not null` | `e.published_version_id is not null` |
| 삭제 여부 | `p.deleted_at is null` | `e.deleted_at is null` |

공유받은 사람에게 보이는 범위(`shared`)는 Phase 3에서 별도 함수로 추가한다 (7.4절).

### 3.4 같은 나이 조회 (공개 함수)

```sql
-- 바늘이 멈춘 나이의 1세 구간. 반환 열이 고정된 함수로만 제공한다 (7.3절).
create function public.same_age_events(p_age numeric, p_limit int default 50)
returns table (event_id uuid, person_slug text, person_name text, title text,
               event_type text, age_min numeric, age_max numeric)
language sql stable security definer set search_path = '' as $$
  select e.id, p.slug, pv.display_name, v.title, v.event_type, v.age_min, v.age_max
  from public.life_events e
  join public.life_event_versions v on v.id = e.published_version_id
  join public.people p              on p.id = e.person_id
  join public.person_versions pv    on pv.id = p.published_version_id
  where p.kind <> 'self'
    -- 공개 조건 6개 (3.3절)
    and p.visibility = 'public' and p.published_version_id is not null and p.deleted_at is null
    and e.visibility = 'public' and e.published_version_id is not null and e.deleted_at is null
    and numrange(v.age_min, v.age_max, '[]') && numrange(p_age - 0.5, p_age + 0.5, '[)')
  order by (v.age_max - v.age_min) asc            -- 확실한 것부터
  limit least(p_limit, 100);
$$;
revoke all on function public.same_age_events(numeric, int) from public;
grant execute on function public.same_age_events(numeric, int) to anon, authenticated;
```

- 나이 범위 인덱스는 공개 버전 테이블에 둔다 (8절 `versions_age_range`). 조회 식과 인덱스 식이 같아야 인덱스를 탄다.
- **비교 축은 절대 나이다** (35세 대 35세). 기준 수명(80/100)이 다르면 시계의 같은 각도라도 나이가 다르므로 각도로 비교하지 않는다 (ADR-013). 시대 차이를 보정한 "상대 생애 단계" 비교는 후속 선택지다.
- **사망한 인물:** 공개 버전의 사망일로 사망 나이 범위를 계산해, 그 이후 나이에서는 "이미 생을 마친 나이"로 표시한다. 살아 있는 인물은 현재 나이 이후의 사건이 없다.
- **조회 시점:** 바늘을 돌리는 동안에는 조회하지 않고, 멈췄을 때(현재의 dwell 시점) 1세 구간으로 조회한다.

### 3.5 나이별 개수 (실시간 집계)

- 초기에는 **미리 만든 집계(materialized view)를 쓰지 않는다.** `public.same_age_counts(age)` 함수가 공개 조건(3.3절)을 만족하는 공개 버전을 그때그때 직접 센다. 나이 범위 인덱스가 있어서 초기 규모에서는 충분하다.
- 이유: materialized view는 원본 변경을 자동으로 반영하지 않는다. 이미 합산된 숫자에서는 철회된 사건만 빼낼 수 없으므로, 공개 철회 직후에도 그 사건이 개수에 남는다.
- 나중에 실시간 집계가 느려지면 **집계 버전** 방식으로 바꾼다.
  - 집계 테이블에 `aggregate_version`을 두고, 현재 유효한 버전 번호를 따로 기록한다.
  - 공개 상태가 바뀌는 트랜잭션 안에서 현재 버전을 **즉시 무효**로 표시한다.
  - 무효인 동안 함수는 실시간 집계로 응답하고, 새 버전이 만들어지면 그때부터 집계를 쓴다.
  - **무효인 집계는 절대 반환하지 않는다.**

### 3.6 원본 데이터와 파생 데이터

| 원본 (사람·AI가 입력) | 저장된 파생 (트리거·서버가 유지) | 계산만 (저장 안 함) |
| --- | --- | --- |
| `people` 작업본: 생년월일·사망일과 정확도 | `person_versions`(승인 스냅샷), 사망 나이 범위 | 현재 나이, 남은 시간 |
| `life_events` 작업본: `anchor`, 나이 또는 날짜, 내용 | `life_events.age_min/max`, `life_event_versions`(승인 스냅샷과 그 나이 범위) | 시계 각도, 점 배치·겹침 |
| `claims`, `event_terms`, `event_choices` | 임베딩(공개 버전 단위) | 추천 점수, 유사도, 나이별 개수 |
| `profiles.life_span_pref` | — | 각도·분 변환 |

---

## 4. AI 데이터 구조화를 위한 모델

자료 수집 → AI 구조화 → 인생 DB → AI 검색·비교 → 맞춤 추천의 흐름에서, DB가 담아야 하는 것을 정리한다. 파이프라인 구조는 `docs/ARCHITECTURE.md` 3.9절.

### 4.1 사건 유형 (`event_type`)

> 각 유형의 정의, 겹칠 때의 우선순위, 날짜 정확도를 적는 규칙은 `docs/TAXONOMY.md`(B1, 승인 2026-12-19)를 따른다.

`milestone`(출생·졸업·결혼 등 이정표) · `choice`(중요한 선택) · `challenge`(도전) · `failure`(실패·좌절) · `turning_point`(전환점) · `achievement`(성취) · `loss`(상실) · `period`(기간 경험) · `memory`(사용자 기억, v1 past) · `wish`(사용자 바람, v1 future)

- 고정 어휘이고 `taxonomy_version`으로 버전을 관리한다. 값을 추가할 수는 있지만, 지우려면 이관이 필요하다.
- `kind`는 "이미 일어났나(past) / 앞으로의 계획·바람인가(plan)"만 나타내고, `event_type`은 사건의 성격이다. `memory`는 `kind='past'`에서만, `wish`는 `kind='plan'`에서만 쓴다(CHECK). 나머지 유형은 둘 다 쓸 수 있다 (예: plan + choice = "앞으로 내릴 선택").

### 4.2 선택 (`event_choices`)

| 열 | 설명 |
| --- | --- |
| `event_id` | 대상 사건 (event_type = choice 또는 turning_point) |
| `options` | `jsonb` 배열: `[{label, chosen: bool}]` |
| `rationale` | 그렇게 고른 이유 (근거 claim 필요) |
| `outcome` | 알려진 결과 (선택) |

공개 버전을 만들 때 선택 정보도 `life_event_versions.choice_snapshot`에 함께 고정한다.

**[사실, B2-1]** `supabase/migrations/20261207140100_taxonomy_choices.sql`.
- `options` CHECK: `{label: 문자열, chosen: 불리언}` 1~10개다. `rationale`·`outcome`은 1000자 이하다.
- self가 아닌 Person의 `choice`·`turning_point` 사건에만 단다. self는 `42501`, 다른 유형은 `22023`으로 막는다. 사용자 기록에 선택을 다는 일은 D8 뒤로 미룬다.
- 사건을 고칠 수 있는 사람(소유자, 또는 self가 아닌 Person의 editor)이 직접 읽고 넣고 고친다(7.2절). 지우기 권한은 없다.
- 선택이 바뀌면 사건을 `in_review`로 되돌리고 마지막 편집자를 기록한다. 단 `ai_extracted`는 그대로 둔다.
- `review_approve`는 사건 유형이 `choice`·`turning_point`일 때만 선택을 고정한다.

### 4.3 가치관·고민·성향·주제 (`taxonomy_terms`)

- `facet`: `value`(가치관) · `concern`(고민) · `trait`(성향) · `theme`(경험 주제) · `interest`(관심사)
- v1 목록과 연결 규칙(사건당 최대 3개, 인물 분류어는 근거 사건 2개 이상)은 `docs/TAXONOMY.md`, 시드 원본은 `ingestion/taxonomy/v1.json`이다.
- 계층 구조(`parent_id`)와 버전을 가진 **통제 어휘**다. 자유 태그는 AI 매칭을 흩뜨리므로 쓰지 않는다. 새 어휘는 reviewer가 승인해서 추가한다.
- 연결: `event_terms(event_id, term_id, weight, claim_id)`, `person_terms(person_id, term_id, weight, claim_id)`. 인물의 가치관은 반드시 근거 사건이나 근거 claim에 연결한다. 공개 버전에는 승인 시점의 연결을 `terms_snapshot`으로 고정한다.
- **[사실, B2-1]** 테이블은 `20261207140100_taxonomy_choices.sql`, v1 어휘 70개는 `20261219120000_taxonomy_seed_v1.sql`이 넣는다.
  - `event_terms`는 사건당 3개까지다(트리거, `23514`). 근거 claim은 같은 사건의 것이어야 한다.
  - `person_terms`의 근거는 그 인물이나 그 인물 사건의 claim이어야 한다. "근거 사건 2개 이상" 규칙은 검토 체크리스트로 확인한다.
  - 둘 다 self에는 달 수 없고, 클라이언트 권한이 없다(워커 insert, 편집자 도구).
  - 연결이 바뀌면 부모를 `in_review`로 되돌린다(`ai_extracted`는 그대로).
  - 스냅샷 모양은 `[{facet, slug, label, weight}]`이다. `person_versions`에도 `claim_ids`·`terms_snapshot`이 있다.

### 4.4 출처와 주장 (`source_documents`, `claims`)

- `source_documents`: 원천 자료 하나 (전기, 인터뷰, 공식 프로필, 역사 자료, 크리에이터 콘텐츠).
  - 열: `source_type`, `title`, `url`, `author`, `published_on`, `license`, `retention`(`reference_only` | `excerpt` | `licensed_full`), `fetched_at`
  - **저작권 원칙:** 기본값은 `reference_only`다. 원문 전체는 라이선스가 확인된 경우(`licensed_full`)만 저장한다. 보통은 위치 정보와 짧은 인용(300자 이하), 임베딩만 남긴다.
- `claims`: 자료에서 뽑은 **사실 하나**.
  - 열: `subject_type`(person/event/choice/term_link), `subject_id`, `field`, `value jsonb`, `source_document_id`, `locator`(쪽·타임코드·문단), `excerpt`, `extracted_by`(`ai` | `human`), `extraction_run_id`, `confidence`, `status`, `reviewed_by`, `reviewed_at`
  - 서로 다른 자료가 다른 말을 하면 claim이 여러 개 생기고, reviewer가 하나를 채택한다(`status='verified'`, 나머지는 `superseded`).
- `extraction_runs`: `model`, `prompt_version`, `source_document_id`, `status`, `cost`, `stats jsonb`, `started_at`. 같은 자료를 다른 모델·프롬프트로 다시 추출해 비교할 수 있게 한다.
- **[사실, B2-1]** `supabase/migrations/20261207140000_sources_claims.sql`. 위 설계와 다른 점은 다음과 같다.
  - **claim 대상:** 다형 `subject_type/subject_id` 대신 `person_id`·`event_id` 중 정확히 하나를 FK로 둔다(무결성, cascade). 선택·분류어의 근거도 사건 claim이고 `field`로 구분한다(`choice.options`, `choice.rationale`, `term` 등).
  - **claim은 바꿀 수 없다:** 공개 버전이 claim id로 근거를 가리키므로, 만든 뒤에는 내용 열을 바꿀 수 없다(`55000`). 상태·검토 열만 바뀐다. 고칠 일이 있으면 새 claim을 만들고 이전 것을 `superseded`로 둔다.
  - **출처 종류(`source_type`):** 1차 자료 `autobiography`·`letter`·`interview`·`speech`·`official_record`·`official_profile`·`creator_content`, 2차 자료 `biography`·`article`·`research`, 위키류 `reference`, 그 밖 `other` (작성 가이드 1.5절).
  - **값 제한:** 인용은 1~300자다. URL은 http(s)만 쓴다. AI claim에는 `extraction_run_id`가 있어야 한다. 원문 열은 두지 않는다.
  - **`extraction_runs`:** `taxonomy_version`과 `cost_usd`가 있다. 워커가 읽지 않고도 쓰도록 실행이 끝난 뒤 한 번만 넣는다(`finished_at` 필수).
  - **`source_documents.content_hash`:** unique다. 같은 자료를 다시 처리하지 않기 위해서다.
  - **승인할 때:** `review_approve`가 그때 `status='verified'`인 claim만 버전의 `claim_ids`에 고정한다.
- **[사실, B2-3]** `supabase/migrations/20261207150000_claim_review.sql`.
  - **`claims.field`:** 정해진 값만 쓴다(`display_name`, `birth`, `death`, `time`, `title`, `summary`, `event_type`, `choice.options`, `choice.rationale`, `choice.outcome`, `term`, `other`).
  - **근거 채택:** reviewer가 `review_claim(claim, decision, reason)`으로 한다. 결정은 `verified`·`superseded`·`rejected`이고, `rejected`에는 사유가 필요하다. 채택한 사람과 시각이 남는다. 수집 워커는 실행할 수 없다.
  - **편집자 입력:** editor가 출처(`add_source_document`), 근거(`add_claim`, `human`·`proposed`), 분류어 연결 전체(`set_event_terms`, `set_person_terms`)를 넣는다.
    - 근거를 더하면 대상은 다시 검토로 간다(`ai_extracted`는 그대로).
    - self 대상은 "없음"(`P0002`)으로 답한다.
  - **승인에 필요한 근거 (`private.missing_evidence`, 정답셋 규칙과 같음):**
    - 사건: `time`, 그리고 선택에 이유·결과가 있으면 `choice.rationale`·`choice.outcome`
    - 인물: 생년월일이 있으면 `birth`, 사망일이 있으면 `death`
    - 빠지면 `55000`으로 거부하고, 빠진 field를 메시지에 적는다.
- **공개 범위:** 이 세 테이블은 `anon`·`authenticated`에게 SELECT 권한이 없다(7.2절). 화면에 보여줄 출처는 **`security definer` 함수 `public.event_sources(event_id)`**로만 내보낸다. 이 함수는:
  - 사건이 공개 조건(3.3절)을 만족할 때만 결과를 돌려준다.
  - 공개 버전을 승인할 때 채택된 claim(`life_event_versions.claim_ids`)의 출처 제목·URL·종류와 짧은 인용만 반환한다.
  - 신뢰도, 모델, 프롬프트, 원문 위치 같은 내부 정보는 반환하지 않는다.
  - (뷰를 `security_invoker`로 만들면 호출자에게 원본 테이블 권한이 없어 출처를 못 읽고, definer 뷰는 Supabase에서 RLS 우회 경고 대상이라 함수로 한다.)

### 4.5 검토 상태와 공개 버전

**작업본의 검토 상태**(`draft_status`)와 **지금 공개 중인 버전**(`published_version_id`)을 분리한다 (ADR-011).

```
작업본 draft_status:  draft ─▶ ai_extracted ─▶ in_review ─▶ verified
                                    │              │
                                    └────▶ rejected ◀┘
공개:   review_approve()가 작업본을 불변 스냅샷(*_versions)으로 저장하고 published_version_id를 그 버전으로 바꾼다
숨김:   공개 철회 · 삭제 · 정정 요청(disputed) → published_version_id = null (이전 승인본도 즉시 숨김)
```

- **내용을 고치면** 트리거가 `draft_status='in_review'`로 되돌린다. 하지만 `published_version_id`는 그대로라서, 검토가 끝날 때까지 **이전 승인본이 계속 공개**된다. 승인되면 새 버전으로 바뀐다.
- **공개 철회, 삭제, 정정 요청**이 들어오면 `published_version_id`를 null로 만든다. 그래서 이전 승인본도 즉시 사라진다. 정정 요청은 작업본을 `disputed`로 표시하고, 다시 승인되어야 공개된다.
- 감사 이력에서 "마지막 verified"를 찾는 방식은 쓰지 않는다. 공개 여부는 언제나 `published_version_id` 하나로 판단한다.
- **수집 파이프라인**(`ingestion_writer`)이 넣은 행은 `draft_status='ai_extracted'`, `published_version_id=null`로 시작한다. 파이프라인은 승인 함수를 실행할 권한이 없다.
- **검토는 production DB 안에서 한다.** 공개 함수는 공개 버전만 읽으므로 검토 전 데이터는 밖으로 나가지 않는다. staging은 파이프라인·프롬프트를 시험하고 품질을 재는 용도이며, staging 데이터를 production으로 옮기지 않는다.
- **[사실, B2-3 B] 검토 대기열과 위험도:** `review_queue`가 검토를 기다리는 공개 인물·사건을 **초록 먼저, 오래된 순**으로 돌려준다(위험이 낮은 것부터 공개). 위험도(`private.review_risk`)는 이유가 하나라도 있으면 빨강이다: 살아 있는 인물(`living`), 민감 사건(`sensitive`), 정정 요청 중(`disputed`), 선택의 이유·결과(`interpretation`), 처리 안 된 도우미 표시(`open_flags`), 평가 표현(`evaluative_wording`). 빨강은 사람이 하나씩 보고, 초록은 표본을 통과시킨 뒤 `review_approve_green`으로 한꺼번에 승인한다(7.3절). 일괄 승인도 사건마다 `review_approve`를 부르므로 D12·근거 필수 검사가 그대로 걸린다.
- **[사실, B2-3 B] AI 검토 도우미:** 도우미는 `review_flags`에 표시만 넣는다(인용을 원문에서 못 찾음, 나이 불일치, 평가 표현, 민감 정보). 워커(`ingestion_writer`)는 insert만 할 수 있고 `produced_by='ai'`로 고정된다. 표시는 reviewer가 `resolve_review_flag`로 처리(`fixed`·`dismissed`)한다. 승인·근거 채택은 사람만 한다 (ADR-019).
- **[사실, B2-3 B] 추출 상한:** 검토 대기 중(`ai_extracted`·`in_review`)이고 지워지지 않은 공개 인물 사건이 상한(`private.review_settings.extraction_cap`, 처음 100) 이상이면 워커는 `people`·`life_events`에 새 행을 넣을 수 없다(`55000`). 워커는 실행 전에 `ingestion_capacity()`로 확인한다. 사람(editor)이 쓰는 것은 막지 않는다. 상한은 admin이 `admin_set_extraction_cap`으로 바꾼다.
- **사용자 본인 기록(self)**은 검토 대상이 아니다. 저장할 때마다 트리거가 새 버전을 만들고 `published_version_id`를 자동으로 옮긴다. 이렇게 하면 공개 조건(3.3절)을 self와 인물 모두에 똑같이 적용할 수 있다. self의 기본 `visibility`는 `private`다.

### 4.6 검색용 임베딩 (`pgvector`)

- `event_embeddings(version_id, model, dims, embedding vector(N), content_hash, created_at)`: **공개 버전 단위**로 만든다. 제목·요약·선택·이유를 합쳐 만든다.
- 검색 함수는 `version_id = e.published_version_id`이고 공개 조건(3.3절)을 만족하는 행만 후보로 쓴다. 그래서 내용이 바뀌거나 공개가 철회되면, 예전 버전의 임베딩은 **검색에서 자동으로 빠진다.** 남은 임베딩은 정리 작업이 지운다.
- 검색은 **구조 필터 + 의미 검색** 하이브리드다: 나이 범위·사건 유형·분류어로 후보를 좁히고, 그 안에서 벡터 유사도로 순위를 매긴다 (ADR-012). 인덱스는 HNSW.
- **접근:** `anon`·`authenticated`에게 SELECT 권한이 없다. 검색용 `security definer` 함수와 서버만 읽는다. 사용자 본인 기록의 임베딩은 `user_embeddings`에 따로 둔다.

### 4.7 사용자 쪽 데이터 (비공개)

| 테이블 | 내용 |
| --- | --- |
| `user_signals` | 관심사·고민·가치관·계획. `facet`, `term_id`(있으면), `text`, `at_age`(고민한 나이), `created_at` |
| `user_embeddings` | 사용자 신호와 기록에서 만든 임베딩. 클라이언트는 읽을 수 없고, 서버만 계산·비교 |
| `ai_consents` | `profile_id`, `scope`(matching / external_llm), `granted_at`, `revoked_at` |

- 사용자 데이터를 AI 분석에 쓰려면 `ai_consents`에 동의가 있어야 한다. 동의를 철회하면 `user_embeddings`를 지우고 추천 캐시를 무효화한다.
- 초기에는 **사용자 ↔ 공개 인물** 비교만 한다. 사용자끼리의 유사도는 계산하거나 노출하지 않는다 (커뮤니티 단계에서 별도 동의를 받은 뒤).
- 지금 사용자 기록은 20자 한 줄이라 매칭 신호가 약하다. 더 받을지는 제품 결정이다 (ROADMAP 9절 D8).

### 4.8 추천 결과와 캐시

- 추천 결과는 **사건·인물 ID 목록**으로 캐시한다(사용자별, 근거 포함). 숫자를 합산한 형태로 캐시하지 않는다.
- **반환 직전에 공개 조건(3.3절)으로 다시 거른다.** 그래서 캐시를 만든 뒤 철회된 사건은 다음 응답에서 바로 빠진다.
- 공개 상태가 바뀌면 그 사건이 들어 있는 추천 캐시를 무효화한다. 이것은 성능을 위한 정리이고, 정확성은 반환 시점의 재확인이 보장한다.

---

## 5. ERD

```mermaid
erDiagram
    profiles ||--o{ profile_roles : has
    profiles ||--o| people : "owns (self)"
    profiles ||--o{ ai_consents : grants
    profiles ||--o{ user_signals : records
    profiles ||--o{ user_embeddings : "owns (server-only)"
    profiles ||--o{ reflections : records
    people ||--o{ person_versions : "approved as"
    people ||--o{ life_events : has
    people ||--o{ person_terms : "described by"
    life_events ||--o{ life_event_versions : "approved as"
    life_event_versions ||--o{ event_embeddings : "indexed as"
    life_events ||--o| event_choices : "may have"
    life_events ||--o{ event_terms : "tagged"
    life_events ||--o{ event_media : has
    life_events ||--o{ audit_log : "audited by"
    taxonomy_terms ||--o{ event_terms : ""
    taxonomy_terms ||--o{ person_terms : ""
    taxonomy_terms ||--o{ user_signals : ""
    source_documents ||--o{ claims : "evidence for"
    extraction_runs ||--o{ claims : produced
    source_documents ||--o{ extraction_runs : "processed by"
    people ||--o{ shares : "shared via"
    profiles ||--o{ shares : grants

    profiles {
        uuid id PK "= auth.users.id"
        text display_name
        smallint life_span_pref "80 | 100"
        boolean show_birth_year "공개 시계에서 출생 연도 표시, 기본 false"
        timestamptz deleted_at
    }
    profile_roles {
        uuid profile_id FK
        text role "editor | reviewer | admin"
        uuid granted_by FK
        timestamptz granted_at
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
        text visibility "private | shared | public"
        text draft_status
        uuid published_version_id FK
        timestamptz deleted_at
    }
    person_versions {
        uuid id PK
        uuid person_id FK
        int version_no
        text display_name
        date birth_on
        text birth_precision
        date death_on
        text death_precision
        uuid approved_by FK
        timestamptz approved_at
    }
    life_events {
        uuid id PK
        uuid person_id FK
        uuid author_profile_id FK
        text legacy_id "v1 Trace id"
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
        text visibility "private | shared | public"
        text draft_status
        uuid published_version_id FK
        timestamptz recorded_at
        timestamptz deleted_at
    }
    life_event_versions {
        uuid id PK
        uuid event_id FK
        int version_no
        text kind
        text event_type
        text anchor "재계산용 시간 원본"
        numeric start_age
        numeric end_age
        date start_on
        text start_precision
        date end_on
        text end_precision
        text title
        text summary
        numeric age_min
        numeric age_max
        jsonb choice_snapshot
        jsonb terms_snapshot
        uuid_array claim_ids
        uuid approved_by FK
        timestamptz approved_at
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
        text title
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
        text status
    }
    extraction_runs {
        uuid id PK
        uuid source_document_id FK
        text model
        text prompt_version
        text status
    }
    event_embeddings {
        uuid version_id FK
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
    user_embeddings {
        uuid profile_id FK
        text model
        vector embedding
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
    audit_log {
        bigint id PK
        text action
        text target_table
        uuid target_id
        uuid actor_profile_id FK
        text actor_db_role
        jsonb detail
        timestamptz at
    }
```

- `profiles`에는 역할 열이 없다. 역할은 `profile_roles`에만 있다.
- `audit_log`는 특권 함수(승인, 역할 부여, 삭제·복구, 정정, 재계산)와 작업본 변경을 기록한다. 서버와 admin만 읽는다.
- `shares`와 공유 관련 함수는 Phase 3에서 추가한다.

---

## 6. 역할과 권한

### 6.1 서비스 역할과 DB 실행 역할은 다른 개념이다

| 구분 | 이름 | 의미 |
| --- | --- | --- |
| **서비스 역할** (`profile_roles`) | `editor`, `reviewer`, `admin` | 로그인한 사람이 서비스 안에서 가진 운영 권한. 한 사람이 여러 개를 가질 수 있다 |
| **DB 실행 역할** (PostgreSQL) | `anon`, `authenticated` | Supabase API로 들어온 요청. 로그인하지 않았으면 anon, 했으면 authenticated |
| | `service_role` | Edge Function이 쓰는 서버 역할. RLS를 우회하므로 사용처를 최소화한다 |
| | `ingestion_writer` | 수집 워커 전용 DB 역할. 인물 데이터 테이블의 정해진 열에만 insert할 수 있다 |

편집자·검토자도 DB에서는 그냥 `authenticated`다. 그래서 특권 함수는 **함수 안에서** `private.has_role(auth.uid(), 'reviewer')`처럼 로그인한 사용자의 서비스 역할을 확인한다. DB 역할만 보고 판단하지 않는다.

### 6.2 권한표

| 할 수 있는 일 | user | editor | reviewer | admin | ingestion_writer |
| --- | --- | --- | --- | --- | --- |
| 내 self Person·기록 읽기/쓰기, 휴지통·복구 | ✅ | ✅ | ✅ | ✅ | ❌ |
| 다른 사용자의 self 데이터 읽기/쓰기 | ❌ | ❌ | ❌ | ❌ | ❌ |
| 공개 인물 작업본 만들기·고치기 (`kind <> 'self'`) | ❌ | ✅ | ❌ | ❌ | insert만 (`ai_extracted`) |
| 소유한 크리에이터 Person 작업본 고치기 | 소유자만 | ✅ | ❌ | ❌ | ❌ |
| 검토 승인·반려, 정정 요청 처리 (`review_*`) | ❌ | ❌ | ✅ | ❌ | ❌ |
| 공개 철회 (`unpublish`) | 자기 self만 | ❌ | ✅ | ✅ | ❌ |
| 분류 어휘 추가 | ❌ | 제안만 | ✅ | ❌ | ❌ |
| 역할 부여·회수, 크리에이터 소유 연결 | ❌ | ❌ | ❌ | ✅ | ❌ |
| 공개 데이터 읽기 (공개 함수) | ✅ (anon 포함) | ✅ | ✅ | ✅ | ❌ |
| `claims`·출처 원본 읽기 | ❌ | ✅ | ✅ | ❌ | insert만 |

- admin도 다른 사용자의 개인 기록을 읽지 않는다. 고객지원 때문에 접근이 필요해지면, 사용자 동의와 감사 기록이 남는 별도 절차를 만든다(지금은 없음).
- **자기 승인 (D12, ADR-017) [사실, B0-3]:** 1인 운영 초기에는 같은 사람이 editor와 reviewer를 함께 가질 수 있다. 승인자가 작성자(`author_profile_id`)나 마지막 편집자(`last_editor_profile_id`)와 같으면 자기 승인이다. `review_approve`는 다음처럼 판단한다.
  - **살아 있는 인물**과 그 사건, **민감 사건**(`sensitive = true`)은 자기 승인을 거부한다.
  - 그 밖에는 자기 승인을 허용하고, 감사 기록 `detail.self_approval = true`로 남긴다.
  - **살아 있는 인물 판정** (`private.is_living`): 사망일이 없고, 출생일을 모르거나 출생 구간의 끝(정확도 반영)이 서울 날짜로 120년 안이면 살아 있다고 본다.
  - **[사실, B2-3] 참여자 기준:** `people`·`life_events.contributor_ids`에 직전 승인 이후 마지막 편집자로 기록된 모든 사람이 쌓인다(트리거 `*_track_contributors`). 승인되면 비운다. 승인자가 작성자나 참여자 중 하나이면 자기 승인이다.
  - **[사실, B2-3] 정정 요청:** `mark_disputed`가 `disputed_at`을 남기고, 다시 승인될 때 지운다. 이 표시가 있으면 작성자, 참여자, 직전 공개 버전의 승인자는 다시 승인할 수 없다(`42501`). 그래서 1인 운영 중에는 정정 요청이 걸린 항목이 숨겨진 채로 남는다.

### 6.3 공개 범위

- `visibility`는 `private | shared | public`. `people`과 `life_events`의 기본값은 `private`다 (ADR-006).
- 다른 사람에게 보이려면 공개 조건 6개(3.3절)를 모두 만족해야 한다. 그래서 실제 범위는 Person과 사건 중 **더 좁은 쪽**을 따른다.
- **공개된 self 시계가 내보내는 정보:** 표시 이름, 현재 나이(**정수**, 계산값), 출생 연도(사용자가 `show_birth_year`를 켰을 때만), 공개 버전의 사건. **생년월일 전체, `owner_profile_id`, 작업본은 내보내지 않는다.** 위인·크리에이터는 공개 버전의 생년월일·사망일을 정확도와 함께 내보낸다.

---

## 7. 접근 제어 (GRANT · RLS · 함수 · 트리거)

원칙: **클라이언트는 자기 데이터만 직접 읽고 쓴다. 다른 사람의 데이터는 반환 열이 고정된 함수로만 읽는다. 특권 작업은 역할을 확인하는 함수로만 한다.**

### 7.1 기본 권한 정리 (마이그레이션 첫 단계)

```sql
-- Supabase는 public 스키마에 기본 권한을 넓게 준다. 먼저 모두 회수한다.
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- 내부 함수·테이블은 API에 노출되지 않는 스키마에 둔다
create schema private;
revoke all on schema private from public, anon, authenticated;
```

- 이후 필요한 권한만 **명시적으로** GRANT한다. 새 테이블·함수가 생겨도 자동으로 열리지 않는다.
- 모든 `security definer` 함수는 `set search_path = ''`로 고정하고, 테이블과 함수 이름에 스키마를 붙인다.

### 7.2 직접 접근: 본인 소유 행만 (열 단위 GRANT + RLS)

```sql
-- 읽기: 본인 행만. 다른 사람의 공개 데이터는 7.3절 함수로만 읽는다.
grant select on public.people, public.life_events, public.event_choices to authenticated;

-- 쓰기: 바꿔도 되는 열만. 아래에 없는 열(kind, owner_profile_id, author_profile_id,
-- draft_status, published_version_id, age_min, age_max, deleted_at, legacy_id)은
-- 클라이언트가 직접 바꿀 수 없다.
grant insert (person_id, kind, event_type, anchor, start_age, end_age, start_on, start_precision,
              end_on, end_precision, title, summary, visibility)
  on public.life_events to authenticated;
grant update (kind, event_type, anchor, start_age, end_age, start_on, start_precision,
              end_on, end_precision, title, summary, visibility)
  on public.life_events to authenticated;
grant update (display_name, birth_on, birth_precision, visibility) on public.people to authenticated;
grant update (display_name, life_span_pref, show_birth_year) on public.profiles to authenticated;
-- DELETE 권한은 주지 않는다. 삭제·복구는 7.3절 함수로만.
-- profiles insert 권한도 주지 않는다. 프로필은 auth.users 트리거가 만든다 (역할 지정 불가).

alter table public.people      enable row level security;
alter table public.life_events enable row level security;

-- 행 범위: 소유자, 또는 (공개 인물이고 editor)
create function private.can_edit_person(p_person uuid) returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.people p
    where p.id = p_person and (
      p.owner_profile_id = auth.uid()
      or (p.kind <> 'self' and private.has_role(auth.uid(), 'editor'))));
$$;
-- (헬퍼 private.has_role(uid, role)은 profile_roles를 조회하는 security definer 함수)

create policy people_rw on public.people for select using (private.can_edit_person(id));
create policy people_upd on public.people for update
  using (private.can_edit_person(id)) with check (private.can_edit_person(id));

create policy events_sel on public.life_events for select using (private.can_edit_person(person_id));
create policy events_ins on public.life_events for insert with check (private.can_edit_person(person_id));
create policy events_upd on public.life_events for update
  using (private.can_edit_person(person_id)) with check (private.can_edit_person(person_id));
```

**[사실, B0-3]** `supabase/migrations/20261207130100_client_access.sql`. 위 예시와의 차이는 다음과 같다.
- `life_events` insert·update 열에 `sensitive`(민감 사건 표시)가 더 있다.
- `profiles`는 본인 행만 select·update한다(`profiles_select_own`, `profiles_update_own`).
- 정책 이름: `people_select_editable`, `people_update_editable`, `events_select_editable`, `events_insert_editable`, `events_update_editable`. 모두 `to authenticated`이고, anon 대상 정책은 없다.
- `event_choices`(B2-1): `private.can_edit_event`(사건을 고칠 수 있고 self가 아님)로 select·insert·update한다. insert 열은 `event_id, options, rationale, outcome`, update 열은 `options, rationale, outcome`이다. 정책 이름은 `event_choices_select_editable`, `event_choices_insert_editable`, `event_choices_update_editable`이다.
- 클라이언트는 `id`를 넣을 수 없다(DB가 만든다). `people` insert 권한은 없다. 공개 인물은 `create_public_person`으로, self는 3-2의 `create_self_person`으로 만든다.
- `private.can_edit_person`은 RLS 정책이 쓰므로 `authenticated`에게 `EXECUTE`만 준다.
- reviewer는 editor가 아니면 작업본 테이블을 직접 읽지 않는다. **[사실, B2-3 B]** 대신 반환 모양이 고정된 `review_queue`·`review_item`으로 읽는다. RLS는 넓히지 않았다.

- **편집자는 `kind <> 'self'`인 Person에만 접근한다.** 다른 사용자의 개인 기록은 편집자, 검토자, 관리자 모두 직접 읽거나 쓸 수 없다.
- select 정책에는 `deleted_at` 조건이 없다. 그래서 소유자는 휴지통의 행도 읽을 수 있다(7.3절 휴지통). 다른 사람에게는 어차피 직접 조회 권한이 없다.
- `claims`, `source_documents`, `extraction_runs`, `event_terms`, `person_terms`, `*_versions`, `event_embeddings`, `user_embeddings`, `profile_roles`, `audit_log`: `anon`·`authenticated`에게 **아무 권한도 주지 않는다.** editor·reviewer의 작업은 7.3절 함수나 편집자 도구(Edge Function, 역할 확인 후 `service_role`)로 한다.
- `user_signals`, `ai_consents`, `reflections`: 본인 행만 select/insert(열 단위), RLS `profile_id = auth.uid()`.
- `ingestion_writer`: 인물 관련 테이블의 정해진 열에만 insert 권한. `draft_status`, `published_version_id`는 쓸 수 없고(트리거가 `ai_extracted`로 정함), 사용자 테이블에는 아무 권한도 없다. **[사실, B0-2]** `people`·`life_events`의 `id`는 워커가 만들어 넣는다. 그래서 select 권한이 필요 없고, 어떤 테이블도 읽을 수 없다. self Person과 그 사건에는 RLS 정책으로 넣을 수 없다. 역할은 `nologin`으로 만들고, 로그인은 사람이 환경별로 준다.

### 7.3 함수 (반환 열 고정, 역할은 함수 안에서 확인)

| 함수 | 실행 권한 | 하는 일 |
| --- | --- | --- |
| `create_self_person(birth_on, display_name)` | authenticated | 내 self Person을 만든다 (계정당 하나, `people` insert 권한은 클라이언트에 주지 않음) |
| `create_public_person(...)` | authenticated + 함수 안에서 `editor` 확인 | 공개 인물 작업본 생성 (`draft_status='in_review'`) |
| `same_age_events(age)`, `same_age_counts(age)` | anon, authenticated | 공개 조건 6개를 만족하는 공개 버전만, 고정된 열로 (3.4·3.5절) |
| `public_person(slug)`, `person_timeline(person_id, age_range)` | anon, authenticated | 공개 버전만. self Person은 6.3절의 제한된 열만 |
| `event_sources(event_id)` | anon, authenticated | 공개 사건의 채택된 출처만 (4.4절) |
| `search_similar(...)`, 추천 조회 | authenticated (AI 동의 확인) | 공개 조건으로 후보 제한, 반환 직전 재확인 (4.6·4.8절) |
| `review_approve(target)`, `review_reject(target)` | authenticated + 함수 안에서 `reviewer` 확인 | 작업본을 버전으로 저장, `published_version_id` 변경, `audit_log` 기록 |
| `mark_disputed(target)`, `unpublish(target)` | reviewer (self는 소유자) | `published_version_id = null`, 기록 |
| `soft_delete_event(id)`, `restore_event(id)` | 소유자, 또는 공개 인물이면 editor | `deleted_at` 설정·해제, 기록. 30일이 지나면 복구 불가 |
| `admin_grant_role`, `admin_revoke_role`, `claim_creator` | authenticated + 함수 안에서 `admin` 확인 | `profile_roles`·소유 연결 변경, 기록. 자기 자신에게 역할을 줄 수 없다 |

**[사실, B0-3]** 마이그레이션은 `20261207130200_public_read.sql`, `…130300_review_functions.sql`, `…130400_trash_functions.sql`, `…130500_role_admin.sql`이다.
- 만든 함수: `create_public_person`, `public_person`, `person_timeline(person_id, age_from, age_to)`, `review_approve(target, id)`, `review_reject(target, id, reason)`, `mark_disputed(target, id, reason)`, `unpublish(target, id)`, `soft_delete_event`, `restore_event`, `admin_grant_role`, `admin_revoke_role`.
  - `target`은 `'person'` 또는 `'event'`다.
  - 반려·정정 요청 사유는 필수이고 500자 이하다.
- 나중에 만드는 함수: `create_self_person`(3-2), `same_age_*`(B3), `search_similar`(B3), `claim_creator`(크리에이터 기능).
- **[사실, B2-3]** 새 함수는 `review_claim`, `add_source_document`, `add_claim`, `set_event_terms`, `set_person_terms`, `my_review_feedback`이다.
  - `review_approve`는 근거 필수, 참여자 기준 D12, 정정 요청 제3자 규칙을 검사한다. 검사 순서는 역할, 대상, 상태, D12, 정정 요청, 근거다.
  - `unpublish(target, id, reason)`: 공개 인물을 철회할 때는 사유가 필수(1~500자)이고, 감사 기록에 남는다.
  - `my_review_feedback()`: 내가 작성자이거나 참여자인 공개 인물 작업본에 대한 반려·정정 요청 사유를 돌려준다. 검토자는 내보내지 않는다.
- **[사실, B2-3 B]** `20261207160000_review_flags.sql`~`…160300_extraction_cap.sql`. 모두 authenticated에게 실행 권한을 주고 함수 안에서 역할을 확인한다. `ingestion_capacity`만 `ingestion_writer` 전용이다.
  - `review_queue(risk, limit)` (reviewer): 대상 종류·id, 인물, 제목, 상태, 위험도와 이유, 근거 수(제안·채택), 빠진 근거, 열린 표시 수, 내가 승인할 수 있는지(`can_approve`), 만든 시각. 작성자·편집자 id는 내보내지 않는다.
  - `review_item(target, id)` (reviewer): 작업본, 직전 공개 버전, 근거(위치·출처·상태), 선택, 분류어, 표시, 위험도를 키가 고정된 jsonb 하나로. self는 `P0002`.
  - `resolve_review_flag(flag, resolution)` (reviewer): `fixed`·`dismissed`, 감사 기록.
  - `review_sample_start(person)` (reviewer): 그 인물의 초록 사건 가운데 내가 지금 승인할 수 있는 것(근거 갖춤) n개에서 `least(n, greatest(3, ceil(0.2n)))`개를 무작위로 뽑아, 채택된 근거와 출처를 돌려준다. 대상 사건마다 작업본 해시(`private.event_draft_hash`: 사건 열, 선택, 분류어, 근거와 상태, 생년월일)를 `review_samples`에 남긴다.
  - `review_sample_finish(sample, passed, note)`: 표본을 뽑은 사람만, 한 번만. 실패에는 사유가 필수다.
  - `review_approve_green(sample)`: 통과한 표본, 같은 reviewer, 24시간 안, 한 번만. 해시가 바뀌었거나 빨강이 된 사건, 승인 검사에 걸린 사건은 건너뛰고 나머지를 `review_approve`로 승인한다. 감사 기록 `review_approve_batch`(승인·건너뜀 수).
  - `admin_set_extraction_cap(n)` (admin, 1~10000), `ingestion_capacity()` (워커: 대기 수, 상한, 멈춤 여부).
- **[사실, B2-1]** `event_sources(event_id)`(`20261207140300_event_sources.sql`)는 anon·authenticated가 실행할 수 있다.
  - 공개 조건을 만족하는 사건만 다룬다. 공개 버전의 `claim_ids` 순서대로 `source_type, title, author, url, published_on, excerpt`를 돌려준다.
  - 승인 뒤 `rejected`로 바뀐 claim은 바로 뺀다.
  - `review_approve`는 `20261207140200_version_snapshots.sql`에서 `create or replace`로 바꿨다. 근거·선택·분류어를 스냅샷하고, 감사 기록에 claim 개수를 남긴다.
- `review_approve`가 만드는 사건 버전의 나이는 그 인물의 **공개 버전** 생년월일로 계산한다(없으면 null). 인물을 승인할 때 생년월일이 바뀌었으면 `recompute_published_ages`를 부른다.
- `review_reject`는 공개 버전을 유지한다. 반려되는 것은 수정분이다.
- `mark_disputed`와 공개 인물의 `unpublish`는 `published_version_id = null`로 이전 승인본도 즉시 숨긴다.
- self의 `unpublish`는 소유자만 할 수 있고, `visibility = 'private'`로 숨긴다. self는 저장할 때마다 공개 버전이 다시 생기기 때문이다.
- `restore_event`는 30일 안에만 된다. self는 새 공개 버전을 만들고, 공개 인물 사건은 `in_review`로 되돌린다.
- 남의 사건을 지우거나 복구하려 하면 "없음"(`P0002`)으로 답한다. 있는지조차 알려주지 않는다.
- 오류 코드:

  | 코드 | 뜻 |
  | --- | --- |
  | `42501` | 권한 없음 (D12 거부 포함) |
  | `P0002` | 대상 없음 |
  | `22023` | 잘못된 인자 |
  | `55000` | 지금 상태에서 할 수 없음 |

- 모든 특권 작업은 `private.audit`로 `audit_log`에 남는다. 행위자는 `auth.uid()`다.

- 각 함수는 `revoke all ... from public` 뒤에 위 표의 역할에만 `grant execute`한다.
- 특권 함수는 **자기 권한 하나만** 확인한다. 예: `review_approve`는 reviewer인지만 보고, 역할 변경은 할 수 없다.

### 7.4 트리거 (테이블별로 따로, 각자 한 가지 일)

공통 보호 트리거는 두지 않는다. 보호는 열 단위 GRANT가 맡고, 트리거는 값을 채우거나 상태를 바꾸는 일만 한다. 테이블마다 따로 만들어, 다른 테이블에 없는 `NEW` 필드를 참조하지 않는다.

**[사실, B0-2·B0-3]** `supabase/migrations/20261207120400_event_triggers.sql`. B0-3의 `20261207130000_editor_tracking.sql`이 `*_before_insert`·`*_before_update` 함수를 `create or replace`로 바꿨다. 바뀐 점은 다음과 같다.
- `last_editor_profile_id`(마지막 편집자)를 채운다. insert 때와 내용 열이 바뀔 때 `auth.uid()`가 들어가고, 수집 워커가 넣은 행이면 null이다.
- `life_events.sensitive`도 내용 열로 본다. 이 열이 바뀌면 다시 검토를 받는다.
- 수집 워커가 넣은 사건은 `sensitive = false`로 고정한다.

같은 시점의 트리거는 이름순으로 실행된다.

| 트리거 | 테이블·시점 | 하는 일 |
| --- | --- | --- |
| `people_before_insert` | `people` BEFORE INSERT (invoker) | `published_version_id = null`, `deleted_at = null`, `draft_status` 결정(self → `verified`, `ingestion_writer` → `ai_extracted`, 그 외 → `in_review`) |
| `people_before_update` | `people` BEFORE UPDATE (invoker) | self가 아니고 내용 열(이름·slug·생몰일과 정확도)이 바뀌었으면 `draft_status = 'in_review'` (공개 버전은 유지) |
| `people_after_birth_change` | `people` AFTER UPDATE OF birth_on, birth_precision | 작업본의 `anchor='date'` 사건 나이를 다시 계산 (security definer). 상태 변경은 `people_before_update`가 한다 |
| `people_after_write_self` | `people` AFTER INSERT/UPDATE OF 내용 열 (self만) | 새 Person 버전을 만들고 `published_version_id`를 옮긴다. 생년월일이 바뀌었으면 `recompute_published_ages` (security definer) |
| `events_before_insert` | `life_events` BEFORE INSERT (invoker) | `author_profile_id = auth.uid()`(수집 워커면 null), `draft_status`(`ingestion_writer` → `ai_extracted`, 그 외 → `in_review`), `published_version_id = null`, `deleted_at = null` |
| `events_before_update` | `life_events` BEFORE UPDATE | self가 아니고 내용 열이 바뀌었으면 `draft_status = 'in_review'` (공개 버전은 유지) |
| `events_before_write_age` | `life_events` BEFORE INSERT/UPDATE | self면 insert 때 `verified`. 나이 계산(출생보다 확실히 앞서면 거부). 시간 열이 바뀔 때 "지난 일은 미래일 수 없다" 검사 (security definer, Person을 읽는다) |
| `events_after_write_self` | `life_events` AFTER INSERT/UPDATE OF 내용 열 (self만) | 새 버전을 만들고 `published_version_id`를 옮긴다 (security definer) |
| `publication_changed` | `people`·`life_events` AFTER UPDATE OF visibility, published_version_id, deleted_at | 추천 캐시 무효화 이벤트를 큐에 넣음 (집계 버전 도입 후에는 집계 무효 표시도). **B3에서 추가** |
| `on_auth_user_created` | `auth.users` AFTER INSERT | `profiles` 행 생성. 역할 없음. 가입 메타데이터를 읽지 않는다 |

- **호출한 DB 역할을 보는 트리거는 security invoker다.** security definer 안에서는 `current_user`가 함수 소유자로 바뀌기 때문이다. invoker 트리거는 다른 테이블을 읽지 않고 `current_user`·`auth.uid()`만 쓴다. Person을 읽어야 하는 일(self 판정, 나이 계산)은 definer 트리거로 나눴다.
- **CHECK 제약과 RLS 정책 안의 함수는 행을 쓰는 역할의 권한으로 실행된다.** 그래서 CHECK에는 내부 함수를 쓰지 않고 식을 그대로 적는다(부분 날짜 검사). RLS 정책이 부르는 함수(`private.is_self_person`, B0-3의 `private.can_edit_person` 등)는 그 정책을 쓰는 역할에 `EXECUTE`를 준다. 스키마 `USAGE`는 주지 않는다.

- 트리거가 `NEW`의 열을 고치는 것은 열 권한 검사 대상이 아니므로, 클라이언트가 쓸 수 없는 열(`age_min`, `draft_status` 등)도 트리거는 정할 수 있다.
- 세션 플래그(`set_config`)로 권한을 판단하지 않는다. 누구나 설정할 수 있는 값이라서 믿을 수 없다.

### 7.5 공유 (Phase 3에서 추가)

- `shares` 테이블과 `public.shared_person(person_id)` 함수를 추가한다. 이 함수는 공유받은 사람(`grantee_profile_id = auth.uid()`, 철회·만료 전)에게만, 공개 범위가 `shared` 이상인 공개 버전을 반환한다.
- **public Person이라도 `shared` 사건은 공유받은 사람에게만** 보인다. 공개 함수(`same_age_events` 등)는 `public` 사건만 쓰므로 `shared` 사건이 섞이지 않는다.
- 링크 공유는 Edge Function이 토큰을 확인한 뒤 같은 규칙으로 처리한다.

### 7.6 정책 테스트 (pgTAP, B0·Phase 3 완료 기준)

**[사실, B0-3·B2-1·B2-3]** `supabase/tests/010`~`160`에서 검사한다. [x]는 지금 통과하는 항목이다. 아직 없는 테이블·기능(임베딩, 검색·추천·집계, 공유)에 걸린 항목은 그 기능을 만들 때 완료한다.
- `010`: 클라이언트 권한이 정확히 정해진 것만인지
- `050`: 직접 접근
- `060`: 공개 조건 6개
- `070`: 검토와 D12
- `080`: 휴지통
- `090`: 역할 부여
- `100`: 출처·근거 원본 테이블 직접 접근 불가, 근거 제약·불변
- `110`: 선택·분류어 쓰기 범위와 재검토
- `120`: 승인 스냅샷과 `event_sources`
- `130`: 근거 채택, 편집자 입력, 근거 필수, 참여자 기준 D12, 정정 요청 제3자, 철회 사유, 반려 사유 전달
- `140`: 위험도 규칙별 사례, 대기열 정렬(초록 먼저)·필터, 검토 항목의 고정 키, 도우미 표시 insert·처리
- `150`: 표본 크기(최소 3개 또는 20%), 실패·만료·다른 검토자·재사용 거부, 표본 뒤 바뀌거나 빨강이 된 사건 건너뜀, 일괄 승인 감사 기록
- `160`: 추출 상한에서 워커 거부, editor 허용, admin만 변경, `ingestion_capacity`

권한
- [x] anon·authenticated는 `people`, `life_events`에서 남의 행을 직접 select할 수 없다 (공개 행 포함)
- [x] editor·reviewer·admin은 다른 사용자의 self Person·사건을 직접 읽거나 쓸 수 없다
- [x] 가입할 때 역할을 지정할 수 없고, `profiles`를 insert할 수 없다
- [x] editor는 자기에게 역할을 줄 수 없고, admin은 자기 자신에게 역할을 줄 수 없다
- [x] 클라이언트는 `kind`, `owner_profile_id`, `author_profile_id`, `draft_status`, `published_version_id`, `age_min/max`, `deleted_at`을 바꿀 수 없다
- [x] `ingestion_writer`는 `draft_status`·`published_version_id`를 지정할 수 없고, 사용자 테이블을 읽을 수 없다
- [x] `claims`, `source_documents`, `extraction_runs`, `taxonomy_terms`, `event_terms`, `person_terms`, `review_flags`, `review_samples`, `*_versions`, `profile_roles`, `audit_log`는 클라이언트가 직접 읽을 수 없다 (editor·reviewer·admin 포함)
- [x] `ingestion_writer`는 승인·채택·표시 처리·표본 함수를 실행할 수 없다. 실행할 수 있는 public 함수는 `ingestion_capacity`뿐이다
- [ ] `event_embeddings`, `user_embeddings`는 클라이언트가 직접 읽을 수 없다
- [x] 직접 DELETE할 수 없다

공개와 검토
- [x] 공개 함수는 공개 조건 6개 중 하나라도 어긋나면 결과를 내지 않는다 (조건별 사례 6개)
- [x] 승인된 사건의 내용을 고치면 `in_review`가 되고, 승인 전까지 **이전 승인본이 그대로** 보인다
- [ ] 공개 철회·삭제·정정 요청 직후 이전 승인본도 공개 함수, 검색, 추천, 나이별 개수에서 즉시 사라진다
- [x] 인증된 크리에이터가 넣은 사건은 `in_review`로 시작하고, 승인 전에는 공개되지 않는다
- [x] 일반 사용자와 anon이 `event_sources`로 공개 사건의 출처를 읽을 수 있고, 내부 열(신뢰도·모델)은 나오지 않는다
- [x] 공개된 self 시계에서 생년월일 전체와 `owner_profile_id`가 나오지 않고, 나이는 정수다

나이와 삭제
- [x] 생년월일을 바꾸면 날짜 기준 작업본 사건의 나이가 다시 계산된다
- [x] 소유자는 휴지통에서 30일 안에 복구할 수 있고, 다른 사람은 복구할 수 없다
- [ ] (Phase 3) public Person의 `shared` 사건은 공유받지 않은 사람과 anon에게 보이지 않는다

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
create unique index events_legacy_id on public.life_events (person_id, legacy_id) where legacy_id is not null;

alter table public.profile_roles
  add constraint profile_roles_value check (role in ('editor', 'reviewer', 'admin')),
  add primary key (profile_id, role);

-- 인덱스: 같은 나이 탐색(공개 버전), 사람별 작업본, 검토 대기열
create index versions_age_range  on public.life_event_versions using gist (numrange(age_min, age_max, '[]'));
create index events_published    on public.life_events (published_version_id)
  where visibility = 'public' and published_version_id is not null and deleted_at is null;
create index events_person_age   on public.life_events (person_id, age_min);
create index events_draft_queue  on public.life_events (draft_status)
  where draft_status in ('ai_extracted', 'in_review', 'disputed');
create index event_terms_term    on public.event_terms (term_id, event_id);
create index claims_subject      on public.claims (subject_type, subject_id);
-- [사실, B2-1] claims는 대상 FK가 둘이라 claims_event(event_id)·claims_person(person_id) 부분 인덱스와 claims_source를 쓴다.
-- person_terms_term(term_id, person_id), extraction_runs_source, source_documents_content_hash(unique)도 있다.
create index event_embeddings_hnsw on public.event_embeddings using hnsw (embedding vector_cosine_ops);
```

- **"지난 사건은 미래일 수 없다" 검사는 CHECK가 아니라 `events_before_insert`/`update` 트리거로 한다.** CHECK에 `current_date`를 쓰면 (1) Supabase 세션 시간대가 UTC라서 한국 시간 오전 9시 전의 "오늘" 기록이 거부되고, (2) 시간이 지나면 결과가 바뀌는 조건이라 덤프·복원이 깨질 수 있다. 트리거는 `(now() at time zone 'Asia/Seoul')::date`(또는 사용자 시간대)로 판단하고, `anchor='age'`면 현재 나이와 비교한다.
- enum 성격의 열은 처음에는 `text + check`로 두고, 값이 굳으면 enum이나 참조 테이블로 바꾼다.

---

## 9. 로컬 데이터 이관 (v1 → v2 → 서버)

1. **먼저 (Phase 1):** version이 맞지 않거나 파싱에 실패해도 데이터를 지우지 않는다. 원본을 `lifeclock:v1:backup`에 보존한다.
2. **v2 로컬 스키마 (Phase 2, 적용됨):** `localStorage['lifeclock:v2']`에 Person(self)과 LifeEvent 형태로 저장한다 (`src/domain/types.ts` `SelfLife`, 검증은 `src/data/schemas/selfLife.ts`). **근사 없이 그대로** 옮긴다 (`src/data/local/migrate.ts`).
   - `anchor='age'`, `start_age = age`, `age_min = age_max = age`
   - `kind`: `past → past` (`event_type='memory'`), `future → plan` (`event_type='wish'`)
   - `text → title`, `createdAt → recorded_at`, 로컬에서는 `id`를 그대로 쓴다 (UUID가 아니어도 됨)
   - `birthDate → people.birth_on` (`precision='day'`), `lifeSpan → life_span_pref`
   - 로컬 Person의 `id`는 `'self'`다. 서버로 옮길 때 서버가 새 id를 만든다.
   - 저장 형식에는 `age_min`/`age_max`를 넣지 않는다. 나이 기준 기록은 `start_age`가 곧 나이 범위이고, 서버에서는 트리거가 계산한다.
   - **읽는 순서** (`src/data/local/storage.ts` `loadSelfLife`):
     1. v2가 있으면 읽는다.
     2. v2를 읽을 수 없으면 원본을 `lifeclock:v2:backup`에 보존한 뒤 지우고 v1을 찾는다. 이미 백업이 있으면 덮어쓰지 않는다. 백업에 실패하면 원본을 그대로 두고 첫 화면으로 간다.
     3. v1이 있으면 v2로 옮겨 저장한다. **v1 원본은 지우지 않는다** (이전 버전으로 되돌려도 기록이 보이도록). 다음 저장 형식 변경 때 지운다.
     4. v1도 읽을 수 없으면 v1 원본을 `lifeclock:v1:backup`에 보존한 뒤 지운다 (1절).
   - v1 원본을 남기므로, v2가 깨지면 v1을 옮긴 시점의 기록으로 돌아간다. 그 뒤에 남긴 기록은 `lifeclock:v2:backup`에만 있다. 백업을 되살리는 화면은 아직 없다.
   - **파일에서 가져오기 (로드맵 2-6):** 설정에서 내보낸 파일(10절 형식)을 고르면, 확인을 받은 뒤 지금 v2를 파일 내용으로 **바꾼다** (합치지 않는다). 바꾸기 전 v2 원본은 `lifeclock:v2:before-import`에 보관한다. 가져올 때마다 덮어쓰고, 되살리는 화면은 아직 없다. 보관이나 저장에 실패하면 아무것도 바꾸지 않는다.
   - **저장 실패 (로드맵 2-7):** localStorage를 쓸 수 없거나 저장 공간이 부족하면 하단 토스트로 알린다. 화면의 데이터는 메모리에 남으므로 그 사이에 내보내기로 살릴 수 있다.
   - "모든 기록 지우기"는 v1·v2와 두 백업, 가져오기 전 보관본을 모두 지운다.
3. **첫 로그인 (Phase 3):** 로컬 v2 데이터가 있으면 "이 기기의 기록을 계정으로 옮길까요?"를 묻고, Edge Function `import-local`이 한 트랜잭션으로 넣는다.
   - **ID 처리:** 로컬 `id`는 항상 `legacy_id`에 보관한다. 서버 `id`는 로컬 `id`가 올바른 UUID면 그대로 쓰고, 아니면 `uuid_v5(앱 고정 namespace, profile_id ∥ ':' ∥ legacy_id)`로 만든다. 같은 입력이면 항상 같은 UUID가 나온다.
   - **다시 실행해도 안전:** `(person_id, legacy_id)` 유니크 인덱스에 걸리면 건너뛴다(`on conflict do nothing`). 그래서 중간에 실패해서 다시 실행해도 중복이 생기지 않는다.
   - 이관 결과(넣은 개수, 건너뛴 개수)를 사용자에게 보여주고, 로컬 데이터는 사용자가 확인한 뒤에 지운다.
4. 변환 함수는 순수 함수로 만들고, UUID인 id와 UUID가 아닌 id가 섞인 v1 샘플로 테스트한다. 변환 전후 시계의 점 위치가 같아야 한다.

---

## 10. 삭제, 내보내기, 복구

| 작업 | 정책 |
| --- | --- |
| 사건 삭제 | `soft_delete_event()` 함수로만 한다. `deleted_at`을 설정하고, 공개 조건에서 바로 빠진다. 클라이언트는 DELETE 권한이 없다 |
| 휴지통 | 소유자는 직접 select로 `deleted_at`이 있는 자기 행을 볼 수 있다. 화면에는 30일 이내 것만 보여준다 |
| 사건 복구 | `restore_event()` 함수. 소유자(공개 인물이면 editor)만, 삭제 후 30일 안에만 |
| 물리 삭제 | 예약 작업(`service_role`)만 한다. 30일이 지난 행, 그 버전, 임베딩, 미디어를 지우고 `audit_log`에 남긴다 |
| 계정 삭제 | 즉시 로그인 차단 + 모든 개인 데이터 soft delete. 30일 뒤 물리 삭제(Storage, 임베딩, 동의 기록 포함). 공개 인물 편집 이력의 `author_profile_id`·`approved_by`는 null로 바꾼다 |
| AI 동의 철회 | `user_embeddings` 즉시 삭제, 추천 캐시 무효화 |
| 내보내기 | 본인 Person·사건(작업본)·신호·반응을 JSON으로 내보낸다. 로컬 모드도 같은 형식. **[사실, 로컬]** `{ format: 'lifeclock-export', version: 1, exportedAt, data: SelfLife(v2) }` (`src/data/schemas/exportBundle.ts`). 가져올 때 같은 스키마와 생년월일 검사를 거치고, 1MB를 넘으면 읽지 않는다. 서버 구현이 생기면 `version`을 올려 신호·반응을 더한다 |
| 인물 정정 요청 | `mark_disputed()`로 `published_version_id = null`(즉시 비공개), 작업본은 `disputed`. reviewer가 처리하고 다시 승인해야 공개된다 |

---

## 11. 미디어 (Storage)

- 버킷 `event-media`는 **private**. 경로는 `{owner_profile_id}/{event_id}/{uuid}.{ext}`. 첫 경로 조각이 `auth.uid()`와 같을 때만 업로드·삭제할 수 있다.
- 공개 사건의 미디어는 공개 조건을 확인하는 함수가 짧게 만료되는 서명 URL로 제공한다.
- 업로드: 이미지(jpeg/png/webp)만, 5MB 이하. 서버에서 EXIF(위치 정보)를 제거한다.
- 인물 이미지는 라이선스를 `event_media.license`와 출처 claim에 남긴다. 라이선스를 확인할 수 없으면 쓰지 않는다.

---

## 12. 법·개인정보 (출시 전 필수)

| 항목 | 정책 |
| --- | --- |
| 만 14세 미만 | 계정을 만들 때 생년월일로 판별한다. 법정대리인 동의 절차가 준비될 때까지 14세 미만은 계정 기능을 막고 로컬 모드만 허용한다 |
| 저장 위치 | Supabase 리전은 서울(`ap-northeast-2`). 외부 LLM·임베딩 API로 보내는 것은 처리 위탁·국외 이전으로 처리방침에 적는다 |
| 사용자 데이터 AI 활용 | 명시적 동의(`ai_consents`)가 있을 때만 쓴다. 모델 학습에 쓰지 않는 API 조건을 계약으로 확인한다 |
| 공개 시계의 개인정보 | 정수 나이와 표시 이름만 기본 공개. 출생 연도는 선택 공개, 생년월일 전체는 공개하지 않는다 (6.3절) |
| 저작권 | 원문은 기본적으로 저장하지 않는다(`retention='reference_only'`). 화면에는 요약과 출처 링크, 짧은 인용만 쓴다 |
| 살아 있는 인물 | 초상권·명예훼손 위험. 정정·삭제 요청 창구, 본인 인증 후 직접 관리(claim), 승인되지 않은 사실은 공개하지 않는다 |
| 민감 정보 | 건강, 종교, 정치 성향, 성적 지향, 범죄 이력은 AI가 자동으로 추출하지 않는다. 필요하면 편집자가 공개 출처를 근거로 직접 입력하고 따로 검토한다 |
| 로그 | 생년월일, 기록 본문, 사용자 신호를 로그·분석 이벤트에 남기지 않는다 |

---

## 13. 백업과 환경

- **환경:** local(Supabase CLI) / staging / production은 각각 다른 프로젝트다. staging에는 실제 사용자 데이터를 복사하지 않는다. 인물 데이터의 검토와 공개는 production 안에서 한다(4.5절). staging은 수집 파이프라인과 프롬프트를 시험하고 품질을 재는 곳이며, staging 데이터를 production으로 옮기지 않는다.
- **백업:** production은 일일 백업 + PITR(유료 플랜 전환 시점에 결정).
- **복구 리허설:** staging이 아니라, 리허설 때마다 만드는 **격리된 일회용 프로젝트**에서 한다. 접근은 지정된 admin 1~2명으로 제한하고, 외부 연동(이메일, 외부 AI API, 웹훅)은 끈 상태로 복원한다. 확인이 끝나면 프로젝트를 지우고, 언제 누가 무엇을 확인했는지 기록한다. 분기마다 한다.
- **인물 지식 덤프:** 서비스 데이터와 따로 복원할 수 있도록 정기적으로 덤프한다. 대상은 **`kind <> 'self'`이고 공개 조건 6개(3.3절)를 모두 만족하는 데이터의 공개 버전**(`person_versions`, `life_event_versions`, 채택된 출처, 분류 어휘)뿐이다. 작업본, 검토 전 데이터, 사용자 개인 기록은 포함하지 않는다.
- **마이그레이션 순서:** 로컬 `supabase db reset` → PR 리뷰(사람) → staging → production. 되돌릴 수 없는 변경은 "추가 → 이관 → 제거" 세 번의 배포로 나눈다.
