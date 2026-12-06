import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  BACKUP_KEY,
  DATA_VERSION,
  STORAGE_KEY,
  clearAppData,
  createAppData,
  loadAppData,
  parseAppData,
  saveAppData,
} from './storage'

const trace = { id: 't1', age: 34.2, kind: 'past', text: '첫 직장', createdAt: '2026-01-01T00:00:00.000Z' }

function raw(overrides: Record<string, unknown> = {}): string {
  return JSON.stringify({
    version: 1,
    birthDate: '1990-05-01',
    lifeSpan: 80,
    firstReaction: 'hopeful',
    firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
    traces: [trace],
    reflections: [{ before: null, after: 'justRight', createdAt: '2026-01-02T00:00:00.000Z' }],
    ...overrides,
  })
}

describe('parseAppData', () => {
  it('정상 데이터를 그대로 읽는다', () => {
    const data = parseAppData(raw())
    expect(data).toEqual({
      version: DATA_VERSION,
      birthDate: '1990-05-01',
      lifeSpan: 80,
      firstReaction: 'hopeful',
      firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
      traces: [trace],
      reflections: [{ before: null, after: 'justRight', createdAt: '2026-01-02T00:00:00.000Z' }],
    })
  })

  it('값이 없거나 깨졌거나 객체가 아니면 null', () => {
    expect(parseAppData(null)).toBeNull()
    expect(parseAppData('')).toBeNull()
    expect(parseAppData('{not json')).toBeNull()
    expect(parseAppData('42')).toBeNull()
    expect(parseAppData('null')).toBeNull()
  })

  it('version이 다르면 null', () => {
    expect(parseAppData(raw({ version: 2 }))).toBeNull()
    expect(parseAppData(raw({ version: undefined }))).toBeNull()
  })

  it('birthDate가 문자열이 아니면 null', () => {
    expect(parseAppData(raw({ birthDate: undefined }))).toBeNull()
    expect(parseAppData(raw({ birthDate: 19900501 }))).toBeNull()
  })

  it('lifeSpan이 없거나 잘못되면 100으로 읽는다', () => {
    expect(parseAppData(raw({ lifeSpan: undefined }))?.lifeSpan).toBe(100)
    expect(parseAppData(raw({ lifeSpan: 90 }))?.lifeSpan).toBe(100)
  })

  it('잘못된 반응·기록·관점 응답은 걸러낸다', () => {
    const data = parseAppData(
      raw({
        firstReaction: 'angry',
        firstReactionAskedAt: 123,
        traces: [trace, { ...trace, id: 't2', kind: 'now' }, { ...trace, id: 3 }, null],
        reflections: [{ before: 'x', after: 'hopeful', createdAt: 'c' }, { before: 'rushed', after: 'hopeful', createdAt: 'c' }],
      }),
    )
    expect(data?.firstReaction).toBeNull()
    expect(data?.firstReactionAskedAt).toBeNull()
    expect(data?.traces).toEqual([trace])
    expect(data?.reflections).toEqual([{ before: 'rushed', after: 'hopeful', createdAt: 'c' }])
  })

  it('traces·reflections가 배열이 아니면 빈 배열', () => {
    const data = parseAppData(raw({ traces: 'x', reflections: undefined }))
    expect(data?.traces).toEqual([])
    expect(data?.reflections).toEqual([])
  })
})

/** 메모리 localStorage. 실패를 흉내 낼 수 있다. */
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

describe('loadAppData / saveAppData', () => {
  let mem: ReturnType<typeof memoryStore>

  beforeEach(() => {
    mem = memoryStore()
    vi.stubGlobal('window', { localStorage: mem.store })
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('저장한 데이터를 다시 읽는다', () => {
    const data = createAppData('1990-05-01')
    saveAppData(data)
    expect(loadAppData()).toEqual(data)
    expect(mem.map.has(BACKUP_KEY)).toBe(false)
  })

  it('저장된 값이 없으면 null이고 백업을 만들지 않는다', () => {
    expect(loadAppData()).toBeNull()
    expect(mem.map.has(BACKUP_KEY)).toBe(false)
  })

  it('읽을 수 없는 데이터는 지우기 전에 원본을 백업 키에 보존한다', () => {
    const original = raw({ version: 2 })
    mem.map.set(STORAGE_KEY, original)

    expect(loadAppData()).toBeNull()
    expect(mem.map.has(STORAGE_KEY)).toBe(false)
    expect(mem.map.get(BACKUP_KEY)).toBe(original)
  })

  it('이미 백업이 있으면 덮어쓰지 않는다 (가장 오래된 원본 보존)', () => {
    mem.map.set(BACKUP_KEY, 'first')
    mem.map.set(STORAGE_KEY, '{broken')

    expect(loadAppData()).toBeNull()
    expect(mem.map.get(BACKUP_KEY)).toBe('first')
  })

  it('백업 저장에 실패하면 원본을 지우지 않는다', () => {
    mem.map.set(STORAGE_KEY, '{broken')
    mem.failWrites(true)

    expect(loadAppData()).toBeNull()
    expect(mem.map.get(STORAGE_KEY)).toBe('{broken')
    expect(mem.map.has(BACKUP_KEY)).toBe(false)
  })

  it('모든 기록 지우기는 백업도 지운다', () => {
    mem.map.set(STORAGE_KEY, raw())
    mem.map.set(BACKUP_KEY, 'old')
    clearAppData()
    expect(mem.map.size).toBe(0)
  })

  it('localStorage가 없으면 null', () => {
    vi.stubGlobal('window', {})
    expect(loadAppData()).toBeNull()
  })
})

describe('저장 데이터 파싱', () => {
  it('기준 수명은 80 또는 100만 읽고, 그 외는 100', () => {
    const read = (lifeSpan: unknown) =>
      parseAppData(JSON.stringify({ version: 1, birthDate: '1990-01-01', lifeSpan }))?.lifeSpan
    expect(read(80)).toBe(80)
    expect(read(100)).toBe(100)
    expect(read(90)).toBe(100)
    expect(read(undefined)).toBe(100)
  })

  it('version 불일치 / 파싱 실패 → null', () => {
    expect(STORAGE_KEY).toBe('lifeclock:v1')
    expect(parseAppData(null)).toBeNull()
    expect(parseAppData('{')).toBeNull()
    expect(parseAppData(JSON.stringify({ version: 2, birthDate: '1990-01-01' }))).toBeNull()
    expect(parseAppData(JSON.stringify({ version: 1 }))).toBeNull()
  })

  it('정상 데이터는 누락 필드를 기본값으로 채운다', () => {
    const data = parseAppData(JSON.stringify({ version: 1, birthDate: '1990-01-01', traces: [{ bad: true }] }))
    expect(data).toEqual({
      version: 1,
      birthDate: '1990-01-01',
      lifeSpan: 100,
      firstReaction: null,
      firstReactionAskedAt: null,
      traces: [],
      reflections: [],
    })
  })
})
