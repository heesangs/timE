# AGENTS.md — AI 에이전트 공통 개발 규칙

> 대상: Claude Code, Codex 등 이 저장소를 수정하는 모든 AI 에이전트
> 상태: **초안 (검토 대기)** · 작성일 2026-12-06
> 설계 배경: `docs/ARCHITECTURE.md`, `docs/DATABASE.md`, `docs/DECISIONS.md`, `docs/TECHNICAL_ROADMAP.md`

## 0. 프로젝트 한 줄 요약

인생 시계(timE): 나이를 하루 24시간 시계로 바꿔 보여주는 웹 서비스. Vite + React 19 + TypeScript(strict) + CSS Modules. 지금은 서버 없이 localStorage에만 저장한다.

```bash
npm install
npm run dev      # 개발 서버
npm test         # Vitest
npm run lint     # oxlint
npm run build    # tsc -b && vite build
```

---

## 1. 절대 하지 말 것 (사람의 명시적 승인 없이)

1. **UI, UX, 디자인, 인터랙션, 문구를 바꾸지 않는다.** 요청받은 변경만 한다. 리팩터링 중 화면이 바뀌면 그것은 버그다.
2. **운영(production) 데이터에 접근하지 않는다.** production DB 연결 문자열, `service_role` 키, 운영 대시보드를 쓰지 않는다. 받았더라도 쓰지 말고 사람에게 알린다.
3. **DB를 직접 바꾸지 않는다.** 스키마·데이터 변경은 `supabase/migrations/`의 새 파일로만 한다. production 적용은 사람만 하고, 에이전트는 5절 조건을 지킬 때 staging에만 적용할 수 있다. 이미 병합된 마이그레이션 파일은 고치지 않는다.
4. **패키지를 추가·제거·메이저 업그레이드하지 않는다.** 필요하면 이유와 비용(번들 크기, 대안)을 적고 멈춘다.
5. **localStorage 키(`lifeclock:v1`)와 저장 형식을 호환되지 않게 바꾸지 않는다.** 바꿀 때는 이전 데이터를 옮기는 코드와 테스트가 함께 있어야 한다 (`docs/DATABASE.md` 9절).
6. **비밀값을 커밋하지 않는다.** `.env*`(`.env.example` 제외), 키, 토큰.
7. **파일을 대량으로 삭제하거나 프레임워크를 전환하지 않는다.**
8. **`main` 또는 기본 브랜치에 직접 커밋·푸시하지 않는다.** PR을 병합하지 않는다.
9. **테스트를 지우거나 `skip`해서 통과시키지 않는다.**
10. RLS 정책을 끄거나 넓히지 않는다 (`using (true)` 금지). 기본 권한 회수(`alter default privileges ... revoke`)를 되돌리지 않고, `anon`·`authenticated`에게 테이블 전체 권한, DELETE 권한, 특권 열(`kind`, `owner_profile_id`, `author_profile_id`, `draft_status`, `published_version_id`, `age_min`/`age_max`, `deleted_at`) 쓰기 권한, 다른 사람 행의 직접 SELECT를 주지 않는다 (`docs/DATABASE.md` 7절, ADR-010·014).

## 2. 아키텍처 규칙

구조는 `docs/ARCHITECTURE.md` 3.4절(Phase 1에서 적용 완료): `app/`(조립), `domain/`(순수 계산), `data/`(저장소), `features/<기능>/{ui,model}`, `shared/`(copy, lib, styles, ui). 아래 규칙 중 import 경계는 `src/architecture.test.ts`가 자동으로 검사한다.

- **도메인 계산은 순수 함수로.** React, DOM, `copy`, 저장소를 모르게 한다. 위치: `src/domain/` (나이·시각 계산은 `src/domain/time/`). 화면 문자열은 `src/shared/copy/format.ts`가 만든다.
- **사용자 문구는 `src/shared/copy/`에만.** 컴포넌트·도메인에 한국어 문자열을 하드코딩하지 않는다.
- **저장소 접근은 `src/data/`에서만.** 화면 쪽(`app/`)은 `src/data/repositories.ts`의 `LifeRepository`와 그 구현(지금은 `src/data/local/LocalLifeRepository.ts`)만 쓴다. `storage.ts`·스키마를 `data/` 밖에서 import하지 않는다. 컴포넌트에서 `localStorage`나 Supabase 클라이언트를 직접 호출하지 않는다.
- **화면 상태 전이는 `src/features/life-clock/model/reducer.ts`가 유일한 기준이다.** 새 전이를 추가하면 reducer와 테스트를 함께 고친다.
- **feature끼리 직접 import하지 않는다.** 공유가 필요하면 `shared/`나 `domain/`으로 올리고, 여러 feature를 엮는 일은 `app/`에서 한다.
- **디자인 토큰은 `src/shared/styles/tokens.css`를 쓴다.** 배경 톤 색의 원천은 `src/features/life-clock/model/tone.ts`다. 새 색·간격을 하드코딩하지 않는다.
- **접근성 유지:** `role="slider"`, `aria-*`, 키보드 조작(←→ 1세, Shift 5세), `prefers-reduced-motion`.
- 과도한 추상화를 하지 않는다. 쓰는 곳이 하나뿐인 인터페이스·팩토리는 만들지 않는다.

## 3. 기능별 수정 범위

작업을 시작하기 전에 수정할 파일 목록을 정하고, 범위 밖 파일은 고치지 않는다. 범위 밖 수정이 필요하면 멈추고 알린다.

| 기능 | 현재 파일 |
| --- | --- |
| 시계·드래그 | `src/features/life-clock/ui/LifeClock.tsx`, `src/features/life-clock/model/`(`geometry.ts`, `useBezelDrag.ts`, `useAnimatedAngle.ts`, `useKeyStep.ts`, `useEntrySweep.ts`), `src/domain/time/` |
| 상단 나이 표시 | `src/features/life-clock/ui/AgeReadout.tsx`, `src/shared/copy/format.ts` |
| 기록(점) | `src/features/traces/ui/`(`QuestionCard.tsx`, `DotFlight.tsx`), `src/features/life-clock/model/`(`dots.ts`, `useDotTooltip.ts`), `src/app/useTraceSubmit.ts` |
| 관점 질문 | `src/features/reflection/` (`ui/GuideCaption.tsx`, `ui/ReflectionCard.tsx`, `model/useFirstReaction.ts`, `model/useReflectionFlow.ts`) |
| 설정·초기화·기록 옮기기 | `src/features/settings/ui/SettingsSheet.tsx`, `src/app/useSettings.ts`, `src/data/schemas/exportBundle.ts`, `src/shared/lib/download.ts` |
| DB 마이그레이션 (Supabase) | `supabase/migrations/`(새 파일만, 병합된 파일 수정 금지), `supabase/tests/`(pgTAP), `supabase/config.toml`, `scripts/gen-age-range-sql.mjs` |
| 알림(토스트) | `src/shared/ui/Toast.tsx`, `src/shared/lib/useToast.ts` (임시 모양, 디자인 컴포넌트로 바꿀 예정) |
| 첫 화면 | `src/features/onboarding/ui/` (`OnboardingForm.tsx`, `IntroClock.tsx`) |
| 배경 톤 | `src/features/life-clock/model/tone.ts`, `useBackgroundTone.ts`, `src/shared/styles/tokens.css` |
| 저장 | `src/data/`(`repositories.ts`, `local/LocalLifeRepository.ts`, `local/storage.ts`, `local/migrate.ts`, `local/v1.ts`, `schemas/selfLife.ts`), `src/domain/types.ts`, `src/app/useLifeData.ts`, `src/app/App.tsx`(첫 로드) |
| 공통 조율 | `src/app/LifeApp.tsx`, `src/app/BottomPanel.tsx`, `src/features/life-clock/model/reducer.ts` — **충돌이 잦은 파일. 두 에이전트가 동시에 고치지 않는다** |

## 4. 테스트와 검증

변경을 마쳤다고 말하기 전에 반드시:

1. `npm test` 통과
2. `npm run lint` 새 경고 없음
3. `npm run build` 통과
4. 화면에 영향이 있으면 `npm run dev`로 브라우저에서 아래 7절 회귀 체크리스트 중 관련 항목을 직접 확인

PR마다 CI(`.github/workflows/ci.yml`)가 1~3을 같은 순서로 돌린다 (lint는 `--deny-warnings`라 경고도 실패). CI가 실패한 PR은 병합하지 않는다.

테스트 작성 기준:
- 도메인 계산(`lib/`, `domain/`)과 reducer를 고치면 **반드시** 테스트를 추가하거나 고친다.
- 저장 형식이나 마이그레이션을 고치면 이전 형식 샘플로 변환 테스트를 쓴다.
- GRANT, RLS 정책, 함수, 트리거를 고치면 `docs/DATABASE.md` 7.6절의 정책 테스트를 모두 통과시킨다. 핵심: 남의 행 직접 SELECT 불가(공개 행 포함), 서비스 역할(editor·reviewer·admin)도 다른 사용자의 self 데이터 접근 불가, 가입 시 역할 지정 불가·자기 역할 승격 불가, 특권 열 변경 불가, 직접 DELETE 불가, 공개 함수는 공개 조건 6개 중 하나라도 어긋나면 결과 없음, 수정 중에도 이전 공개 버전 유지, 철회·삭제·정정 요청 즉시 검색·추천·집계에서 제외, 공개 self 시계는 정수 나이만(출생 연도는 사용자가 켰을 때만).
- 다른 사람의 데이터를 읽는 새 경로는 반환 열이 고정된 `security definer` 함수로만 만든다. 함수는 `set search_path = ''`로 고정하고 이름에 스키마를 붙이며, `EXECUTE`는 필요한 DB 역할에만 준다. 특권 함수는 안에서 `private.has_role(auth.uid(), ...)`로 서비스 역할을 확인하고 감사 로그를 남긴다.
- 뷰와 materialized view에는 RLS가 적용되지 않는다. 공개 경로로 쓰지 않는다. 미리 만든 집계·캐시는 공개 상태가 바뀌면 즉시 무효로 하고, 무효인 결과를 반환하지 않는다.
- 나이 계산(`computeAgeRange`)을 고치면 DB 함수와 `src/domain/time/`이 같은 테스트 사례를 통과해야 한다.
- 버그를 고치면 그 버그를 재현하는 테스트를 먼저 쓴다.
- 실패한 테스트는 숨기지 말고 출력과 함께 보고한다.

## 5. DB 변경 절차 (Supabase 도입 후)

1. `supabase/migrations/<timestamp>_<설명>.sql` 새 파일 작성 (기존 파일 수정 금지)
2. 로컬에서 `supabase db reset`으로 처음부터 적용되는지 확인
3. RLS 정책 테스트 통과
4. PR 설명에 적는다: 바뀌는 테이블·열, 되돌리는 방법, 데이터 손실 가능성, 잠금 시간 예상
5. **사람이 리뷰하고 staging → production 순서로 적용한다.** production에는 사람만 적용한다. 에이전트는 다음을 모두 지킬 때 **staging에만** 적용할 수 있다 (ADR-009).
   - 기본 브랜치에 병합된 마이그레이션만 `supabase db push`로 적용한다. SQL을 직접 실행해 스키마나 데이터를 바꾸지 않는다.
   - 연결한 프로젝트 ref가 사용자가 staging이라고 알려 준 ref와 같은지 확인하고(공개 저장소라 ref는 문서에 적지 않는다), `--dry-run` 목록을 먼저 본다. 다르면 멈춘다.
   - DB 비밀번호와 `service_role` 키를 요청하거나 쓰지 않는다 (CLI의 임시 로그인 역할을 쓴다).
   - 실패하면 고쳐서 다시 시도하지 말고 사람에게 알린다. 끝나면 `supabase unlink`로 연결을 끊고 결과를 보고한다.
6. 열 삭제·타입 변경은 "추가 → 이관 → 제거" 세 단계 PR로 나눈다.

## 6. Git, 브랜치, Worktree

- 작업마다 브랜치 하나: `feat/…`, `fix/…`, `refactor/…`, `docs/…`, `chore/…`
- 여러 에이전트가 동시에 작업할 때는 **각자 git worktree**를 쓴다. 같은 worktree에서 두 에이전트가 작업하지 않는다.
- 공유 stash를 쓰지 않는다 (`git stash` 대신 임시 WIP 커밋).
- 커밋 하나에 하나의 의도. **파일 이동과 로직 변경을 한 커밋에 섞지 않는다.**
- 커밋 메시지는 한국어로, 무엇을 왜 바꿨는지 적는다.
- PR 설명: 변경 요약, 수정 파일 범위, 테스트 결과, 화면 변화 여부(있으면 스크린샷), 위험 요소.
- 모든 PR은 사람이 리뷰하고 병합한다. 에이전트끼리 서로 승인하지 않는다.

## 7. 회귀 체크리스트 (핵심 경험)

구조 정리나 공통 파일(`app/App.tsx`, `app/LifeApp.tsx`, `reducer.ts`, `domain/time/`, `data/`)을 고친 뒤 확인한다.

- [ ] 생년월일 입력 → 시계가 내 시각을 표시 (50세 = 오후 12:00, 25세 = 오전 6:00)
- [ ] 새로고침하면 첫 화면을 건너뛰고 바늘이 00:00에서 현재로 돈다
- [ ] 베젤 드래그로 바늘이 끊김 없이 돌고, 360°↔0° 경계에서 튀지 않는다
- [ ] 과거·미래에서 손을 떼면 0.5초 뒤 해당 질문 카드가 뜬다
- [ ] 기록을 제출하면 점으로 날아가 박히고, 새로고침 뒤에도 남아 있다
- [ ] 바늘이 점을 지나면 툴팁이 뜬다
- [ ] [현재로 돌아가기] → 관점 질문 → 첫 반응과 비교 표시, 세션당 한 번만
- [ ] 배경 톤이 시각에 따라 바뀌고, 어두울 때 글자가 읽힌다
- [ ] 키보드 ← → / Shift+← → 로 바늘 이동
- [ ] 설정: 기준 수명 100/80 전환, 생년월일 재설정, 모든 기록 지우기
- [ ] `prefers-reduced-motion`에서도 모든 흐름이 동작
- [ ] 기존 `lifeclock:v1`·`lifeclock:v2` 데이터가 있는 브라우저에서 기록이 그대로 보인다 (v1만 있으면 v2로 옮겨지고 v1은 남는다)

## 8. 보안과 개인정보

- 생년월일, 기록 본문, 이메일을 로그·오류 리포트·분석 이벤트에 넣지 않는다.
- 사용자 입력을 HTML로 렌더링하지 않는다 (`dangerouslySetInnerHTML` 금지).
- 클라이언트에서는 `VITE_` 접두사가 붙은 공개 값만 읽는다.
- 외부 스크립트·폰트·트래커를 추가하지 않는다 (승인 필요).

## 9. 인물 데이터와 AI 파이프라인 (`ingestion/`)

인물 데이터는 서비스의 지식 자산이다. 설계: `docs/ARCHITECTURE.md` 3.9·3.10절, `docs/DATABASE.md` 4절.

- **AI 추출 결과는 작업본(`draft_status='ai_extracted'`)으로만 쓴다.** 승인해 공개 버전을 만드는 것은 사람(reviewer)이 승인 함수로만 한다. 에이전트는 검토 상태를 올리거나 `published_version_id`를 건드리지 않는다.
- **근거 없는 사실을 만들지 않는다.** 모든 사실은 `claims`에 출처 문서·위치·짧은 인용과 함께 남긴다. 에이전트가 직접 인물 정보를 "알고 있는 대로" 입력하지 않는다.
- **원문을 저장하지 않는다.** `retention='licensed_full'`로 확인된 자료가 아니면 원문 전체를 DB·저장소·로그·테스트 픽스처에 넣지 않는다. 인용은 300자 이하.
- **민감 정보를 추출하지 않는다:** 건강, 종교, 정치 성향, 성적 지향, 범죄 이력.
- **사람이 쓰고 검토하는 공개 인물 자료**는 `docs/EDITORIAL_GUIDE.md`(작성)와 `docs/REVIEW_CHECKLIST.md`(검토)를 따른다. 사람이 쓰는 민감 정보의 조건부 허용은 ADR-017이 승인될 때까지 적용하지 않는다.
- **프롬프트·모델을 바꾸면** `ingestion/eval/` 정답셋으로 다시 측정하고, 결과를 PR에 적는다. 기준보다 떨어지면 병합하지 않는다.
- **외부 AI API 키**는 `ingestion/` 워커와 Edge Function 비밀값에만 둔다. 클라이언트 코드에 두지 않는다.
- **사용자 데이터**는 AI 활용 동의(`ai_consents`)가 있을 때만 분석에 쓴다. 사용자 데이터를 정답셋·테스트·프롬프트 예시에 쓰지 않는다.
- **추천 문구는 평가하거나 유도하지 않는다.** 근거(출처가 있는 사건)를 보여줄 수 없는 추천은 내보내지 않는다.

## 10. 막혔을 때

요구사항이 이 문서나 `docs/`와 충돌하면 추측해서 진행하지 말고 멈춘 뒤, 충돌 내용과 선택지를 사람에게 묻는다.
