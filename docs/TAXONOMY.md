# TAXONOMY — 나이 축·사건 유형·분류 어휘 (v1)

> 상태: **승인** (2026-12-19) · 작성일 2026-12-06 · 로드맵 B1
> 기계가 읽는 원본: `ingestion/taxonomy/v1.json`. 이 문서의 표와 원본은 `ingestion/eval/goldset.test.ts`가 같은지 검사한다.
> 관련: `docs/DATABASE.md` 3절(나이 축)·4절(AI 구조화 모델), `docs/ARCHITECTURE.md` 3.9절(파이프라인)
> 작성·검토 규칙: `docs/EDITORIAL_GUIDE.md`(작성 가이드), `docs/REVIEW_CHECKLIST.md`(검토 체크리스트)

이 문서는 인물 자료를 구조화하는 사람(편집자·검토자)과 AI 추출 프롬프트가 함께 쓰는 기준이다. 같은 나이 탐색(B3)과 추천(Phase 5)은 여기서 정한 이름으로만 사건을 찾고 묶는다.

이름·부모를 바꾸거나 지우려면 새 버전이 필요하다 (6절).

---

## 1. 나이 축 규칙

계산 규칙은 `docs/DATABASE.md` 3.2절과 `src/domain/time/ageRange.ts`가 기준이다. 여기서는 **자료의 표현을 어떤 값으로 적을지**를 정한다.

### 1.1 날짜 정확도 (`precision`)

| 자료의 표현 | 적는 값 | `precision` |
| --- | --- | --- |
| "1914년 3월 2일" | `1914-03-02` | `day` |
| "1914년 3월", "1914년 3월 초" | `1914-03-01` | `month` |
| "1914년", "1914년 여름", "1914년 무렵" | `1914-01-01` | `year` |
| "1910년대", "1910년대 초" | `1910-01-01` | `decade` |

- 계절, 초·중·말, "무렵"은 한 단계 위 정확도로 내린다. 범위를 좁혀 적지 않는다.
- 자료끼리 날짜가 다르면 claim을 따로 남기고 검토자가 하나를 고른다 (`docs/DATABASE.md` 4.4절).
- "약 1914년"처럼 연도도 불확실하면 `decade`로 적는다.

### 1.2 기준 (`anchor`)

- 인물 사건은 원칙적으로 `anchor='date'`다. 날짜가 사실이고 나이는 계산한다.
- **자료에 나이만 있고 날짜가 없으면**("서른다섯에 ~했다") 인물 사건도 `anchor='age'`로 적고, 그 나이를 말한 문장을 근거 claim으로 남긴다. 생년월일에서 날짜를 거꾸로 계산해 만들지 않는다. (2026-12-19 승인. DB 제약 `events_anchor_fields`는 이미 인물 사건의 `anchor='age'`를 허용한다.)
- 자료에 날짜와 나이가 모두 있고 서로 맞지 않으면 날짜를 쓰고, 나이 claim은 따로 남긴다.

### 1.3 기간 사건

- 시작과 끝이 있는 경험(유학, 재직, 해외 체류)은 `end_*`를 적는다. 끝을 모르면 기간 사건으로 만들지 않고 시작만 적는다.
- 사망은 Person의 `death_on`·`death_precision`에 적는다. 사망 사건을 따로 만들 때는 `milestone`이고, 사망 원인은 적지 않는다 (5.3절).

---

## 2. 사건 유형 (`event_type`)

| 유형 | 이름 | 정의 | 허용 `kind` |
| --- | --- | --- | --- |
| `turning_point` | 전환점 | 이후의 삶의 방향이 눈에 띄게 바뀐 사건. 자료가 그 변화를 직접 서술해야 한다 | past, plan |
| `choice` | 중요한 선택 | 둘 이상의 길 가운데 하나를 고른 사건. 선택지와 고른 것이 자료에 있어야 한다 | past, plan |
| `loss` | 상실 | 사람, 관계, 자리, 재산, 기회를 잃은 사건 | past |
| `failure` | 실패·좌절 | 목표를 이루지 못했거나 시도가 무산된 사건 | past |
| `achievement` | 성취 | 목표를 이루거나 결과물을 완성하거나 인정을 받은 사건 | past, plan |
| `challenge` | 도전 | 결과가 불확실한 일을 시작하거나 맞선 사건 | past, plan |
| `milestone` | 이정표 | 대부분의 삶에 있는 경계 사건: 출생, 입학·졸업, 첫 일, 결혼, 이사, 은퇴, 사망 | past, plan |
| `period` | 기간 경험 | 기간 자체가 경험인 것: 유학, 재직, 군 복무, 해외 체류. 다른 유형이 맞지 않을 때만 | past, plan |
| `memory` | 사용자 기억 | 사용자 본인 기록 전용 (v1 past). 인물 사건에는 쓰지 않는다 | past |
| `wish` | 사용자 바람 | 사용자 본인 기록 전용 (v1 future). 인물 사건에는 쓰지 않는다 | plan |

### 2.1 판정 규칙

- **한 사건에는 주 유형 하나만** 붙인다. 여러 유형에 해당하면 아래 우선순위에서 앞선 것을 고른다.

  `turning_point` > `choice` > `loss` > `failure` > `achievement` > `challenge` > `milestone` > `period`

  - 예: 직장을 그만두고 다른 도시로 떠난 선택이 이후 삶을 바꿨다고 자료가 말하면 `turning_point`다. 선택지와 이유는 `event_choices`에 남긴다 (3절).
  - 예: 처음 낸 책이 상을 받았다면 `achievement`이고, 첫 출간 자체를 따로 적으려면 사건을 둘로 나눈다.
- `turning_point`는 **자료가 그 뒤의 변화를 서술할 때만** 쓴다. 추출하는 쪽이 "이게 전환점이었을 것"이라고 판단하지 않는다.
- `choice`는 선택지가 자료에 둘 이상 나올 때만 쓴다. 고른 것만 나오면 그 결과에 맞는 다른 유형을 쓴다.
- `period`는 다른 유형이 맞지 않을 때만 쓴다. 다른 유형도 `end_*`로 기간을 가질 수 있다.
- `memory`·`wish`는 사용자 본인 기록 전용이다 (v1의 past·future). 인물 사건에 쓰지 않는다. 지금 DB 제약은 이것을 막지 않으므로, B0-2에서 `kind='self'`인 Person의 사건에만 허용하는 트리거 검사를 추가한다.
- `kind='plan'`은 인물이 **그 시점에 밝힌 계획**이다(예: 일기에 쓴 다음 해 계획). 실제로 이뤄졌는지는 별도 사건으로 적는다.

---

## 3. 선택 (`event_choices`)

- `event_type`이 `choice` 또는 `turning_point`인 사건에만 둔다.
- **선택지는 자료에 나온 것만** 적는다. 고르지 않은 길을 추측해 만들지 않는다.
- `rationale`(이유)과 `outcome`(결과)은 각각 근거 claim이 있어야 한다. 근거가 없으면 비워 둔다.
- 결과는 자료가 그 선택과 직접 연결해 말한 것만 적는다.

---

## 4. 분류어 (`taxonomy_terms`)

- 다섯 facet의 **통제 어휘**다. 자유 태그는 쓰지 않는다 (`docs/DATABASE.md` 4.3절).
- 이름은 `facet:slug`로 부른다. 같은 slug가 다른 facet에 있을 수 있다 (예: `value:achievement`와 `event_type` `achievement`, `value:recognition`과 `theme:recognition`).
- 부모-자식은 2단계까지만 둔다. 자식에 연결하면 검색할 때 부모로도 찾힌다.
- 아래 목록은 2026-12-19에 승인했다. 이름(라벨)은 서비스 화면과 추천 근거에 그대로 보일 수 있다.
- DB에는 시드 마이그레이션(`supabase/migrations/20261219120000_taxonomy_seed_v1.sql`)으로 넣는다. `scripts/gen-taxonomy-sql.mjs`가 원본에서 만든다.

### 4.1 가치관 (`value`) — 무엇을 중히 여기는가

| 분류어 | 이름 | 정의 | 부모 |
| --- | --- | --- | --- |
| `value:freedom` | 자유 | 스스로 고르고 얽매이지 않는 것을 중히 여김 |  |
| `value:independence` | 자립 | 남에게 기대지 않고 제 힘으로 서는 것 | `value:freedom` 자유 |
| `value:security` | 안정 | 예측할 수 있고 흔들리지 않는 삶을 중히 여김 |  |
| `value:family` | 가족 | 가족과의 유대와 책임을 중히 여김 |  |
| `value:relationships` | 관계 | 사람들과 함께하고 연결되는 것을 중히 여김 |  |
| `value:achievement` | 성취 | 목표를 이루고 결과를 내는 것을 중히 여김 |  |
| `value:recognition` | 인정 | 다른 사람에게 인정받고 평가받는 것을 중히 여김 | `value:achievement` 성취 |
| `value:growth` | 성장 | 어제보다 나아지는 것을 중히 여김 |  |
| `value:learning` | 배움 | 새로 알고 익히는 것 자체를 중히 여김 | `value:growth` 성장 |
| `value:contribution` | 기여 | 다른 사람이나 공동체에 보탬이 되는 것을 중히 여김 |  |
| `value:fairness` | 공정 | 옳고 공평한 것을 중히 여김 |  |
| `value:creativity` | 창의 | 새로운 것을 만들고 표현하는 것을 중히 여김 |  |
| `value:integrity` | 원칙 | 말과 행동을 일치시키고 원칙을 지키는 것을 중히 여김 |  |
| `value:balance` | 여유·균형 | 일과 쉼, 나와 타인 사이의 균형을 중히 여김 |  |
| `value:wellbeing` | 돌보는 삶 | 몸과 마음을 돌보는 생활 방식을 중히 여김. 건강 상태 정보가 아니다 | `value:balance` 여유·균형 |

### 4.2 고민 (`concern`) — 그 시기에 무엇을 고민했는가

| 분류어 | 이름 | 정의 | 부모 |
| --- | --- | --- | --- |
| `concern:career-direction` | 진로 | 무엇을 하며 살지 정하지 못함 |  |
| `concern:career-change` | 일을 바꿀지 | 지금 하는 일을 계속할지 바꿀지 망설임 | `concern:career-direction` 진로 |
| `concern:livelihood` | 생계 | 먹고사는 문제, 경제적 어려움 |  |
| `concern:relationship-conflict` | 관계 갈등 | 가까운 사람과의 다툼이나 멀어짐 |  |
| `concern:family-duty` | 가족에 대한 책임 | 부양, 돌봄, 가족의 기대 |  |
| `concern:self-doubt` | 자기 의심 | 내가 해낼 수 있을지, 맞는 길인지 의심함 |  |
| `concern:uncertain-future` | 불확실한 앞날 | 앞으로 어떻게 될지 알 수 없어 불안함 |  |
| `concern:timing` | 늦었다는 느낌 | 나이나 시기 때문에 늦었다고 느낌 |  |
| `concern:fear-of-failure` | 실패에 대한 두려움 | 실패할까 봐 시작하거나 계속하기를 망설임 |  |
| `concern:work-life-balance` | 일과 삶의 균형 | 일이 삶의 다른 부분을 밀어냄 |  |
| `concern:loneliness` | 외로움 | 곁에 사람이 없거나 이해받지 못한다고 느낌 |  |
| `concern:lack-of-recognition` | 인정받지 못함 | 노력이나 결과가 알려지지 않거나 평가받지 못함 |  |
| `concern:identity` | 나다움 | 내가 누구인지, 무엇을 원하는지 모름 |  |
| `concern:leaving-or-staying` | 떠날지 머물지 | 사는 곳이나 속한 곳을 떠날지 망설임 |  |

### 4.3 성향 (`trait`) — 어떻게 행동하는 사람인가

| 분류어 | 이름 | 정의 | 부모 |
| --- | --- | --- | --- |
| `trait:persistent` | 끈기 | 어려워도 오래 붙잡고 계속함 |  |
| `trait:curious` | 호기심 | 모르는 것을 알고 싶어 하고 찾아 나섬 |  |
| `trait:bold` | 대담함 | 위험이 있어도 과감하게 나섬 |  |
| `trait:cautious` | 신중함 | 충분히 따져 본 뒤 움직임 |  |
| `trait:independent-minded` | 독립심 | 남의 기준보다 자기 판단을 따름 |  |
| `trait:collaborative` | 협력 | 다른 사람과 함께 일을 이룸 |  |
| `trait:reflective` | 성찰 | 자기 경험을 돌아보고 기록함 |  |
| `trait:adaptable` | 적응력 | 바뀐 환경에 맞춰 방식을 바꿈 |  |
| `trait:ambitious` | 큰 포부 | 크고 높은 목표를 세움 |  |
| `trait:empathetic` | 공감 | 다른 사람의 처지를 헤아림 |  |
| `trait:disciplined` | 성실 | 정한 일을 꾸준히 규칙적으로 함 |  |
| `trait:playful` | 유쾌함 | 일과 삶에 놀이와 유머를 들임 |  |

### 4.4 경험 주제 (`theme`) — 어떤 종류의 경험인가

| 분류어 | 이름 | 정의 | 부모 |
| --- | --- | --- | --- |
| `theme:education` | 배움의 시기 | 학교, 수련, 독학 등 배우는 데 집중한 경험 |  |
| `theme:first-work` | 첫 일 | 처음으로 일을 시작한 경험 |  |
| `theme:career-shift` | 진로 전환 | 하던 일에서 다른 일로 옮긴 경험 |  |
| `theme:founding` | 창업·시작 | 단체, 회사, 활동을 새로 세운 경험 |  |
| `theme:creative-work` | 창작 | 작품이나 결과물을 만든 경험 |  |
| `theme:migration` | 떠남·이주 | 살던 곳을 떠나 다른 곳에 자리 잡은 경험 |  |
| `theme:family-life` | 가족을 이룸 | 결혼, 동거, 자녀 등 가족을 꾸린 경험 |  |
| `theme:parenting` | 양육 | 아이를 키운 경험 | `theme:family-life` 가족을 이룸 |
| `theme:grief` | 상실과 애도 | 가까운 사람이나 소중한 것을 잃고 견딘 경험 |  |
| `theme:challenge` | 도전 | 결과가 불확실한 일에 뛰어든 경험 |  |
| `theme:hardship` | 역경 | 가난, 전쟁, 재난 등 바깥의 어려움을 견딘 경험 |  |
| `theme:wandering` | 방황·모색 | 방향을 찾지 못하고 이것저것 해 본 시기 |  |
| `theme:new-beginning` | 새로운 시작 | 설레는 마음으로 새 국면에 들어선 경험 |  |
| `theme:rest` | 쉼·평온 | 속도를 늦추고 머문 시기 |  |
| `theme:recognition` | 인정·성공 | 노력이 알려지고 평가받은 경험 |  |

### 4.5 관심사 (`interest`) — 무엇에 관심을 두었는가

| 분류어 | 이름 | 정의 | 부모 |
| --- | --- | --- | --- |
| `interest:arts` | 예술 | 예술 전반 |  |
| `interest:visual-art` | 미술 | 그림, 조각, 디자인 | `interest:arts` 예술 |
| `interest:music` | 음악 | 연주, 작곡, 노래 | `interest:arts` 예술 |
| `interest:literature` | 문학·글쓰기 | 시, 소설, 기록, 저널리즘 | `interest:arts` 예술 |
| `interest:science` | 과학 | 자연과학, 수학, 연구 |  |
| `interest:technology` | 기술 | 발명, 공학, 소프트웨어 | `interest:science` 과학 |
| `interest:sports` | 운동 | 스포츠, 신체 활동 |  |
| `interest:business` | 사업·경제 | 장사, 경영, 금융 |  |
| `interest:teaching` | 가르침 | 교육, 지도, 멘토링 |  |
| `interest:nature` | 자연 | 자연, 환경, 동식물 |  |
| `interest:travel` | 여행·탐험 | 여행, 탐험, 다른 문화 |  |
| `interest:society` | 사회 | 공동체, 사회 문제, 공공 활동. 정치 성향은 기록하지 않는다 |  |
| `interest:history` | 역사 | 역사, 기록, 유산 |  |
| `interest:making` | 만들기 | 공예, 요리, 손으로 만드는 일 |  |

---

## 5. 연결 규칙

### 5.1 사건과 분류어 (`event_terms`)

- 사건당 **최대 3개**.
- `weight`(0~1)는 그 분류어가 사건을 얼마나 직접 설명하는지다.
  - `1.0`: 자료가 직접 말함 (예: "자유롭게 살고 싶어 떠났다" → `value:freedom`)
  - `0.5`: 자료의 서술에서 분명히 드러나지만 그 단어로 말하지는 않음
  - `0.5` 미만은 연결하지 않는다.
- 연결마다 근거 claim을 남긴다.

### 5.2 인물과 분류어 (`person_terms`)

- **근거 사건이 2개 이상**일 때만 붙인다. 한 번의 행동으로 성향이나 가치관을 정하지 않는다.
- 인물 분류어의 근거는 그 사건들의 claim이다. 사건 없이 전기 서문의 평가("그는 끈기 있는 사람이었다")만으로 붙이지 않는다.

### 5.3 적지 않는 것

다음은 사건, 분류어, 요약 어디에도 적지 않는다 (`AGENTS.md` 9절).

- 건강 상태, 질병, 장애, 사망 원인
- 종교
- 정치 성향, 지지 정당
- 성적 지향
- 범죄 이력, 수감

사람이 쓰는 경우의 조건부 허용은 ADR-017에서 제안했다 (승인 전까지는 이 절대로 적지 않는다. AI 추출과 정답셋은 승인 뒤에도 금지).

이 항목들에 해당하는 분류어는 만들지 않았다. `value:wellbeing`은 생활 방식에 대한 가치관이고 건강 상태 정보가 아니다. `interest:society`는 공공 활동에 대한 관심이고 정치 성향을 기록하지 않는다. 해당 정보가 사건의 핵심이면 그 사건은 구조화하지 않는다.

---

## 6. 버전 규칙

- 지금 버전은 `taxonomy_version = 1`이다.
- **추가**는 같은 버전에서 한다. 병합된 시드 파일은 고치지 않고 새 마이그레이션으로 넣는다. 새 분류어는 editor가 제안하고 reviewer가 승인한다 (`docs/DATABASE.md` 6.2절).
- **이름 변경, 삭제, 병합, 부모 변경**은 새 버전을 만들고, 기존 연결을 옮기는 이관을 함께 한다. 공개 버전의 `terms_snapshot`은 바꾸지 않는다.
- `event_type` 값은 추가만 한다. 지우려면 이관이 필요하다.

---

## 7. 기존 칩과 분류어 연결 (D8 (b))

질문 카드의 칩(`src/shared/copy/copy.ts`)을 분류어와 연결하면, 사용자가 칩을 고를 때 같은 나이의 비슷한 경험을 찾는 신호가 된다. 연결 구현은 Phase 5에서 AI 활용 동의와 함께 한다. 지금은 표만 정했다 (2026-12-19 승인).

| 칩 | 기록 종류 | 분류어 |
| --- | --- | --- |
| #치열했던 | past | `theme:challenge` |
| #설렜던 | past | `theme:new-beginning` |
| #방황하던 | past | `theme:wandering` |
| #평온했던 | past | `theme:rest` |
| #여유로운 | plan | `value:balance` |
| #건강한 | plan | `value:wellbeing` |
| #새로운도전 | plan | `theme:challenge` |
| #함께하는 | plan | `value:relationships` |

- `#치열했던`과 `#새로운도전`이 같은 `theme:challenge`로 모인다. 과거와 계획을 같은 축에서 비교하려는 의도다.
