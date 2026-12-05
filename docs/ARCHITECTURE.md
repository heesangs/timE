# ARCHITECTURE — 시스템 구조와 책임 분리

> 상태: **초안 (검토 대기)** · 작성일 2026-12-06 · 기준 커밋 `9219b2f`
> 이 문서는 진단과 설계만 담는다. 여기 적힌 목표 구조는 아직 코드에 반영되지 않았다.
> 표기: **[사실]** 코드에서 직접 확인한 내용 / **[추론]** 확인한 사실에서 판단한 내용

---

## 1. 서비스 범위

| 기능 | 상태 |
| --- | --- |
| 생년월일 기반 인생 시계 (100년/80년 = 24시간) | 구현됨 |
| 과거 기억·미래 바람 한 줄 기록 (시계 테두리의 점) | 구현됨 (추가만 가능, 편집·개별 삭제 없음) |
| 탐색 전후 관점 질문과 비교 | 구현됨 |
| 기준 수명 변경, 생년월일 재설정, 전체 초기화 | 구현됨 |
| 시간·나이 기반 타임라인 탐색 | 미구현 |
| 위인·인플루언서·크리에이터 인생 탐색 | 미구현 |
| 닮은꼴 인물 추천 | 미구현 |
| 계정, 다기기 동기화 | 미구현 |
| 공유, 팔로우, 인물 연결, 커뮤니티 | 미구현 |

---

## 2. 현재 구조 (As-Is)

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
├── components/             # 13개 화면 컴포넌트 + CSS Module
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
| A5 | 데이터 모델이 "나이"만 안다 | [사실] `Trace.age`(소수 1자리)만 있고, 사건 날짜·날짜 정확도·발생일과 작성일의 구분이 없다 (`src/types.ts`) | 타임라인, 인물 비교, 기준 수명 변경 시 정확도가 떨어진다 |
| A6 | 스키마를 마이그레이션할 수 없다 | [사실] `parseAppData`는 version이 다르면 `null`을 반환하고, `loadAppData`가 키를 지운다 (`src/lib/storage.ts`) | v2를 도입하면 **기존 사용자 기록이 조용히 사라진다** |
| A7 | 저장 실패를 알리지 않는다 | [사실] `saveAppData`가 예외를 무시한다 | 용량이 부족하면 기록이 사라져도 사용자가 모른다 |
| A8 | 데이터를 내보내거나 개별 삭제할 수 없다 | [사실] 전체 초기화만 있다 (`App.tsx`의 `onReset`) | 개인정보 권리(삭제·내보내기)를 지원하기 전에 필요하다 |
| A9 | 테스트 범위가 좁다 | [사실] 테스트 파일은 `src/lib/lifeClock.test.ts` 하나뿐이고 reducer·컴포넌트 테스트는 없다 | 구조를 정리하면서 회귀를 놓칠 수 있다 |
| A10 | 린트 경고 1건 | [사실] `src/App.tsx:230` 렌더 중 `new Date()` 호출 (oxlint `react(purity)`) | 동작에는 문제가 없지만 규칙상 부적합하다 |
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
│   people · timeline · compare · sharing · auth         │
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
```

### 3.3 의존성 규칙

1. `domain/`은 아무것도 import하지 않는다 (타입 제외). React, DOM, `copy`, Supabase를 몰라야 한다.
2. `data/`는 `domain/`만 import한다. UI를 모른다.
3. `features/X`는 `domain/`, `data/`의 **인터페이스**, `shared/`만 import한다. **다른 feature를 직접 import하지 않는다.** 함께 써야 하면 `app/`에서 조립하거나 `shared/`로 올린다.
4. 각 feature는 `index.ts`로 공개 API만 내보낸다. 다른 곳에서 내부 파일 경로로 import하지 않는다.
5. 서버 전용 코드(`supabase/functions/`)는 `src/`를 import하지 않는다. 공통으로 쓰는 계산은 `src/domain/`을 순수 TS로 유지해 Deno에서 복사하거나 공유 패키지로 뺀다(필요해질 때).
6. `service_role` 키는 `supabase/functions/` 환경변수에만 둔다. `src/`에서는 `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`만 읽는다.

규칙은 처음에는 리뷰로 지키고, Phase 1에서 oxlint `no-restricted-imports` 또는 간단한 스크립트로 검사를 자동화한다.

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
                                     │   ├── people/          # Phase 4
                                     │   ├── timeline/        # Phase 4
                                     │   ├── compare/         # Phase 4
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
                                     └── functions/
```

옮길 때는 **파일 이동과 로직 변경을 한 커밋에 섞지 않는다.** 이동 커밋은 import 경로만 바꾸고, 테스트와 빌드 결과가 바뀌지 않아야 한다.

### 3.5 데이터 접근 계층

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
```

- 비로그인 사용자는 `LocalLifeRepository`(localStorage), 로그인 사용자는 `SupabaseLifeRepository`를 쓴다. UI는 어느 쪽인지 모른다.
- 처음 로그인하면 로컬 데이터를 서버로 한 번 옮기는 `importFromLocal`을 실행한다 (`docs/DATABASE.md` 8절).
- 비동기 인터페이스로 바꾸는 시점은 Phase 2다. 그 전까지 로컬 구현은 동기 함수를 `Promise`로 감싸기만 한다.
- 서버 상태 캐시(TanStack Query 등)는 Phase 3에서 실제로 서버 호출이 생길 때 도입을 검토한다. 지금은 넣지 않는다.

### 3.6 클라이언트와 서버의 경계

| 작업 | 위치 | 이유 |
| --- | --- | --- |
| 내 기록 CRUD, 공개 인물 조회 | 클라이언트 → Supabase (RLS) | 정책으로 보호되고, 별도 서버가 필요 없다 |
| 시계·나이·각도 계산 | 클라이언트 `domain/time` | 파생 데이터라 저장하지 않는다 |
| 공유 링크 발급·조회 | Edge Function | 토큰 생성과 범위 확인에 특권이 필요하다 |
| 닮은꼴 인물 추천 | Edge Function (+ SQL 함수) | 다른 사용자 데이터를 집계하므로 RLS 밖에서 계산하고 결과만 돌려준다 |
| 위인 데이터 등록·검증 | 관리자 전용 (Edge Function 또는 Studio) | 일반 사용자에게 쓰기 권한을 주지 않는다 |
| 계정 삭제·전체 내보내기 | Edge Function | Storage 파일까지 함께 처리해야 한다 |

### 3.7 입력 검증

- **[사실]** 지금은 `src/lib/storage.ts`의 수작업 타입 가드로 검증한다.
- **제안:** Phase 2에서 `zod`를 도입해 `src/data/schemas/`에 스키마를 두고, 타입을 `z.infer`로 만든다. 같은 스키마를 localStorage 파싱, 폼 검증, Supabase 응답 검증, Edge Function 입력 검증에 쓴다.
  - 비용: 번들 약 13KB(gzip), 런타임 의존성 1개 추가. "React 외 런타임 의존성 없음" 원칙(PRD 9절)을 바꾸므로 승인이 필요하다 (`docs/DECISIONS.md` ADR-007).
  - 대안: 지금처럼 수작업 가드를 유지한다. 엔티티가 3개 이하일 때는 이쪽이 낫다.
- DB에도 같은 규칙을 제약조건(`check`, `not null`, 길이)으로 한 번 더 건다. 클라이언트 검증만 믿지 않는다.

### 3.8 디자인 시스템 연결

- 디자인 시스템은 나중에 제공될 예정이다. 지금은 `src/styles/tokens.css`를 유일한 토큰 원천으로 두고, `tone.ts`가 같은 값을 쓰는 중복(A4)은 "한쪽에서 생성"하는 방식으로 정리한다 (예: `tone.ts`가 원천이 되고, 앱 시작 시 CSS 변수를 주입).
- 공통 UI 프리미티브(`Button`, `Sheet`, `Card`, `Chip`)를 `src/shared/ui/`에 만들 때 **현재 화면의 모양과 동작을 바꾸지 않는다.** 디자인 시스템이 들어오면 이 프리미티브의 내부만 교체한다.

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
| 타임라인 다수 기록 | 기록 1,000개 이상, 스크롤 끊김 | 가상 스크롤, 연도 단위로 묶기, 커서 기반 페이지네이션 (`occurred_on` 인덱스) |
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
