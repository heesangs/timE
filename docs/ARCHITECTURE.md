# ARCHITECTURE — 시스템 구조와 책임 분리

> 상태: **초안 (검토 대기)** · 작성일 2026-12-06 · 기준 커밋 `9219b2f` · 개정 2026-12-06 (같은 나이 탐색, AI 데이터 파이프라인)
> 이 문서는 진단과 설계만 담는다. 여기 적힌 목표 구조는 아직 코드에 반영되지 않았다.
> 표기: **[사실]** 코드에서 직접 확인한 내용 / **[추론]** 확인한 사실에서 판단한 내용

---

## 1. 서비스 범위와 핵심 목적

**핵심 목적:** 인생 시계로 과거·현재·미래를 탐색하고, **같은 나이를 기준으로** 다른 인물의 인생을 탐색·비교한다. 예: 바늘을 35세에 두면 "다른 사람들은 35세에 무엇을 겪었고, 어떤 고민을 했고, 무엇을 골랐나"를 본다.

**데이터 활용 구조:** 인생 자료 수집 → AI 구조화(사건, 나이, 경험, 가치관, 선택, 도전, 실패, 전환점) → 인생 데이터베이스 → AI 검색·비교 → 맞춤 추천. 위인·크리에이터 데이터는 보여주기 위한 콘텐츠가 아니라 **AI가 사용자의 인생을 이해하고 새로운 관점을 제시하기 위한 지식 자산**이다. 이 목적이 아래 모든 설계의 기준이다.

| 기능 | 상태 |
| --- | --- |
| 생년월일 기반 인생 시계 (100년/80년 = 24시간) | 구현됨 |
| 과거 기억·미래 바람 한 줄 기록 (시계 테두리의 점) | 구현됨 (추가만 가능, 편집·개별 삭제 없음) |
| 탐색 전후 관점 질문과 비교 | 구현됨 |
| 기준 수명 변경, 생년월일 재설정, 전체 초기화 | 구현됨 |
| **같은 나이의 다른 인물 탐색** (바늘 나이 → 인물 사건) | 미구현 — 핵심 기능 |
| 시간·나이 기반 타임라인 탐색, 인생 비교 | 미구현 |
| 인물 데이터 수집·AI 구조화 파이프라인 | 미구현 |
| 맞춤 추천 (닮은 인물, 같은 나이의 비슷한 고민, 전환점의 선택, 계획과 비슷한 경험) | 미구현 |
| 계정, 다기기 동기화 | 미구현 |
| 공유, 팔로우, 인물 연결, 커뮤니티 | 미구현 |

---

## 2. 현재 구조 (As-Is)

> 이 절은 **Phase 1 정리 전**(2026-12-06) 진단이다. 파일 경로는 그때 기준이다. Phase 1에서 A1(일부)·A2·A3·A4·A6·A9·A10을 해결했고, 결과 구조는 3.4절 끝의 "Phase 1 결과"를 본다.

### 2.1 기술 스택 [사실]

- 빌드: Vite 8 (`vite.config.ts`), `@vitejs/plugin-react`
- UI: React 19, TypeScript 6 (`strict`, `noUncheckedIndexedAccess`, `erasableSyntaxOnly` — `tsconfig.app.json`)
- 스타일: CSS Modules + 전역 토큰 `src/styles/tokens.css`
- 테스트: Vitest 5, 대상은 `src/**/*.test.ts` (`environment: 'node'`)
- 린트: oxlint (`.oxlintrc.json`)
- 런타임 의존성: `react`, `react-dom` 두 개뿐 (`package.json`)
- 외부 요청: Google Fonts (`index.html`의 Gowun Batang)
- 백엔드, 라우터, 서버 코드, 환경변수: **없음**. `npm run build` 결과물(`dist/`)은 정적 파일이다.

### 2.2 폴더 구조 [사실]

```
src/
├── main.tsx                # 진입점, StrictMode
├── App.tsx                 # 427줄. 상태·저장·타이머·연출·설정·초기화를 모두 조율
├── App.module.css
├── types.ts                # AppData(저장), UiState(런타임) 타입
├── reducer.ts              # UiState 화면 상태 전이 (6개 phase)
├── lib/
│   ├── lifeClock.ts        # 나이↔분↔각도, 판정, Delta, 점 배치 (순수 함수, 328줄)
│   ├── lifeClock.test.ts   # 테스트 25개 (lifeClock·storage 파싱·tone 일부)
│   ├── storage.ts          # localStorage 'lifeclock:v1' 읽기/쓰기/검증
│   ├── tone.ts             # 시각 → 배경색 보간, 밝기 → 테마
│   ├── copy.ts             # 모든 한국어 문구
│   └── motion.ts           # prefers-reduced-motion
├── hooks/
│   ├── useBezelDrag.ts     # Pointer Events → 각도
│   ├── useDwell.ts         # 멈춤 판정
│   └── useAnimatedAngle.ts # 프로그램 회전 중 표시 각도 보간
├── components/             # 11개 화면 컴포넌트 + CSS Module
└── styles/                 # tokens.css, global.css
```

### 2.3 계층과 의존 방향 [사실]

```
components/*  ──▶ lib/lifeClock, lib/copy, lib/motion, hooks/*
hooks/*       ──▶ lib/lifeClock, lib/motion
App.tsx       ──▶ reducer, lib/*, hooks/*, components/* (전부)
reducer.ts    ──▶ lib/lifeClock
lib/lifeClock ──▶ lib/copy          ← 도메인이 표시 문구에 의존
lib/storage   ──▶ lib/lifeClock
```

### 2.4 장점

1. **[사실] 계산 로직이 순수 함수로 분리되어 있다.** `src/lib/lifeClock.ts`는 DOM과 React 없이 동작하고 테스트로 보호된다. 앞으로 만들 "공통 시간 계산 모듈"의 출발점으로 쓸 수 있다.
2. **[사실] 화면 상태 전이가 reducer 한 곳에 모여 있다.** `src/reducer.ts`가 phase 전이의 유일한 기준이고, 잘못된 전이는 무시한다.
3. **[사실] 저장소 접근이 한 파일에 모여 있다.** `src/lib/storage.ts`만 `localStorage`를 만지므로, 데이터 계층을 바꿀 때 교체할 지점이 분명하다.
4. **[사실] 문구가 `src/lib/copy.ts`에 모여 있다.** 컴포넌트에 문구를 하드코딩하지 않는다.
5. **[사실] 의존성이 아주 적다.** 공급망 위험과 번들 크기가 작다.
6. **[사실] 접근성을 고려했다.** `role="slider"`, `aria-valuetext`, 키보드 조작, `prefers-reduced-motion`(`src/lib/motion.ts`).

### 2.5 문제점

| # | 문제 | 근거 | 영향 |
| --- | --- | --- | --- |
| A1 | **App.tsx에 책임이 몰려 있다** | [사실] `src/App.tsx` 427줄: 저장(`update`, `recalibrate`), 타이머 6종, 툴팁, 점 비행 좌표 계산, 첫 반응·관점 질문, 설정, 초기화 | 기능을 추가할 때마다 이 파일이 커지고, 여러 에이전트가 같은 파일을 동시에 고쳐 충돌이 생긴다 |
| A2 | 도메인 함수가 표시 문구에 의존한다 | [사실] `src/lib/lifeClock.ts`가 `readout`을 import해 `formatTimeLong`, `computeDelta().label`을 만든다 | 서버(Edge Function)나 다른 언어 환경에서 계산 모듈을 재사용하기 어렵다 |
| A3 | 시계 기하 상수가 컴포넌트에 있다 | [사실] `CX/CY/R/DOT_RADIUS/VIEW`가 `src/components/LifeClock.tsx`에 export되어 있고 App이 import한다 | 다른 화면(비교 시계 등)에서 재사용할 때 컴포넌트에 결합된다 |
| A4 | 색 값이 두 곳에 중복되어 있다 | [사실] `TONE_KEYPOINTS`·`PAPER_HEX`(`src/lib/tone.ts`)와 `--tone-*`·`--color-paper`(`src/styles/tokens.css`) | 한쪽만 고치면 화면과 계산이 어긋난다 |
| A5 | 데이터 모델이 "한 사람의 나이"만 안다 | [사실] `Trace.age`(소수 1자리)만 있고, 사건 날짜·날짜 정확도·기간·사건 유형이 없다 (`src/types.ts`). 나이에 고정되는 동작 자체는 사용자 기록에 맞으므로 유지한다 | 위인 사건(날짜 기반)을 같은 나이 축에 올릴 수 없다. 해결: `docs/DATABASE.md` 3절의 이중 기준(`anchor`) + 저장된 나이 범위 |
| A6 | 스키마를 마이그레이션할 수 없다 | [사실] `parseAppData`는 version이 다르면 `null`을 반환하고, `loadAppData`가 키를 지운다 (`src/lib/storage.ts`) | v2를 도입하면 **기존 사용자 기록이 조용히 사라진다** |
| A7 | 저장 실패를 알리지 않는다 | [사실] `saveAppData`가 예외를 무시한다 | 용량이 부족하면 기록이 사라져도 사용자가 모른다 |
| A8 | 데이터를 내보내거나 개별 삭제할 수 없다 | [사실] 전체 초기화만 있다 (`App.tsx`의 `onReset`) | 개인정보 권리(삭제·내보내기)를 지원하기 전에 필요하다 |
| A9 | 테스트 범위가 좁다 | [사실] 테스트 파일은 `src/lib/lifeClock.test.ts` 하나뿐이고 reducer·컴포넌트 테스트는 없다 | 구조를 정리하면서 회귀를 놓칠 수 있다 |
| A10 | 린트 경고 1건 | [사실] `src/App.tsx:230` oxlint `react(purity)`. 해당 `new Date()`는 이벤트 핸들러 `onSubmitTrace` 안에 있어 렌더 중 호출이 아니다 → **린트 오탐** | 동작 문제 없음. 시각 생성 함수(`nowIso()`)로 빼거나 그 줄만 규칙 예외 처리 |
| A11 | 공통 UI 프리미티브가 없다 | [사실] 버튼·시트·카드 스타일이 컴포넌트마다 CSS Module에 따로 있다 (`Card.module.css`만 공유) | 디자인 시스템이 들어오면 연결 지점이 필요하다 |
| A12 | 라우팅이 없다 | [사실] 단일 화면 | [추론] 인물 페이지·공유 링크에는 URL이 필요하다 |

### 2.6 하드코딩 데이터와 목업 위치 [사실]

- 질문 칩(`#치열했던` 등), 반응 3종, 모든 문구: `src/lib/copy.ts`
- 기준 수명 선택지 `[100, 80]`, 스냅·툴팁 임계값: `src/lib/lifeClock.ts` 상단 상수
- 배경 톤 키포인트: `src/lib/tone.ts`, `src/styles/tokens.css`
- 연출 시간(DWELL, TOOLTIP 등): `src/App.tsx` 상단 상수, `src/reducer.ts`의 `HAND_MS`
- 목업 데이터와 위인 데이터: **없음**

### 2.7 보안·성능 측면 현황

- [사실] 서버가 없어 인증·권한 위험은 아직 없다. 개인 데이터(생년월일, 기록)는 브라우저에만 저장된다.
- [사실] 사용자 입력은 React 텍스트로만 렌더링하고 `dangerouslySetInnerHTML`을 쓰지 않는다. 길이는 20자로 제한한다(`copy.card.maxLength`).
- [추론] 공용 PC에서는 같은 브라우저를 쓰는 다른 사람이 기록을 볼 수 있다. 지금은 허용할 수 있는 수준이지만, 계정이 생기면 로컬 캐시 정책이 필요하다.
- [사실] 1분마다 `today`를 갱신해 App 전체가 다시 렌더된다. [추론] 지금 규모에서는 문제가 없다.

---

## 3. 목표 아키텍처 (To-Be)

### 3.1 결론

**Vite + React SPA를 유지하고, 하나의 저장소 안에서 기능별로 나눈 모듈러 모놀리스로 정리한다. 백엔드는 Supabase(PostgreSQL + Auth + Storage + Edge Functions)를 쓴다.**

- 독립된 백엔드 서버를 따로 만들지 않는다. 데이터 접근은 RLS로 보호한 Supabase를 클라이언트가 직접 호출하고, 비밀 키나 특권이 필요한 작업만 Edge Function으로 보낸다.
- 프론트엔드 프레임워크(Next.js 등)로 전환하지 않는다. 근거와 재검토 조건은 `docs/DECISIONS.md` ADR-001에 적었다.

### 3.2 계층

```
┌───────────────────────────────────────────────────────┐
│ app/        진입점, 라우팅, Provider, 전역 스타일       │
├───────────────────────────────────────────────────────┤
│ features/   기능 단위 (ui / model / api)               │
│   life-clock · traces · reflection · settings          │
│   same-age · people · timeline · compare · recommend   │
│   sharing · auth                                       │
├───────────────────────────────────────────────────────┤
│ domain/     React·브라우저·Supabase를 모르는 순수 로직  │
│   time (나이·날짜·정확도·시계 변환) · event · person    │
├───────────────────────────────────────────────────────┤
│ data/       Repository 인터페이스와 구현               │
│   local (localStorage) · supabase · schemas (검증)     │
├───────────────────────────────────────────────────────┤
│ shared/     UI 프리미티브, 훅, copy, config, 유틸       │
└───────────────────────────────────────────────────────┘
supabase/     migrations, seed, functions (서버 전용)
ingestion/    인물 자료 수집·AI 구조화 배치 (앱과 분리, 3.9절)
```

### 3.3 의존성 규칙

1. `domain/`은 아무것도 import하지 않는다 (타입 제외). React, DOM, `copy`, Supabase를 몰라야 한다.
2. `data/`는 `domain/`만 import한다. UI를 모른다.
3. `features/X`는 `domain/`, `data/`의 **인터페이스**, `shared/`만 import한다. **다른 feature를 직접 import하지 않는다.** 함께 써야 하면 `app/`에서 조립하거나 `shared/`로 올린다.
4. 각 feature는 `index.ts`로 공개 API만 내보낸다. 다른 곳에서 내부 파일 경로로 import하지 않는다.
5. 서버 전용 코드(`supabase/functions/`)는 `src/`를 import하지 않는다. 공통으로 쓰는 계산은 `src/domain/`을 순수 TS로 유지해 Deno에서 복사하거나 공유 패키지로 뺀다(필요해질 때).
6. `service_role` 키는 `supabase/functions/` 환경변수에만 둔다. `src/`에서는 `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`만 읽는다.

규칙은 `src/architecture.test.ts`가 자동으로 검사한다(Phase 1, 새 패키지 없이 vitest로 소스를 읽는다): domain의 import 제한, feature 간 직접 import 금지, shared·data의 import 제한, `localStorage`는 `data/`에서만, 한국어 문구는 `shared/copy/`에만.

### 3.4 변경 전후 폴더 구조

```
[현재]                               [목표]
src/                                 src/
├── main.tsx                         ├── app/
├── App.tsx (427줄)                  │   ├── main.tsx
├── types.ts                         │   ├── App.tsx          # 조립만 (목표 150줄 이하)
├── reducer.ts                       │   └── providers/       # Repository, Auth 주입
├── lib/                             ├── domain/
│   ├── lifeClock.ts                 │   ├── time/            # ← lifeClock.ts 계산부, 날짜 정확도
│   ├── storage.ts                   │   │   ├── age.ts
│   ├── tone.ts                      │   │   ├── clock.ts     # 나이↔분↔각도
│   ├── copy.ts                      │   │   ├── partialDate.ts
│   └── motion.ts                    │   │   └── *.test.ts
├── hooks/                           │   ├── event/           # LifeEvent 타입, 규칙
├── components/                      │   └── person/
└── styles/                          ├── data/
                                     │   ├── repositories.ts  # 인터페이스
                                     │   ├── local/           # ← storage.ts, v1→v2 마이그레이션
                                     │   ├── supabase/        # Phase 3
                                     │   └── schemas/         # 런타임 검증
                                     ├── features/
                                     │   ├── life-clock/      # LifeClock, AgeReadout, reducer, 베젤·톤
                                     │   │   ├── ui/ model/ index.ts
                                     │   ├── traces/          # QuestionCard, DotFlight, 점 배치
                                     │   ├── reflection/      # GuideCaption(첫 반응), ReflectionCard
                                     │   ├── settings/        # SettingsSheet, 초기화, 내보내기
                                     │   ├── onboarding/      # OnboardingForm, IntroClock
                                     │   ├── same-age/        # 바늘 나이 → 다른 인물 사건 (트랙 B)
                                     │   ├── people/          # 인물 페이지 (트랙 B)
                                     │   ├── timeline/        # 나이·연도 축 타임라인
                                     │   ├── compare/         # 여러 인생 나란히 보기
                                     │   ├── recommend/       # 맞춤 추천 (서버 결과 표시만)
                                     │   └── sharing/         # Phase 5
                                     └── shared/
                                         ├── ui/              # Button, Sheet, Card (디자인 시스템 연결점)
                                         ├── copy/            # ← copy.ts (기능별 분할 가능)
                                         ├── config/          # 환경변수 읽기
                                         ├── lib/             # motion, id 생성
                                         └── styles/          # tokens.css, global.css
                                     supabase/
                                     ├── migrations/
                                     ├── seed.sql
                                     ├── tests/               # RLS 정책 테스트 (pgTAP)
                                     └── functions/           # same-age, recommend, share, import-local
                                     ingestion/               # 앱 번들에 포함되지 않음
                                     ├── taxonomy/            # 분류 어휘 원본 (v1.json, docs/TAXONOMY.md)
                                     ├── sources/             # 자료 종류별 수집기
                                     ├── extract/             # AI 추출 (프롬프트 버전 관리)
                                     ├── review/              # 검토 대기열 도구
                                     └── eval/                # 정답셋과 품질 측정
```

옮길 때는 **파일 이동과 로직 변경을 한 커밋에 섞지 않는다.** 이동 커밋은 import 경로만 바꾸고, 테스트와 빌드 결과가 바뀌지 않아야 한다.

#### Phase 1 결과 (2026-12-06) [사실]

```
src/
├── app/            main.tsx, App.tsx(212줄, 조립), BottomPanel.tsx, AppHeader.tsx,
│                   useLifeData.ts, useTraceSubmit.ts, useSettings.ts   # 여러 feature를 엮는 훅
├── domain/         types.ts, time/age.ts, time/clock.ts               # 순수 계산, 문구 없음
├── data/local/     storage.ts                                         # localStorage는 여기서만
├── features/
│   ├── life-clock/ ui/(LifeClock, AgeReadout, ReturnButton)
│   │               model/(reducer, types, geometry, dots, tone, useBezelDrag, useAnimatedAngle,
│   │                      useBackgroundTone, useEntrySweep, useKeyStep, useDotTooltip)
│   ├── traces/     ui/(QuestionCard, DotFlight)
│   ├── reflection/ ui/(GuideCaption, ReflectionCard), model/(useFirstReaction, useReflectionFlow)
│   ├── settings/   ui/(SettingsSheet)
│   └── onboarding/ ui/(OnboardingForm, IntroClock)
├── shared/         copy/(copy, format), lib/(motion, useDwell, polar, id), styles/, ui/Card.module.css
└── architecture.test.ts                                               # 폴더 경계 자동 검사
```

- 목표와 다른 점: `App.tsx`는 150줄 목표에 못 미친 212줄이다. 남은 내용은 훅 연결과 컴포넌트 props이며, 더 나누면 줄만 옮겨진다. feature별 `index.ts`(공개 API)는 쓰는 곳이 `app/` 하나뿐이라 아직 만들지 않았다.
- 점 배치(`dots.ts`)는 시계가 그리므로 `features/life-clock/model`에 두었다. 기록 제출은 시계 좌표와 기록 카드를 함께 쓰므로 `app/useTraceSubmit.ts`에 있다.

#### Phase 2 결과 (2026-12-06) [사실]

- `app/App.tsx`는 저장소에서 내 인생을 읽은 뒤 그리는 껍데기다. 화면 본체(Phase 1의 `App.tsx`)는 `app/LifeApp.tsx`다.
- `data/`: `repositories.ts`(`LifeRepository`), `local/LocalLifeRepository.ts`, `local/storage.ts`(v2 읽기·쓰기), `local/migrate.ts`(v1→v2), `local/v1.ts`(v1 읽기 전용), `schemas/selfLife.ts`(valibot)
- `domain/time/`: `partialDate.ts`, `ageRange.ts`(+ 공유 사례 `ageRange.cases.json`)
- 경계 검사에 "data/ 밖에서는 `repositories`와 `LocalLifeRepository`만 import" 규칙을 더했다.

### 3.5 데이터 접근 계층

**[사실, Phase 2]** 지금 `src/data/repositories.ts`의 `LifeRepository`는 화면이 쓰는 메서드만 있다: `loadSelf`, `createSelf`, `saveSelf`(전체 저장, 실패하면 reject), `deleteAll`, 그리고 로드맵 2-6의 `exportSelf`(화면의 지금 데이터 → 파일 내용), `parseExport`(파일 내용 → 데이터, 바꾸지 않음), `replaceSelf`(가져온 데이터로 바꾸기, 이전 데이터 보관). 사건 단위 메서드는 서버 구현이 생길 때(Phase 3) 아래 목표 형태로 넓힌다.

```ts
// src/data/repositories.ts (목표 형태, 예시)
export interface LifeRepository {
  loadSelf(): Promise<SelfLife | null>        // 내 Person + 설정
  saveSelf(input: SelfLifeInput): Promise<void>
  listEvents(personId: string, range?: AgeRange): Promise<LifeEvent[]>
  addEvent(input: NewLifeEvent): Promise<LifeEvent>
  updateEvent(id: string, patch: LifeEventPatch): Promise<LifeEvent>
  deleteEvent(id: string): Promise<void>
  exportAll(): Promise<ExportBundle>
  deleteAll(): Promise<void>
}

// 공개 인물 데이터 읽기 전용. 로그인 여부·내 기록 저장 방식과 무관하게 항상 Supabase를 읽는다.
export interface PeopleRepository {
  findEventsAtAge(age: number, filter?: SameAgeFilter): Promise<SameAgeResult[]>  // 같은 나이 탐색
  getPerson(slug: string): Promise<PublicPerson | null>
  listPersonEvents(personId: string, range?: AgeRange): Promise<LifeEvent[]>       // 비교·타임라인
  getSources(eventId: string): Promise<EventSource[]>                              // event_sources()
}
```

- `LifeRepository`(내 기록)와 `PeopleRepository`(공개 인물)를 나눈다. 앱이 아직 로컬 저장 모드여도 같은 나이 탐색은 `PeopleRepository`로 Supabase의 공개 데이터를 읽는다(anon 키). `PeopleRepository`는 테이블을 직접 읽지 않고 **반환 열이 고정된 공개 함수**(`same_age_events`, `public_person`, `person_timeline`, `event_sources`)만 호출한다. 클라이언트에는 다른 사람 행의 테이블 SELECT 권한이 없다 (`docs/DATABASE.md` 7절).
- 비로그인 사용자는 `LocalLifeRepository`(localStorage), 로그인 사용자는 `SupabaseLifeRepository`를 쓴다. UI는 어느 쪽인지 모른다.
- 처음 로그인하면 로컬 데이터를 서버로 한 번 옮기는 `importFromLocal`을 실행한다 (`docs/DATABASE.md` 9절).
- 인터페이스는 Phase 2부터 비동기다. 로컬 구현은 동기 함수를 `Promise`로 감싸기만 한다. 첫 로드가 비동기라 `App.tsx`가 읽기를 마친 뒤 `LifeApp`을 그린다.
- 서버 상태 캐시(TanStack Query 등)는 Phase 3에서 실제로 서버 호출이 생길 때 도입을 검토한다. 지금은 넣지 않는다.

### 3.6 클라이언트와 서버의 경계

| 작업 | 위치 | 이유 |
| --- | --- | --- |
| 내 기록 읽기·쓰기 | 클라이언트 → Supabase 테이블 (RLS: 본인 행만, 열 단위 GRANT) | 별도 서버가 필요 없다. 삭제·복구는 함수로만 |
| 다른 사람의 공개 데이터 조회 | 클라이언트 → 공개 함수 (`security definer`, 반환 열 고정) | 테이블 직접 조회를 열면 열 단위로 숨길 수 없어 개인정보가 샌다 |
| 승인·역할 부여·정정 처리 | 역할을 함수 안에서 확인하는 특권 함수 | 서비스 역할(`profile_roles`)과 DB 역할은 다르므로 함수가 직접 확인한다 |
| 시계·나이·각도 계산 | 클라이언트 `domain/time` | 파생 데이터라 저장하지 않는다 |
| 공유 링크 발급·조회 | Edge Function | 토큰 생성과 범위 확인에 특권이 필요하다 |
| 같은 나이 탐색 | 클라이언트 → 공개 함수 `same_age_events`, `same_age_counts` | 공개 데이터라 비로그인으로도 동작한다. 개수는 초기에 실시간 집계 |
| 맞춤 추천, 비슷한 고민 검색 | Edge Function (+ SQL 함수, pgvector) | 사용자 임베딩을 읽어야 하므로 서버에서만 계산하고, 결과와 근거만 돌려준다 |
| 인물 자료 수집·AI 구조화 | `ingestion/` 배치 워커 | 실행 시간이 길고 외부 AI API 키가 필요하다. 결과는 검토 대기 상태로만 쓴다 |
| 인물 데이터 검토·공개 | 편집자 도구 (Edge Function 또는 관리 화면) | 일반 사용자에게 쓰기 권한을 주지 않는다 |
| 계정 삭제·전체 내보내기 | Edge Function | Storage 파일까지 함께 처리해야 한다 |

### 3.7 입력 검증

- **[사실]** 지금은 `src/data/local/storage.ts`의 수작업 타입 가드로 검증한다.
- **결정 (Phase 2):** valibot을 도입해 `src/data/schemas/`에 스키마를 둔다 (실측 결과와 이유는 `docs/DECISIONS.md` ADR-007). 같은 스키마를 localStorage 파싱, 폼 검증, Supabase 응답 검증, Edge Function 입력 검증에 쓴다.
  - 도메인 타입은 `src/domain/types.ts`에 두고, 스키마 출력 타입이 같은지 타입 검사로 고정한다 (`domain/`은 `data/`를 import하지 않는다).
  - 비용: 런타임 의존성 1개 추가(gzip 약 2.7KB). "React 외 런타임 의존성 없음" 원칙(PRD 9절)을 바꾼다.
  - 대안: 지금처럼 수작업 가드를 유지한다. 엔티티가 3개 이하일 때는 이쪽이 낫다.
- DB에도 같은 규칙을 제약조건(`check`, `not null`, 길이)으로 한 번 더 건다. 클라이언트 검증만 믿지 않는다.

### 3.8 디자인 시스템 연결

- 디자인 시스템은 나중에 제공될 예정이다. 지금은 `src/shared/styles/tokens.css`를 토큰 원천으로 둔다. 배경 톤 색은 `src/features/life-clock/model/tone.ts`가 유일한 원천이고(Phase 1에서 `--tone-*` 중복 삭제), 종이 톤처럼 세 곳(`tone.ts`, `tokens.css`, `index.html`)에 필요한 값은 `tone.test.ts`가 일치를 검사한다.
- 공통 UI 프리미티브(`Button`, `Sheet`, `Card`, `Chip`)를 `src/shared/ui/`에 만들 때 **현재 화면의 모양과 동작을 바꾸지 않는다.** 디자인 시스템이 들어오면 이 프리미티브의 내부만 교체한다.

### 3.9 인물 자료 수집과 AI 구조화 파이프라인

```
① 수집              ② AI 구조화                 ③ 검토              ④ 인생 DB (공개)
source_documents ─▶ extraction_runs ─▶ 작업본 + claims ─▶ reviewer 승인 ─▶ 공개 버전 (*_versions)
(전기·인터뷰·       (모델·프롬프트 버전)  (draft_status=       (review_approve)   published_version_id
 공식 프로필·                             ai_extracted)                           event_embeddings (버전 단위)
 역사 자료·
 크리에이터 콘텐츠)
```

- **앱과 분리한다.** `ingestion/`은 앱 번들에 포함되지 않는 배치 작업이다. Edge Function은 실행 시간 제한이 있으므로 큐(pgmq) + `pg_cron` 트리거 + 별도 워커(또는 편집자가 실행하는 스크립트)로 돌린다. 백엔드 중 **가장 먼저 독립 서비스로 떼어낼 후보**다.
- **AI 결과는 작업본으로만 쓴다.** 워커가 넣은 행은 `draft_status='ai_extracted'`, `published_version_id=null`로 시작하고, 워커는 승인 함수를 실행할 수 없다. 공개 화면·검색·추천은 reviewer가 승인한 **공개 버전**만 쓴다 (`docs/DATABASE.md` 4.5절).
- **검토는 production DB 안에서 한다.** 워커는 전용 DB 역할(`ingestion_writer`)로 production의 정해진 열에만 insert하고, 공개 함수는 공개 버전만 읽으므로 검토 전 데이터는 밖으로 나가지 않는다. staging은 파이프라인·프롬프트 시험과 품질 측정 용도이며, staging 데이터를 production으로 옮기지 않는다.
- **주장 단위로 근거를 남긴다.** 날짜, 나이, 사건 유형, 선택지, 가치관 연결마다 출처 위치와 짧은 인용을 남긴다. 근거 없는 추론("아마 이런 가치관이었을 것")은 추출하지 않는다.
- **추출 항목:** 생애 사건(시점·기간), 사건 유형(이정표·선택·도전·실패·전환점·성취·상실), 선택(선택지·고른 것·이유·결과), 가치관·고민·성향·주제(통제 어휘), 나이 정보. 정의와 판정 규칙은 `docs/TAXONOMY.md`, 원본은 `ingestion/taxonomy/v1.json`.
- **저작권:** 원문은 기본적으로 저장하지 않는다. 처리하는 동안만 메모리에 두고, 위치 정보·짧은 인용·임베딩만 남긴다.
- **민감 정보:** 건강, 종교, 정치 성향, 성적 지향, 범죄 이력은 자동으로 추출하지 않는다.
- **품질 관리:** 정답셋(인물 10~20명, 사람이 직접 구조화)으로 사건 재현율·정확도, 나이 오차, 근거 없는 주장 비율(환각률)을 잰다. 모델이나 프롬프트를 바꾸면 다시 재고, 기준보다 떨어지면 배포하지 않는다.
- **비용:** 자료별 추출 결과를 `content_hash`로 캐시해 같은 자료를 다시 처리하지 않는다. 실행마다 비용을 `extraction_runs`에 기록한다.
- **AI 검토 도우미 [사실, B2-3 B 자리만]:** 원문은 추출하는 동안에만 메모리에 있으므로, 인용 대조·나이 확인·민감 정보 확인은 워커가 추출하면서 하고 결과를 `review_flags`에 표시로 넣는다. 도우미는 표시만 하고 승인·근거 채택은 사람만 한다. 평가 표현 검사는 규칙(`private.evaluative_hits`)으로 DB가 한다. 워커 쪽 검사는 B2-2에서 만든다 (ADR-019).
- **추출 상한 [사실, B2-3 B]:** 워커는 실행 전에 `ingestion_capacity()`를 부르고, `paused`이면 쉰다. 그래도 넣으려 하면 DB 트리거가 거부한다(`55000`). 만드는 양을 사람의 검토 속도에 맞추기 위해서다.
- **검토 순서 [사실, B2-3 B]:** 대기열은 위험이 낮은(초록) 것부터 보여준다. 초록은 표본 확인 뒤 일괄 승인, 빨강은 하나씩 본다 (`docs/REVIEW_CHECKLIST.md`).

### 3.10 같은 나이 탐색, 비교, 추천

| 기능 | 입력 | 처리 | 출력 |
| --- | --- | --- | --- |
| 같은 나이 탐색 | 바늘 나이(멈춘 시점), 필터(사건 유형·분류어) | 공개 함수가 공개 버전의 나이 범위 겹침 조회 (`docs/DATABASE.md` 3.4절) | 인물별 사건, "약 35세" 같은 불확실성 표시, 출처 |
| 인생 비교 | 인물 2명 이상(나 포함 가능) | `domain/time/alignByAge`로 절대 나이 축에 정렬 | 나란히 놓인 타임라인 |
| 같은 나이의 비슷한 고민 | 사용자 신호(고민, 해당 나이) | 나이 범위 필터 → 분류어 일치 → 임베딩 유사도 | 인물 사건 목록 + 근거 |
| 전환점의 선택 | 사용자가 고민 중인 선택 | `event_type in (choice, turning_point)` + 유사도 | 다른 사람들이 고른 것과 이유 |
| 계획과 비슷한 경험 | 사용자 계획(plan, `at_age`) | 같은 나이대의 인물 실제 사건과 비교 | 비슷한 경험을 한 인물 |
| 닮은 인생 / 새로운 가능성 | 사용자 신호 전체 | 인물 단위 유사도, 그리고 의도적으로 **다른** 경로를 고른 인물 | 인물 추천 + 닮은 점·다른 점 근거 |

- **추천은 서버에서만 계산한다.** 클라이언트는 결과와 근거만 받는다. 사용자 임베딩은 클라이언트로 내려가지 않는다.
- **공개 철회가 바로 반영되어야 한다.** 추천 캐시는 사건·인물 ID 목록으로 저장하고, **반환 직전에 공개 조건 6개로 다시 거른다.** 나이별 개수는 초기에 실시간으로 집계하고, 미리 만든 집계를 쓰게 되면 공개 상태가 바뀌는 즉시 그 집계 버전을 무효로 하고 다시 만들 때까지 실시간 집계로 응답한다 (`docs/DATABASE.md` 3.5·4.8절).
- **모든 추천에는 근거가 붙는다.** 출처가 있는 사건과 공통 분류어를 보여준다. 근거를 보여줄 수 없는 추천은 내보내지 않는다.
- **평가하거나 유도하지 않는다.** "이 사람처럼 하세요" 같은 문구를 쓰지 않고, 다른 사람의 인생을 나란히 보여주기만 한다 (PRD 원칙: "감정이 긍정으로 바뀌는 것이 목표가 아니다").
- **화면 연결:** 바늘이 멈추면(현재의 dwell 시점) 같은 나이 결과를 불러온다. 시계 화면에 결과 패널을 붙이는 것은 UX 변경이므로 디자인 승인을 받은 뒤 진행한다.
- **동의:** 사용자 데이터를 쓰는 기능(비슷한 고민, 닮은 인생)은 AI 활용 동의가 있을 때만 켠다. 같은 나이 탐색과 비교는 공개 데이터만 쓰므로 동의 없이, 로그인 없이도 동작한다.

---

## 4. 성능

### 4.1 지금 필요한 것 (현재 규모)

| 대상 | 현재 | 대응 |
| --- | --- | --- |
| 100년 시계 시각화 | [사실] SVG 하나, 점은 기록 수만큼 | 기록이 수백 개 이하라면 그대로 둔다. `layoutDots`가 O(n²)인 점만 기록해 둔다 |
| 드래그 인터랙션 | [사실] 포인터 이동마다 reducer → App 전체 렌더 | 저사양 모바일에서 프레임 저하가 확인되면 `LifeClock`을 `memo`로 감싸고 배경 톤 갱신을 rAF로 묶는다 |
| 1분 타이머 | [사실] App 전체 재렌더 | 지금은 문제가 없다 |
| 폰트 | [사실] Google Fonts 동기 CSS | `display=swap`이 이미 적용되어 있다. 출시 전에 셀프 호스팅을 검토한다(개인정보·가용성) |

### 4.2 실제 병목이 생기면 할 것

| 대상 | 신호 | 대응 |
| --- | --- | --- |
| 타임라인 다수 기록 | 기록 1,000개 이상, 스크롤 끊김 | 가상 스크롤, 연도·나이 단위로 묶기, 커서 기반 페이지네이션 (`events_person_age` 인덱스) |
| 같은 나이 탐색 | 인물 수천 명, 나이당 사건 수백 개 | 바늘이 멈췄을 때만 조회, 공개 버전의 나이 범위 GiST 인덱스. 실시간 개수 집계가 느려지면 집계 버전 방식(무효 즉시 표시, 무효인 집계는 반환하지 않음) |
| 의미 검색·추천 | 임베딩 수십만 개 | 구조 필터로 먼저 후보를 좁히고 HNSW 인덱스, 추천은 ID 목록으로 캐시하고 반환 직전 공개 조건으로 재확인 |
| 두 명 이상 비교 | 인물당 이벤트 수백 개 | 서버에서 연령 구간별로 집계한 뷰를 받고, 클라이언트는 요약만 그린다 |
| 시계 점 겹침 | 같은 각도에 점이 많음 | `layoutDots`를 정렬 + 슬라이딩 윈도우(O(n log n))로 바꾸고, 점을 묶어 개수 배지로 표시 |
| 인물 목록 조회 | 인물 수천 명 | 서버 페이지네이션, 검색은 `pg_trgm`, 목록에는 필요한 열만 select |
| 이미지 | 인물·이벤트 미디어 | Supabase Storage 이미지 변환으로 썸네일, `loading="lazy"`, 크기 고정으로 레이아웃 이동 방지 |
| 캐싱·동기화 | 다기기 사용 | TanStack Query 캐시 + `updated_at` 기반 낙관적 동시성 |
| 라우트별 번들 | 기능 증가 | 라우트 단위 `React.lazy` 분할 |

---

## 5. 운영 안정성 개요

자세한 정책은 `docs/DATABASE.md`(RLS, 백업, 삭제)와 `AGENTS.md`(에이전트 규칙)에 있다.

- **환경 분리:** `local`(Supabase CLI) / `staging`(별도 Supabase 프로젝트) / `production`. 환경마다 키가 다르고, 프로덕션 키는 배포 플랫폼의 비밀값에만 둔다.
- **환경변수:** `.env.local`(git 제외, 이미 `.gitignore`의 `*.local`에 포함)과 `.env.example`(키 이름만). 클라이언트에 노출되는 값은 `VITE_` 접두사가 붙은 공개 값뿐이다.
- **마이그레이션:** `supabase/migrations/`의 SQL 파일만 DB를 바꾼다. 대시보드에서 직접 스키마를 바꾸지 않는다.
- **모니터링:** 출시 전에 클라이언트 오류 수집(Sentry 등)을 붙이고, Edge Function은 Supabase 로그를 쓴다. 로그에 생년월일과 기록 본문을 남기지 않는다.
- **요청 제한:** Supabase Auth 기본 rate limit과 함께, 공유·추천 Edge Function에 사용자별 제한을 둔다. 기록 쓰기는 DB 트리거로 하루 개수 상한을 둔다.
- **CSP:** 정적 호스팅 헤더에 Content-Security-Policy를 설정한다 (self, Supabase 도메인, 폰트 도메인).
- **세션 토큰:** supabase-js는 기본으로 로그인 토큰을 localStorage에 저장한다. XSS가 생기면 토큰을 빼앗길 수 있으므로 CSP, 사용자 입력을 HTML로 렌더링하지 않는 규칙, 외부 스크립트 금지를 함께 지킨다. 토큰 만료 시간은 짧게 두고 갱신 토큰 순환을 켠다.
- **리전과 외부 AI:** Supabase는 서울 리전. 외부 LLM·임베딩 API 키는 `ingestion/` 워커와 Edge Function 비밀값에만 둔다. 사용자 데이터를 외부 API로 보내는 기능은 AI 활용 동의가 있을 때만 동작한다.
- **만 14세 미만:** 계정 기능은 법정대리인 동의 절차가 준비될 때까지 막는다 (`docs/DATABASE.md` 12절).
