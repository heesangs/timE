# CLAUDE.md

공통 규칙은 AGENTS.md를 따른다. 이 파일은 Claude Code에만 해당하는 규칙을 더한다.

@AGENTS.md

## Claude Code 전용 규칙

### 계획 먼저
- 여러 파일을 고치거나, `src/app/App.tsx`·`src/app/LifeApp.tsx`·`src/features/life-clock/model/reducer.ts`·`src/data/`·`src/domain/time/`를 고치거나, DB·저장 형식을 바꾸는 작업은 plan mode로 계획을 세우고 승인을 받은 뒤 시작한다.
- 계획에는 수정할 파일 목록, 화면 변화 여부, 검증 방법을 적는다.

### 작업 공간
- 작업은 git worktree 안에서 한다. 기본 브랜치에서 바로 작업하지 않는다.
- 커밋과 푸시는 사용자가 요청할 때만 한다.
- 다른 세션이나 Codex가 같은 파일을 작업 중일 수 있으면 먼저 사용자에게 확인한다.

### 검증
- 화면에 영향이 있는 변경은 내장 브라우저로 `npm run dev`를 띄워 직접 확인한다 (`.claude/launch.json`의 `life-clock` 설정).
- 확인한 것과 확인하지 못한 것을 구분해서 보고한다.

### 데이터
- Supabase MCP나 DB 도구가 연결되어 있어도 **production 프로젝트에는 쓰기 작업을 하지 않는다.** 읽기도 사용자가 명시적으로 요청할 때만 한다.
- 마이그레이션은 파일로만 작성하고 적용하지 않는다.

### 문서
- 아키텍처나 데이터 모델을 바꾸는 결정을 했다면 `docs/DECISIONS.md`에 ADR을 추가하자고 제안한다.
- 이 파일과 `AGENTS.md`는 사용자 승인 없이 고치지 않는다.
