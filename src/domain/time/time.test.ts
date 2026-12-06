import { describe, expect, it } from 'vitest'
import type { LifeEvent } from '../types'
import { ageFromBirthDate, birthDateRange, canUseLifeSpan, parseBirthDate, roundAge, validateBirthDate } from './age'
import { ageToAngle, ageToMinutes, angleToAge, classifyPosition, clampAngle, computeDelta, degPerYear, nextHandAngle, normalizeAngle } from './clock'
import { arcPath, polarToXY } from '../../shared/lib/polar'
import { isInBezel, pointerAngle } from '../../features/life-clock/model/geometry'
import { layoutDots } from '../../features/life-clock/model/dots'
import { formatAgeTime, formatAgeTimeLong, formatAriaValueText, formatDelta, formatTimeLong, formatTimeShort } from '../../shared/copy/format'

describe('나이 ↔ 분 ↔ 각도', () => {
  it('50세 → 720분 → 180°', () => {
    expect(ageToMinutes(50)).toBe(720)
    expect(ageToAngle(50)).toBe(180)
    expect(angleToAge(180)).toBe(50)
  })

  it('25세 → 06:00, 0세 → 0°, 100세 → 360°', () => {
    expect(formatTimeShort(ageToMinutes(25))).toBe('오전 6:00')
    expect(ageToAngle(0)).toBe(0)
    expect(ageToAngle(100)).toBe(360)
    expect(ageToAngle(120)).toBe(360)
  })

  it('34세 → 489.6분 → 오전 8:09', () => {
    expect(ageToMinutes(34)).toBeCloseTo(489.6, 5)
    expect(formatTimeShort(ageToMinutes(34))).toBe('오전 8:09')
    expect(formatTimeLong(ageToMinutes(34))).toBe('오전 8시 09분')
    expect(formatAgeTime(34.2)).toBe('34세 · 오전 8:12')
    expect(formatAgeTimeLong(34)).toBe('34세 (오전 8시 09분)')
    expect(formatAriaValueText(34)).toBe('34세, 오전 8시 09분')
  })

  it('65세 → 오후 3시 36분, 50세 → 오후 12시 00분', () => {
    expect(formatTimeLong(ageToMinutes(65))).toBe('오후 3시 36분')
    expect(formatTimeLong(ageToMinutes(50))).toBe('오후 12시 00분')
    expect(formatTimeShort(ageToMinutes(0))).toBe('오전 12:00')
  })

  it('생년월일 → 소수 나이', () => {
    const today = new Date(2026, 9, 25)
    expect(ageFromBirthDate('1976-10-25', today)).toBeCloseTo(50, 1)
    expect(ageFromBirthDate('2026-10-25', today)).toBe(0)
    expect(ageFromBirthDate('2030-01-01', today)).toBe(0)
    expect(parseBirthDate('2026-02-30')).toBeNull()
    expect(parseBirthDate('not-a-date')).toBeNull()
  })

  it('소수 1자리 반올림', () => {
    expect(roundAge(34.26)).toBe(34.3)
    expect(roundAge(-1)).toBe(0)
  })
})

describe('각도 경계', () => {
  it('0°~360° 클램프, 정규화', () => {
    expect(clampAngle(-10)).toBe(0)
    expect(clampAngle(370)).toBe(360)
    expect(clampAngle(Number.NaN)).toBe(0)
    expect(normalizeAngle(-90)).toBe(270)
    expect(normalizeAngle(450)).toBe(90)
  })

  it('포인터 각도: 12시=0°, 3시=90°, 6시=180°, 9시=270°', () => {
    expect(pointerAngle(200, 200, 200, 50)).toBeCloseTo(0)
    expect(pointerAngle(200, 200, 350, 200)).toBeCloseTo(90)
    expect(pointerAngle(200, 200, 200, 350)).toBeCloseTo(180)
    expect(pointerAngle(200, 200, 50, 200)).toBeCloseTo(270)
  })

  it('360°→0° 경계를 넘는 점프는 끝으로 클램프', () => {
    expect(nextHandAngle(355, 2)).toBe(360) // 시계방향으로 넘어감 → 100세에서 멈춤
    expect(nextHandAngle(360, 5)).toBe(360)
    expect(nextHandAngle(3, 358)).toBe(0) // 반시계로 넘어감 → 0세에서 멈춤
    expect(nextHandAngle(0, 350)).toBe(0)
    expect(nextHandAngle(100, 120)).toBe(120)
    expect(nextHandAngle(180, 10)).toBe(10)
  })

  it('베젤 링 판정 (0.85R ~ 1.15R)', () => {
    expect(isInBezel(200, 200, 150, 200, 50)).toBe(true) // d = 150
    expect(isInBezel(200, 200, 150, 200, 200)).toBe(false) // 중앙
    expect(isInBezel(200, 200, 150, 200, 20)).toBe(false) // d = 180 > 172.5
    expect(isInBezel(200, 200, 150, 200, 70)).toBe(true) // d = 130 > 127.5
  })

  it('극좌표와 호 path', () => {
    const p = polarToXY(200, 200, 150, 90)
    expect(p.x).toBeCloseTo(350)
    expect(p.y).toBeCloseTo(200)
    expect(arcPath(200, 200, 144, 180, 180)).toBe('')
    expect(arcPath(200, 200, 144, 180, 90)).toMatch(/^M .* A 144 144 0 0 1 /)
    expect(arcPath(200, 200, 144, 10, 300)).toMatch(/ A 144 144 0 1 1 /)
  })
})

describe('과거/미래/현재 판정', () => {
  it('±0.5세 안은 현재', () => {
    expect(classifyPosition(49.6, 50)).toBe('now')
    expect(classifyPosition(50.4, 50)).toBe('now')
    expect(classifyPosition(49.4, 50)).toBe('past')
    expect(classifyPosition(50.6, 50)).toBe('future')
  })

  it('Delta 문구', () => {
    expect(formatDelta(computeDelta(30, 50))).toBe('현재보다 20년 전 (-4시간 48분)')
    expect(formatDelta(computeDelta(65, 50))).toBe('현재보다 15년 후 (+3시간 36분)')
    expect(formatDelta(computeDelta(50.2, 50))).toBe('')
    expect(computeDelta(50.2, 50).position).toBe('now')
    expect(formatDelta(computeDelta(49, 50))).toBe('현재보다 1년 전 (-14분)')
  })
})

describe('기준 수명 80년', () => {
  it('40세 → 12:00 → 180°, 20세 → 06:00', () => {
    expect(ageToMinutes(40, 80)).toBe(720)
    expect(ageToAngle(40, 80)).toBe(180)
    expect(angleToAge(180, 80)).toBe(40)
    expect(formatTimeShort(ageToMinutes(20, 80))).toBe('오전 6:00')
    expect(ageToAngle(85, 80)).toBe(360)
    expect(degPerYear(80)).toBe(4.5)
    expect(degPerYear()).toBe(3.6)
  })

  it('Delta 분은 기준 수명에 맞춰 계산', () => {
    // 80년 기준 1년 = 18분, 20년 = 6시간
    expect(formatDelta(computeDelta(20, 40, 80))).toBe('현재보다 20년 전 (-6시간 0분)')
    expect(formatDelta(computeDelta(41, 40, 80))).toBe('현재보다 1년 후 (+18분)')
    expect(formatAgeTime(40, 80)).toBe('40세 · 오후 12:00')
  })

  it('기준 수명 밖의 기록은 그리지 않는다', () => {
    const event = (id: string, startAge: number, recordedAt: string): LifeEvent => ({
      id,
      kind: 'past',
      eventType: 'memory',
      anchor: 'age',
      startAge,
      endAge: null,
      title: id,
      recordedAt,
    })
    const traces = [event('a', 30, '2026-01-01T00:00:00Z'), event('b', 90, '2026-01-02T00:00:00Z')]
    expect(layoutDots(traces, 80).map((d) => d.id)).toEqual(['a'])
    expect(layoutDots(traces, 80)[0]!.angle).toBe(135)
    expect(layoutDots(traces).map((d) => d.id)).toEqual(['a', 'b'])
  })

  it('이미 지난 기준 수명은 고를 수 없다', () => {
    expect(canUseLifeSpan(79.9, 80)).toBe(true)
    expect(canUseLifeSpan(80, 80)).toBe(false)
    expect(canUseLifeSpan(85, 100)).toBe(true)
  })
})

describe('생년월일 입력', () => {
  it('어제까지, 100세 미만', () => {
    const today = new Date(2026, 10, 28)
    expect(birthDateRange(today)).toEqual({ min: '1926-11-29', max: '2026-11-27' })
    expect(validateBirthDate('', today)).toBe('required')
    expect(validateBirthDate('2026-11-28', today)).toBe('future')
    expect(validateBirthDate('1926-11-27', today)).toBe('tooOld')
    expect(validateBirthDate('1990-05-05', today)).toBeNull()
  })
})
