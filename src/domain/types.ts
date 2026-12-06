export type Reaction = 'rushed' | 'justRight' | 'hopeful'
// 표시 문구: rushed=조금 조급해요, justRight=딱 좋은 속도예요, hopeful=앞으로가 기대돼요

export type TraceKind = 'past' | 'future'

/** 기준 수명: 이 나이가 시계의 24:00이 된다. */
export type LifeSpan = 100 | 80

export interface Trace {
  id: string // crypto.randomUUID()
  age: number // 소수 1자리 (예: 34.2)
  kind: TraceKind
  text: string // 1~20자
  createdAt: string // ISO 8601
}

export interface Reflection {
  before: Reaction | null // firstReaction (건너뛰면 null)
  after: Reaction
  createdAt: string
}

export interface AppData {
  version: 1
  birthDate: string // 'YYYY-MM-DD'
  lifeSpan: LifeSpan // 기준 수명 (기본 100). 없던 데이터는 100으로 읽는다.
  firstReaction: Reaction | null
  firstReactionAskedAt: string | null
  traces: Trace[]
  reflections: Reflection[] // 세션마다 최대 1개 추가
}

/** 과거/미래/현재 판정 결과 */
export type Position = 'past' | 'future' | 'now'

// ---- v2: 서버와 같은 모양 (docs/DATABASE.md 3절, 9절) --------------------------

/** 이미 일어난 일(past)인가, 앞으로의 계획·바람(plan)인가. */
export type EventKind = 'past' | 'plan'

/** 사용자 기록의 사건 유형. memory는 past에서만, wish는 plan에서만 쓴다. */
export type UserEventType = 'memory' | 'wish'

/** 내 인생의 주인공. 로컬에서는 한 브라우저에 한 명이다. */
export interface SelfPerson {
  id: string
  birthOn: string // 'YYYY-MM-DD'
  birthPrecision: 'day'
}

/** 내 기록 하나. 나이에 고정된다(anchor='age'): 생년월일을 바꿔도 같은 나이에 남는다. */
export interface LifeEvent {
  id: string // 로컬에서는 UUID가 아닐 수 있다 (shared/lib/id.ts)
  kind: EventKind
  eventType: UserEventType
  anchor: 'age'
  startAge: number // 소수 1자리
  endAge: number | null // 기간이면 끝 나이. 지금 화면은 한 시점만 만든다
  title: string // 1~20자
  recordedAt: string // ISO 8601
}

/** 로컬 저장 형식 v2 (`lifeclock:v2`). */
export interface SelfLife {
  version: 2
  person: SelfPerson
  lifeSpanPref: LifeSpan
  firstReaction: Reaction | null
  firstReactionAskedAt: string | null
  events: LifeEvent[]
  reflections: Reflection[]
}
