// v1 → v2 변환 (docs/DATABASE.md 9절 2항). 근사 없이 그대로 옮기는 순수 함수.
import type { LifeEvent, SelfLife } from '../../domain/types'
import type { AppData, Trace } from './v1'

/** 로컬에서 내 Person의 id. 서버로 옮길 때 서버가 새 id를 만든다 (DATABASE.md 9절 3항). */
export const LOCAL_SELF_ID = 'self'

export function migrateV1toV2(v1: AppData): SelfLife {
  return {
    version: 2,
    person: { id: LOCAL_SELF_ID, birthOn: v1.birthDate, birthPrecision: 'day' },
    lifeSpanPref: v1.lifeSpan,
    firstReaction: v1.firstReaction,
    firstReactionAskedAt: v1.firstReactionAskedAt,
    events: v1.traces.map(traceToEvent),
    reflections: v1.reflections.map((r) => ({ ...r })),
  }
}

function traceToEvent(t: Trace): LifeEvent {
  const past = t.kind === 'past'
  return {
    id: t.id,
    kind: past ? 'past' : 'plan',
    eventType: past ? 'memory' : 'wish',
    anchor: 'age',
    startAge: t.age,
    endAge: null,
    title: t.text,
    recordedAt: t.createdAt,
  }
}
