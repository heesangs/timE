// 저장 형식 v1 (`lifeclock:v1`). 이제 쓰지 않고, v2로 옮길 때 읽기만 한다 (docs/DATABASE.md 1절, 9절).
import type { LifeSpan, Reaction, Reflection } from '../../domain/types'
import { isLifeSpan, LIFE_SPAN_YEARS } from '../../domain/time/age'

export const V1_KEY = 'lifeclock:v1'
export const V1_VERSION = 1 as const
/** 읽을 수 없는 v1 데이터를 지우기 전에 원본을 보존하는 키. 가장 처음 보존한 원본을 유지한다. */
export const V1_BACKUP_KEY = 'lifeclock:v1:backup'

export interface Trace {
  id: string // 보통 UUID, 비보안 환경에서는 아닐 수 있다
  age: number // 소수 1자리 (예: 34.2)
  kind: 'past' | 'future'
  text: string // 1~20자
  createdAt: string // ISO 8601
}

export interface AppData {
  version: 1
  birthDate: string // 'YYYY-MM-DD'
  lifeSpan: LifeSpan // 없던 데이터는 100으로 읽는다
  firstReaction: Reaction | null
  firstReactionAskedAt: string | null
  traces: Trace[]
  reflections: Reflection[]
}

/** version 불일치 또는 파싱 실패 시 null. */
export function parseAppData(raw: string | null): AppData | null {
  if (!raw) return null
  try {
    const data: unknown = JSON.parse(raw)
    if (!data || typeof data !== 'object') return null
    const d = data as Record<string, unknown>
    if (d.version !== V1_VERSION) return null
    if (typeof d.birthDate !== 'string') return null
    return {
      version: V1_VERSION,
      birthDate: d.birthDate,
      lifeSpan: isLifeSpan(d.lifeSpan) ? d.lifeSpan : LIFE_SPAN_YEARS,
      firstReaction: isReaction(d.firstReaction) ? d.firstReaction : null,
      firstReactionAskedAt: typeof d.firstReactionAskedAt === 'string' ? d.firstReactionAskedAt : null,
      traces: Array.isArray(d.traces) ? d.traces.filter(isTrace) : [],
      reflections: Array.isArray(d.reflections) ? d.reflections.filter(isReflection) : [],
    }
  } catch {
    return null
  }
}

function isReaction(v: unknown): v is Reaction {
  return v === 'rushed' || v === 'justRight' || v === 'hopeful'
}

function isTrace(v: unknown): v is Trace {
  if (!v || typeof v !== 'object') return false
  const t = v as Record<string, unknown>
  return (
    typeof t.id === 'string' &&
    typeof t.age === 'number' &&
    (t.kind === 'past' || t.kind === 'future') &&
    typeof t.text === 'string' &&
    typeof t.createdAt === 'string'
  )
}

function isReflection(v: unknown): v is Reflection {
  if (!v || typeof v !== 'object') return false
  const r = v as Record<string, unknown>
  return (r.before === null || isReaction(r.before)) && isReaction(r.after) && typeof r.createdAt === 'string'
}
