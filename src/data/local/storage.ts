// localStorage 읽기/쓰기는 이 파일에서만 한다.
// 저장 형식 v2(`lifeclock:v2`)를 쓴다. v2가 없으면 v1을 읽어 옮기고, v1 원본은 되돌리기용으로 남긴다.
import type { SelfLife } from '../../domain/types'
import { LIFE_SPAN_YEARS } from '../../domain/time/age'
import { parseSelfLife, SELF_LIFE_VERSION } from '../schemas/selfLife'
import { LOCAL_SELF_ID, migrateV1toV2 } from './migrate'
import { parseAppData, V1_BACKUP_KEY, V1_KEY } from './v1'

export const STORAGE_KEY = 'lifeclock:v2'
/** 읽을 수 없는 v2 데이터를 지우기 전에 원본을 보존하는 키. 가장 처음 보존한 원본을 유지한다. */
export const BACKUP_KEY = 'lifeclock:v2:backup'
/** 파일에서 가져오기 직전의 v2 원본 (되돌리기용). 가져올 때마다 덮어쓴다. */
export const BEFORE_IMPORT_KEY = 'lifeclock:v2:before-import'

export function createSelfLife(birthOn: string): SelfLife {
  return {
    version: SELF_LIFE_VERSION,
    person: { id: LOCAL_SELF_ID, birthOn, birthPrecision: 'day' },
    lifeSpanPref: LIFE_SPAN_YEARS,
    firstReaction: null,
    firstReactionAskedAt: null,
    events: [],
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

/**
 * 저장된 내 인생을 읽는다. 없거나 읽을 수 없으면 null (첫 화면으로).
 * 1. v2가 있으면 읽는다. 읽을 수 없으면 원본을 백업한 뒤 지우고 v1을 찾는다.
 *    백업에 실패하면 원본을 그대로 두고 null.
 * 2. v1이 있으면 v2로 옮겨 저장한다. v1 원본은 지우지 않는다.
 * 3. v1도 읽을 수 없으면 v1 원본을 백업한 뒤 지운다 (로드맵 1-10).
 */
export function loadSelfLife(): SelfLife | null {
  const store = getStore()
  if (!store) return null

  const raw = store.getItem(STORAGE_KEY)
  if (raw !== null) {
    const data = parseSelfLife(raw)
    if (data) return data
    if (!backupRaw(store, BACKUP_KEY, raw)) return null
    store.removeItem(STORAGE_KEY)
  }

  const rawV1 = store.getItem(V1_KEY)
  const v1 = parseAppData(rawV1)
  if (v1) {
    const migrated = migrateV1toV2(v1)
    saveSelfLife(migrated)
    return migrated
  }
  if (rawV1 && backupRaw(store, V1_BACKUP_KEY, rawV1)) store.removeItem(V1_KEY)
  return null
}

/** 원본을 백업 키에 남긴다. 이미 백업이 있으면 그대로 둔다. 원본을 지워도 되면 true. */
function backupRaw(store: Storage, key: string, raw: string): boolean {
  try {
    if (store.getItem(key) === null) store.setItem(key, raw)
    return true
  } catch {
    return false
  }
}

/** 저장한다. localStorage를 쓸 수 없거나 저장 공간이 부족하면 false (알림은 화면이 띄운다, 로드맵 2-7). */
export function saveSelfLife(data: SelfLife): boolean {
  const store = getStore()
  if (!store) return false
  try {
    store.setItem(STORAGE_KEY, JSON.stringify(data))
    return true
  } catch {
    return false
  }
}

/**
 * 가져온 데이터로 바꾼다. 지금 v2 원본을 BEFORE_IMPORT_KEY에 먼저 보관한다.
 * 보관이나 저장에 실패하면 false이고, 지금 데이터는 그대로 둔다.
 */
export function replaceSelfLife(next: SelfLife): boolean {
  const store = getStore()
  if (!store) return false
  const current = store.getItem(STORAGE_KEY)
  try {
    if (current !== null) store.setItem(BEFORE_IMPORT_KEY, current)
    store.setItem(STORAGE_KEY, JSON.stringify(next))
    return true
  } catch {
    return false
  }
}

/** 모든 기록 지우기: v1·v2와 보존해 둔 원본을 모두 지운다. */
export function clearAllLifeData(): void {
  const store = getStore()
  for (const key of [STORAGE_KEY, BACKUP_KEY, BEFORE_IMPORT_KEY, V1_KEY, V1_BACKUP_KEY]) store?.removeItem(key)
}
