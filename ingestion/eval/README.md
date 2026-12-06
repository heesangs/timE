# 정답셋 (gold set)

AI 추출(B2-2)의 품질을 재는 기준 데이터다. **사람이 자료를 직접 읽고 구조화한다.** AI 출력을 고쳐서 만들지 않는다 (그러면 AI의 실수가 정답에 섞인다).

- 어휘와 판정 규칙: `docs/TAXONOMY.md`
- 형식 검사: `ingestion/eval/goldset.test.ts` (`npm test`에 포함)
- 형식 예시: `examples/fictional-person.json` (허구 인물, 측정에 쓰지 않음)

## 1. 범위

- 인물 10~20명. 시대·분야·성별이 한쪽으로 몰리지 않게 고른다.
- **자료는 D9 기준을 따른다:** 퍼블릭 도메인이거나 사용 허락을 받은 자료(예: 저작권이 끝난 전기, 공식 프로필)만 쓴다. 쓰기 전에 `sources.md`에 올리고 검토를 받는다.
- 살아 있는 인물은 정답셋 첫 묶음에 넣지 않는다 (ADR-015: 작성자와 승인자가 달라야 한다).

## 2. 파일

- 인물 한 명 = 파일 하나: `people/<slug>.json` (`slug`는 영문 소문자와 `-`).
- 형식은 `examples/fictional-person.json`과 같다. 주요 필드:

| 필드 | 내용 |
| --- | --- |
| `person` | `slug`, `displayName`, `birth`·`death`(`on`, `precision`), 각각의 근거 `evidence` |
| `sources` | 이 파일에서 쓴 자료. `id`는 `sources.md`의 id와 같아야 한다 |
| `events[]` | `id`, `kind`, `eventType`, `time`(`anchor`가 `date`면 `start`·`end`, `age`면 `startAge`·`endAge`), `title`, `evidence`, 선택이면 `choice`, `terms` |
| `personTerms[]` | 인물 분류어. `evidenceEvents`에 근거 사건 id 2개 이상 |
| `evidence[]` | `source`(자료 id), `locator`(쪽·문단·타임코드), `excerpt`(300자 이하 인용), `field`(무엇의 근거인지) |

## 3. 작성 규칙

- **모든 사실에 근거를 붙인다.** 사건마다 `field: "time"` 근거가 있어야 한다. 선택의 이유·결과는 `choice.rationale`·`choice.outcome` 근거가 있어야 한다.
- **인용은 300자 이하.** 원문 전체를 붙여 넣지 않는다 (`AGENTS.md` 9절). 인용은 사실을 확인할 수 있는 가장 짧은 문장으로 한다.
- **민감 정보를 적지 않는다:** 건강·질병·사망 원인, 종교, 정치 성향, 성적 지향, 범죄 이력 (`docs/TAXONOMY.md` 5.3절).
- 날짜 정확도와 `anchor`는 `docs/TAXONOMY.md` 1절을 따른다. 자료끼리 다르면 둘 다 근거로 남기고 `note`에 어느 쪽을 골랐는지 적는다.
- 자료에 없는 사건, 선택지, 이유를 채우지 않는다. 모르면 비운다.
- 한 사람이 쓰고 다른 사람이 검토한다. 검토자는 파일의 `reviewedBy`·`reviewedAt`을 채운다.

## 4. 측정 지표 (B2-2에서 사용)

AI 추출 결과를 정답셋과 맞춰 본다. 사건은 같은 인물, 같은 사건 유형, 나이 범위가 겹치고, 제목이 같은 일을 가리키면 같은 사건으로 본다 (사람이 판정한 대응표를 함께 남긴다).

| 지표 | 정의 |
| --- | --- |
| 사건 재현율 | 정답 사건 중 AI가 찾은 비율 |
| 사건 정확도 | AI가 찾은 사건 중 정답에 있는 비율 |
| 나이 오차 | 대응된 사건의 나이 범위 중앙값 차이 (세) |
| 유형 일치율 | 대응된 사건 중 `eventType`이 같은 비율 |
| 근거 없는 주장 비율 | AI가 만든 사실 중, 인용이 원문에 없거나 사실을 뒷받침하지 않는 비율 |

승인 기준값(예: 재현율 몇 % 이상)은 첫 측정 뒤 정한다. 모델이나 프롬프트를 바꾸면 다시 재고, 기준보다 떨어지면 배포하지 않는다 (`AGENTS.md` 9절).
