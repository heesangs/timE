// 로컬 저장 형식 v2의 런타임 검증 (ADR-007).
// v1 파서와 같은 정도로 너그럽다: 기준 수명이 잘못되면 100, 잘못된 기록·관점 응답은 하나씩 걸러낸다.
// v1에서 옮긴 기록이 v2에서 버려지지 않도록, v1 파서보다 엄격한 검사(길이, 범위)는 넣지 않는다.
import * as v from 'valibot'
import type { LifeEvent, Reflection, SelfLife } from '../../domain/types'
import { LIFE_SPAN_YEARS } from '../../domain/time/age'

export const SELF_LIFE_VERSION = 2 as const

const reaction = v.picklist(['rushed', 'justRight', 'hopeful'])

/** memory는 past에서만, wish는 plan에서만 (DB의 CHECK와 같은 규칙). */
const lifeEvent = v.pipe(
  v.object({
    id: v.string(),
    kind: v.picklist(['past', 'plan']),
    eventType: v.picklist(['memory', 'wish']),
    anchor: v.literal('age'),
    startAge: v.pipe(v.number(), v.finite()),
    endAge: v.nullable(v.pipe(v.number(), v.finite())),
    title: v.string(),
    recordedAt: v.string(),
  }),
  v.check((e) => (e.kind === 'past') === (e.eventType === 'memory')),
)

const reflection = v.object({
  before: v.nullable(reaction),
  after: reaction,
  createdAt: v.string(),
})

/** 배열이 아니면 빈 배열, 배열이면 스키마에 맞는 항목만 남긴다. */
function listOf<T>(item: v.GenericSchema<unknown, T>) {
  return v.pipe(
    v.fallback(v.array(v.unknown()), []),
    v.transform((items) => items.filter((x) => v.is(item, x)) as T[]),
  )
}

export const selfLifeSchema = v.object({
  version: v.literal(SELF_LIFE_VERSION),
  person: v.object({
    id: v.string(),
    birthOn: v.string(),
    birthPrecision: v.literal('day'),
  }),
  lifeSpanPref: v.fallback(v.union([v.literal(100), v.literal(80)]), LIFE_SPAN_YEARS),
  firstReaction: v.fallback(v.nullable(reaction), null),
  firstReactionAskedAt: v.fallback(v.nullable(v.string()), null),
  events: listOf<LifeEvent>(lifeEvent),
  reflections: listOf<Reflection>(reflection),
})

// 스키마 출력이 도메인 타입과 같아야 한다 (domain/은 data/를 import할 수 없어 타입은 도메인에 둔다).
type Equal<A, B> = (<T>() => T extends A ? 1 : 2) extends <T>() => T extends B ? 1 : 2 ? true : false
const schemaMatchesDomain: [
  Equal<v.InferOutput<typeof selfLifeSchema>, SelfLife>,
  Equal<v.InferOutput<typeof lifeEvent>, LifeEvent>,
  Equal<v.InferOutput<typeof reflection>, Reflection>,
] = [true, true, true]
void schemaMatchesDomain

/** JSON 문자열 → v2 데이터. 비었거나 형식이 다르면 null. */
export function parseSelfLife(raw: string | null): SelfLife | null {
  if (!raw) return null
  let data: unknown
  try {
    data = JSON.parse(raw)
  } catch {
    return null
  }
  const result = v.safeParse(selfLifeSchema, data)
  return result.success ? result.output : null
}
