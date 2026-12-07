import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ageToAngle } from '../../domain/time/clock'
import { layoutDots } from '../../features/life-clock/model/dots'
import { migrateV1toV2 } from './migrate'
import {
  BACKUP_KEY,
  BEFORE_IMPORT_KEY,
  STORAGE_KEY,
  clearAllLifeData,
  createSelfLife,
  loadSelfLife,
  replaceSelfLife,
  saveSelfLife,
} from './storage'
import { localLifeRepository } from './LocalLifeRepository'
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

  it('모든 기록 지우기는 v1·v2와 백업, 가져오기 전 보관본을 모두 지운다', () => {
    for (const k of [STORAGE_KEY, BACKUP_KEY, BEFORE_IMPORT_KEY, V1_KEY, V1_BACKUP_KEY]) mem.map.set(k, 'x')
    mem.map.set('other', 'keep')
    clearAllLifeData()
    expect([...mem.map.keys()]).toEqual(['other'])
  })

  it('localStorage가 없으면 null', () => {
    vi.stubGlobal('window', {})
    expect(loadSelfLife()).toBeNull()
  })

  it('저장에 실패하면 false (로드맵 2-7)', () => {
    const data = createSelfLife('1990-05-01')
    expect(saveSelfLife(data)).toBe(true)
    mem.failWrites(true)
    expect(saveSelfLife(data)).toBe(false)
    vi.stubGlobal('window', {})
    expect(saveSelfLife(data)).toBe(false)
  })
})

describe('파일에서 가져오기 (로드맵 2-6)', () => {
  let mem: ReturnType<typeof memoryStore>

  beforeEach(() => {
    mem = memoryStore()
    vi.stubGlobal('window', { localStorage: mem.store })
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('지금 v2 원본을 보관한 뒤 바꾼다. 다시 가져오면 보관본을 덮어쓴다', () => {
    const first = createSelfLife('1990-05-01')
    saveSelfLife(first)
    const firstRaw = mem.map.get(STORAGE_KEY)
    const second = createSelfLife('1985-03-03')
    expect(replaceSelfLife(second)).toBe(true)
    expect(mem.map.get(BEFORE_IMPORT_KEY)).toBe(firstRaw)
    expect(loadSelfLife()).toEqual(second)

    const third = createSelfLife('1970-01-01')
    expect(replaceSelfLife(third)).toBe(true)
    expect(JSON.parse(mem.map.get(BEFORE_IMPORT_KEY) as string)).toEqual(second)
  })

  it('저장된 v2가 없으면 보관본 없이 저장한다', () => {
    expect(replaceSelfLife(createSelfLife('1990-05-01'))).toBe(true)
    expect(mem.map.has(BEFORE_IMPORT_KEY)).toBe(false)
  })

  it('저장에 실패하면 false이고 지금 데이터는 그대로다', () => {
    const first = createSelfLife('1990-05-01')
    saveSelfLife(first)
    mem.failWrites(true)
    expect(replaceSelfLife(createSelfLife('1985-03-03'))).toBe(false)
    expect(loadSelfLife()).toEqual(first)
  })

  it('저장소: 내보낸 파일을 읽어 바꾼다', async () => {
    const first = createSelfLife('1990-05-01')
    saveSelfLife(first)
    const imported = { ...createSelfLife('1985-03-03'), lifeSpanPref: 80 as const }
    const parsed = await localLifeRepository.parseExport(await localLifeRepository.exportSelf(imported))
    expect(parsed).toEqual(imported)
    await localLifeRepository.replaceSelf(parsed!)
    expect(loadSelfLife()).toEqual(imported)
    expect(JSON.parse(mem.map.get(BEFORE_IMPORT_KEY) as string)).toEqual(first)
  })

  it('저장소: 읽을 수 없는 파일이면 null이고 아무것도 바꾸지 않는다', async () => {
    saveSelfLife(createSelfLife('1990-05-01'))
    const before = new Map(mem.map)
    expect(await localLifeRepository.parseExport('{broken')).toBeNull()
    expect(mem.map).toEqual(before)
  })

  it('저장소: 저장에 실패하면 saveSelf·replaceSelf가 reject한다', async () => {
    mem.failWrites(true)
    const data = createSelfLife('1990-05-01')
    await expect(localLifeRepository.saveSelf(data)).rejects.toThrow()
    await expect(localLifeRepository.replaceSelf(data)).rejects.toThrow()
  })
})
