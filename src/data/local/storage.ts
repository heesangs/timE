// localStorage 읽기/쓰기는 이 파일에서만 한다.
import type { AppData } from '../../domain/types'
import { isLifeSpan, LIFE_SPAN_YEARS } from '../../domain/time/lifeClock'

export const STORAGE_KEY = 'lifeclock:v1'
export const DATA_VERSION = 1 as const
/** 읽을 수 없는 데이터를 지우기 전에 원본을 보존하는 키. 가장 처음 보존한 원본을 유지한다. */
export const BACKUP_KEY = 'lifeclock:v1:backup'

export function createAppData(birthDate: string): AppData {
  return {
    version: DATA_VERSION,
    birthDate,
    lifeSpan: LIFE_SPAN_YEARS,
    firstReaction: null,
    firstReactionAskedAt: null,
    traces: [],
    reflections: [],
  }
}

function getStore(): Storage | null {
  try {
    if (typeof window === 'undefined' || !window.localStorage) return null
    return window.localStorage
  } catch {
    return null
  }
}

/** version 불일치 또는 파싱 실패 시 null (원본은 loadAppData가 백업한 뒤 온보딩으로). */
export function parseAppData(raw: string | null): AppData | null {
  if (!raw) return null
  try {
    const data: unknown = JSON.parse(raw)
    if (!data || typeof data !== 'object') return null
    const d = data as Record<string, unknown>
    if (d.version !== DATA_VERSION) return null
    if (typeof d.birthDate !== 'string') return null
    return {
      version: DATA_VERSION,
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

function isReaction(v: unknown): v is AppData['firstReaction'] & string {
  return v === 'rushed' || v === 'justRight' || v === 'hopeful'
}

function isTrace(v: unknown): v is AppData['traces'][number] {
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

function isReflection(v: unknown): v is AppData['reflections'][number] {
  if (!v || typeof v !== 'object') return false
  const r = v as Record<string, unknown>
  return (r.before === null || isReaction(r.before)) && isReaction(r.after) && typeof r.createdAt === 'string'
}

export function loadAppData(): AppData | null {
  const store = getStore()
  if (!store) return null
  const raw = store.getItem(STORAGE_KEY)
  const data = parseAppData(raw)
  if (!data && raw && backupRaw(store, raw)) store.removeItem(STORAGE_KEY)
  return data
}

/** 원본을 백업 키에 남긴다. 이미 백업이 있으면 그대로 둔다. 원본을 지워도 되면 true. */
function backupRaw(store: Storage, raw: string): boolean {
  try {
    if (store.getItem(BACKUP_KEY) === null) store.setItem(BACKUP_KEY, raw)
    return true
  } catch {
    return false
  }
}

export function saveAppData(data: AppData): void {
  const store = getStore()
  if (!store) return
  try {
    store.setItem(STORAGE_KEY, JSON.stringify(data))
  } catch {
    // 저장 공간 부족 등은 조용히 무시한다 (기록은 선택).
  }
}

/** 모든 기록 지우기: 보존해 둔 원본도 함께 지운다. */
export function clearAppData(): void {
  const store = getStore()
  store?.removeItem(STORAGE_KEY)
  store?.removeItem(BACKUP_KEY)
}
