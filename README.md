# 인생 시계 (timE)

나이를 하루 24시간 시계로 바꿔 보여주고, 시곗바늘을 돌려 과거와 미래를 오가며 '지금'을 다른 눈으로 다시 보게 하는 웹 서비스. (인생 100년 = 24시간, 50세 = 낮 12:00)

## 실행

```bash
npm install
npm run dev     # 개발 서버
npm test        # 계산 함수 테스트 (Vitest)
npm run build   # 정적 빌드 (dist/)
```

### 로컬 DB (Supabase)

아직 앱은 DB를 쓰지 않는다. 마이그레이션과 정책 테스트를 확인할 때만 필요하다. Docker와 [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started)가 있어야 한다.

```bash
npm run db:start   # 로컬 Supabase 시작 (처음에는 이미지 내려받기에 몇 분 걸림)
npm run db:reset   # supabase/migrations를 빈 DB에 처음부터 적용
npm run db:test    # supabase/tests의 pgTAP 테스트
npm run db:stop    # 멈추기
```

원격 프로젝트(staging·production)에는 에이전트가 연결하거나 적용하지 않는다. 마이그레이션 적용은 사람이 한다 (`AGENTS.md` 5절).

## 구조

- `src/lib/lifeClock.ts` — 나이 ↔ 분 ↔ 각도 변환, 과거/미래 판정, Delta, 라벨 (순수 함수)
- `src/lib/tone.ts` — 시각에 따른 배경 톤 보간, 밝기 기준 전경색 전환
- `src/lib/storage.ts` — `localStorage` 키 `lifeclock:v1` 읽기/쓰기/초기화
- `src/lib/copy.ts` — 모든 한국어 문구
- `src/reducer.ts` — 6개 화면 상태 전이
- `src/components/` — 화면 컴포넌트 (props만으로 동작)
- `src/hooks/` — 베젤 드래그, 멈춤(dwell) 판정

## 설정

시계 화면 오른쪽 위 톱니바퀴에서 바꿀 수 있다.

- 기준 수명: 100년 또는 80년. 이 나이가 시계의 24:00이 된다. 이미 지난 수명은 고를 수 없다.
- 생년월일: 나이를 다시 설정한다. 남긴 기록은 그대로 둔다.
- 모든 기록 지우기: 처음 화면으로 돌아간다.

외부 런타임 의존성은 React/ReactDOM뿐이다. 첫 화면 제목 글꼴(Gowun Batang)만 Google Fonts에서 불러오고, 실패하면 시스템 명조체로 대신한다. 저장은 브라우저 로컬에만 한다.
