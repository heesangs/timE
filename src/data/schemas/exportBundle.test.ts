import { describe, expect, it } from 'vitest'
import type { SelfLife } from '../../domain/types'
import { MAX_EXPORT_CHARS, parseExportJson, toExportJson } from './exportBundle'

const today = new Date(2026, 11, 7)

const data: SelfLife = {
  version: 2,
  person: { id: 'self', birthOn: '1990-05-01', birthPrecision: 'day' },
  lifeSpanPref: 80,
  firstReaction: 'hopeful',
  firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
  events: [
    {
      id: 'a',
      kind: 'past',
      eventType: 'memory',
      anchor: 'age',
      startAge: 20.5,
      endAge: null,
      title: '#치열했던',
      recordedAt: '2026-01-01T00:00:00.000Z',
    },
  ],
  reflections: [{ before: 'hopeful', after: 'justRight', createdAt: '2026-01-02T00:00:00.000Z' }],
}

function bundle(overrides: Record<string, unknown>): string {
  return JSON.stringify({ ...JSON.parse(toExportJson(data, today)), ...overrides })
}

describe('내보내기 파일 형식', () => {
  it('내보낸 뒤 다시 읽으면 같다', () => {
    const json = toExportJson(data, today)
    expect(JSON.parse(json)).toMatchObject({ format: 'lifeclock-export', version: 1, exportedAt: today.toISOString() })
    expect(parseExportJson(json, today)).toEqual(data)
  })

  it('format이나 version이 다르면 읽지 않는다', () => {
    expect(parseExportJson(bundle({ format: 'other' }), today)).toBeNull()
    expect(parseExportJson(bundle({ version: 2 }), today)).toBeNull()
  })

  it('깨진 JSON이나 빈 파일은 읽지 않는다', () => {
    expect(parseExportJson('{not json', today)).toBeNull()
    expect(parseExportJson('', today)).toBeNull()
  })

  it('저장 형식(v1·v2)을 그대로 넣은 파일은 읽지 않는다', () => {
    expect(parseExportJson(JSON.stringify(data), today)).toBeNull()
    expect(parseExportJson(JSON.stringify({ version: 1, birthDate: '1990-05-01', traces: [] }), today)).toBeNull()
  })

  it('생년월일이 유효하지 않으면 읽지 않는다 (미래, 없는 날짜, 100세 이상)', () => {
    for (const birthOn of ['2027-01-01', '1990-02-30', '1900-01-01']) {
      expect(parseExportJson(bundle({ data: { ...data, person: { ...data.person, birthOn } } }), today)).toBeNull()
    }
  })

  it('너무 큰 파일은 읽지 않는다', () => {
    const big = bundle({ padding: 'x'.repeat(MAX_EXPORT_CHARS) })
    expect(parseExportJson(big, today)).toBeNull()
  })
})
