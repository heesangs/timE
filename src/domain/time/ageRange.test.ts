import { describe, expect, it } from 'vitest'
import { alignByAge, computeAgeRange, isAfterDeath, overlaps, type AgeRange, type EventTime } from './ageRange'
import { dateBounds, isPartialDate, type DatePrecision, type PartialDate } from './partialDate'
import shared from './ageRange.cases.json'

interface SharedEvent {
  anchor: 'age' | 'date'
  start_age?: number
  end_age?: number | null
  start_on?: string
  start_precision?: DatePrecision
  end_on?: string
  end_precision?: DatePrecision
}

function toEventTime(e: SharedEvent): EventTime {
  if (e.anchor === 'age') return { anchor: 'age', startAge: e.start_age!, endAge: e.end_age ?? null }
  return {
    anchor: 'date',
    start: { on: e.start_on!, precision: e.start_precision! },
    end: e.end_on ? { on: e.end_on, precision: e.end_precision! } : null,
  }
}

describe('computeAgeRange: DB 함수와 공유하는 사례', () => {
  for (const c of shared.cases) {
    it(c.name, () => {
      const birth = c.birth as PartialDate | null
      const got = computeAgeRange(toEventTime(c.event as SharedEvent), birth)
      expect(got).toEqual(c.expected ? { min: c.expected.age_min, max: c.expected.age_max } : null)
    })
  }
})

describe('partialDate', () => {
  it('정확도만큼의 구간', () => {
    expect(dateBounds({ on: '1914-01-01', precision: 'year' })).toEqual({
      lo: { y: 1914, m: 1, d: 1 },
      hi: { y: 1914, m: 12, d: 31 },
    })
    expect(dateBounds({ on: '1900-02-01', precision: 'month' }).hi).toEqual({ y: 1900, m: 2, d: 28 })
    expect(dateBounds({ on: '2000-02-01', precision: 'month' }).hi).toEqual({ y: 2000, m: 2, d: 29 })
    expect(dateBounds({ on: '1870-01-01', precision: 'decade' }).hi).toEqual({ y: 1879, m: 12, d: 31 })
  })

  it('정확도보다 작은 단위가 01이 아니면 잘못된 값', () => {
    expect(isPartialDate({ on: '1914-01-01', precision: 'year' })).toBe(true)
    expect(isPartialDate({ on: '1914-03-01', precision: 'year' })).toBe(false)
    expect(isPartialDate({ on: '1905-06-15', precision: 'month' })).toBe(false)
    expect(isPartialDate({ on: '1875-01-01', precision: 'decade' })).toBe(false)
    expect(isPartialDate({ on: '1900-02-29', precision: 'day' })).toBe(false)
    expect(isPartialDate({ on: '1914', precision: 'year' })).toBe(false)
    expect(isPartialDate({ on: '1914-01-01', precision: 'century' })).toBe(false)
  })

  it('100년 이전 연도도 그 연도로 계산한다', () => {
    const r = computeAgeRange(
      { anchor: 'date', start: { on: '0050-01-01', precision: 'year' } },
      { on: '0010-01-01', precision: 'year' },
    )
    expect(r).toEqual({ min: 39, max: 41 })
  })
})

describe('나이 구간 도우미', () => {
  it('겹침은 양 끝을 포함한다', () => {
    expect(overlaps({ min: 34, max: 35 }, { min: 35, max: 36 })).toBe(true)
    expect(overlaps({ min: 34, max: 34.9 }, { min: 35, max: 36 })).toBe(false)
  })

  it('사망 구간 안의 나이는 사망 이후로 보지 않는다', () => {
    const death: AgeRange = { min: 75.5, max: 76.5 }
    expect(isAfterDeath(76, death)).toBe(false)
    expect(isAfterDeath(77, death)).toBe(true)
    expect(isAfterDeath(120, null)).toBe(false)
  })

  it('alignByAge: 이른 나이 → 좁은 범위 순, 구간과 겹치는 것만', () => {
    const lives = [
      { personId: 'a', events: [{ id: 'a1', ageRange: { min: 34, max: 36 } }, { id: 'a2', ageRange: { min: 50, max: 50 } }] },
      { personId: 'b', events: [{ id: 'b1', ageRange: { min: 34, max: 34.5 } }, { id: 'b2', ageRange: { min: 20, max: 20 } }] },
    ]
    expect(alignByAge(lives).map((r) => r.event.id)).toEqual(['b2', 'b1', 'a1', 'a2'])
    expect(alignByAge(lives, { min: 34.5, max: 35.5 }).map((r) => `${r.personId}:${r.event.id}`)).toEqual([
      'b:b1',
      'a:a1',
    ])
  })
})
