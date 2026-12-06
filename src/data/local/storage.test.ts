import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ageToAngle } from '../../domain/time/clock'
import { layoutDots } from '../../features/life-clock/model/dots'
import { migrateV1toV2 } from './migrate'
import { BACKUP_KEY, STORAGE_KEY, clearAllLifeData, createSelfLife, loadSelfLife, saveSelfLife } from './storage'
import { parseAppData, V1_BACKUP_KEY, V1_KEY } from './v1'

/** 실제 v1 형태: UUID와 UUID가 아닌 id가 섞이고, lifeSpan이 없던 시절 데이터. */
const v1Raw = JSON.stringify({
  version: 1,
  birthDate: '1990-05-01',
  firstReaction: 'hopeful',
  firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
  traces: [
    { id: '6f1c2a5e-8a8b-4f7e-9a51-0d3c2b1a9e77', age: 34.2, kind: 'past', text: '첫 직장', createdAt: '2026-01-01T00:00:00.000Z' },
    { id: 'm4k2x9-1a2b3c', age: 34.4, kind: 'past', text: '이사', createdAt: '2026-01-02T00:00:00.000Z' },
    { id: 'z9', age: 60, kind: 'future', text: '바다 옆 집', createdAt: '2026-01-03T00:00:00.000Z' },
  ],
  reflections: [{ before: 'hopeful', after: 'justRight', createdAt: '2026-01-04T00:00:00.000Z' }],
})

/** 메모리 localStorage. 쓰기 실패를 흉내 낼 수 있다. */
function memoryStore() {
  const map = new Map<string, string>()
  let failWrites = false
  const store = {
    getItem: (k: string) => (map.has(k) ? (map.get(k) as string) : null),
    setItem: (k: string, v: string) => {
      if (failWrites) throw new Error('QuotaExceededError')
      map.set(k, v)
    },
    removeItem: (k: string) => {
      map.delete(k)
    },
  }
  return { store, map, failWrites: (v: boolean) => (failWrites = v) }
}

describe('loadSelfLife / saveSelfLife', () => {
  let mem: ReturnType<typeof memoryStore>

  beforeEach(() => {
    mem = memoryStore()
    vi.stubGlobal('window', { localStorage: mem.store })
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('키 이름', () => {
    expect(STORAGE_KEY).toBe('lifeclock:v2')
    expect(BACKUP_KEY).toBe('lifeclock:v2:backup')
  })

  it('저장한 데이터를 다시 읽는다', () => {
    const data = createSelfLife('1990-05-01')
    saveSelfLife(data)
    expect(loadSelfLife()).toEqual(data)
    expect([...mem.map.keys()]).toEqual([STORAGE_KEY])
  })

  it('아무것도 없으면 null이고 아무 키도 만들지 않는다', () => {
    expect(loadSelfLife()).toBeNull()
    expect(mem.map.size).toBe(0)
  })

  it('v1만 있으면 v2로 옮겨 저장하고, v1 원본은 그대로 둔다', () => {
    mem.map.set(V1_KEY, v1Raw)
    const data = loadSelfLife()
    expect(data).toEqual(migrateV1toV2(parseAppData(v1Raw)!))
    expect(data?.lifeSpanPref).toBe(100)
    expect(JSON.parse(mem.map.get(STORAGE_KEY)!)).toEqual(data)
    expect(mem.map.get(V1_KEY)).toBe(v1Raw)
  })

  it('옮기기 전후 점 위치가 같다', () => {
    mem.map.set(V1_KEY, v1Raw)
    const before = parseAppData(v1Raw)!
    const after = loadSelfLife()!
    const dots = layoutDots(after.events, after.lifeSpanPref)
    expect(dots.map((d) => [d.id, d.angle, d.radiusOffset, d.kind === 'past', d.text])).toEqual(
      before.traces.map((t, i) => [t.id, ageToAngle(t.age, before.lifeSpan), i === 1 ? 4 : 0, t.kind === 'past', t.text]),
    )
  })

  it('v1과 v2가 모두 있으면 v2를 읽는다', () => {
    const v2 = createSelfLife('2000-01-01')
    saveSelfLife(v2)
    mem.map.set(V1_KEY, v1Raw)
    expect(loadSelfLife()).toEqual(v2)
  })

  it('v2를 읽을 수 없으면 백업한 뒤 v1에서 다시 옮긴다', () => {
    mem.map.set(STORAGE_KEY, '{broken')
    mem.map.set(V1_KEY, v1Raw)
    expect(loadSelfLife()?.person.birthOn).toBe('1990-05-01')
    expect(mem.map.get(BACKUP_KEY)).toBe('{broken')
  })

  it('v2를 읽을 수 없고 v1도 없으면 백업 후 null', () => {
    mem.map.set(STORAGE_KEY, '{broken')
    expect(loadSelfLife()).toBeNull()
    expect(mem.map.has(STORAGE_KEY)).toBe(false)
    expect(mem.map.get(BACKUP_KEY)).toBe('{broken')
  })

  it('v2 백업이 이미 있으면 덮어쓰지 않는다', () => {
    mem.map.set(BACKUP_KEY, 'first')
    mem.map.set(STORAGE_KEY, '{broken')
    expect(loadSelfLife()).toBeNull()
    expect(mem.map.get(BACKUP_KEY)).toBe('first')
  })

  it('v2 백업에 실패하면 원본을 지우지 않고, v1로 덮어쓰지도 않는다', () => {
    mem.map.set(STORAGE_KEY, '{broken')
    mem.map.set(V1_KEY, v1Raw)
    mem.failWrites(true)
    expect(loadSelfLife()).toBeNull()
    expect(mem.map.get(STORAGE_KEY)).toBe('{broken')
    expect(mem.map.has(BACKUP_KEY)).toBe(false)
  })

  it('v1을 읽을 수 없으면 v1 원본을 백업한 뒤 지운다 (로드맵 1-10)', () => {
    mem.map.set(V1_KEY, '{broken v1')
    expect(loadSelfLife()).toBeNull()
    expect(mem.map.has(V1_KEY)).toBe(false)
    expect(mem.map.get(V1_BACKUP_KEY)).toBe('{broken v1')
  })

  it('모든 기록 지우기는 v1·v2와 두 백업을 모두 지운다', () => {
    for (const k of [STORAGE_KEY, BACKUP_KEY, V1_KEY, V1_BACKUP_KEY]) mem.map.set(k, 'x')
    mem.map.set('other', 'keep')
    clearAllLifeData()
    expect([...mem.map.keys()]).toEqual(['other'])
  })

  it('localStorage가 없으면 null', () => {
    vi.stubGlobal('window', {})
    expect(loadSelfLife()).toBeNull()
  })
})
