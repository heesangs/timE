import { describe, expect, it } from 'vitest'
import { parseAppData, V1_KEY, V1_VERSION } from './v1'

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
      version: V1_VERSION,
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

describe('v1 저장 데이터 파싱', () => {
  it('기준 수명은 80 또는 100만 읽고, 그 외는 100', () => {
    const read = (lifeSpan: unknown) =>
      parseAppData(JSON.stringify({ version: 1, birthDate: '1990-01-01', lifeSpan }))?.lifeSpan
    expect(read(80)).toBe(80)
    expect(read(100)).toBe(100)
    expect(read(90)).toBe(100)
    expect(read(undefined)).toBe(100)
  })

  it('version 불일치 / 파싱 실패 → null', () => {
    expect(V1_KEY).toBe('lifeclock:v1')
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
