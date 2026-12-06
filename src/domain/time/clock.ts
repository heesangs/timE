// 나이 ↔ 하루 중 분 ↔ 바늘 각도 변환과 과거/현재/미래 판정. 전부 순수 함수.
import type { Position } from '../types'
import { clampAge, LIFE_SPAN_YEARS } from './age'

export const MINUTES_PER_DAY = 1440
/** 현재 마커 ±0.5세는 '현재'로 본다. */
export const NOW_SNAP_YEARS = 0.5

// ---- 변환 ----------------------------------------------------------------

export function ageToMinutes(age: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return (clampAge(age, lifeSpan) / lifeSpan) * MINUTES_PER_DAY
}

export function minutesToAge(minutes: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return (minutes / MINUTES_PER_DAY) * lifeSpan
}

/** 12시 방향 = 0°, 시계방향. 0~360. */
export function ageToAngle(age: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return (clampAge(age, lifeSpan) / lifeSpan) * 360
}

export function angleToAge(angle: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return (clampAngle(angle) / 360) * lifeSpan
}

/** 각도 → 하루 중 분. 기준 수명과 무관하다. */
export function angleToMinutes(angle: number): number {
  return (clampAngle(angle) / 360) * MINUTES_PER_DAY
}

/** 나이 1년이 차지하는 각도 */
export function degPerYear(lifeSpan: number = LIFE_SPAN_YEARS): number {
  return 360 / lifeSpan
}

/** 0°~360° 범위로 클램프 (기준 수명 이후로는 돌릴 수 없다). */
export function clampAngle(angle: number): number {
  if (Number.isNaN(angle)) return 0
  return Math.min(360, Math.max(0, angle))
}

/** 임의 각도를 [0, 360) 로 정규화. */
export function normalizeAngle(angle: number): number {
  const a = angle % 360
  return a < 0 ? a + 360 : a
}

/**
 * 드래그 중 다음 바늘 각도. 직전 각도와 180° 이상 차이 나는 점프는
 * 360°↔0° 경계를 넘은 것이므로 가까운 쪽 끝(0 또는 360)으로 클램프한다.
 */
export function nextHandAngle(prev: number, raw: number): number {
  const next = normalizeAngle(raw)
  const diff = next - prev
  if (Math.abs(diff) >= 180) {
    return diff < 0 ? 360 : 0
  }
  return clampAngle(next)
}

// ---- 표시 ----------------------------------------------------------------

export interface TimeParts {
  hour24: number // 0~24
  minute: number // 0~59
  isPm: boolean // 오후(12:00 이후)인지. 표시 문구는 shared/copy의 포맷 함수가 만든다.
  hour12: number // 1~12
  mm: string // '09'
}

/** 하루 중 분 → 시:분. 분은 floor (34세 = 489.6분 → 8:09). */
export function minutesToTimeParts(minutes: number): TimeParts {
  const total = Math.min(MINUTES_PER_DAY, Math.max(0, minutes))
  const hour24 = Math.floor(total / 60)
  const minute = Math.floor(total - hour24 * 60)
  // 24:00은 자정으로 표기한다.
  const h = hour24 % 24
  const hour12 = h % 12 === 0 ? 12 : h % 12
  return { hour24, minute, isPm: h >= 12, hour12, mm: String(minute).padStart(2, '0') }
}

// ---- 판정 ----------------------------------------------------------------

export function classifyPosition(exploreAge: number, currentAge: number): Position {
  if (exploreAge < currentAge - NOW_SNAP_YEARS) return 'past'
  if (exploreAge > currentAge + NOW_SNAP_YEARS) return 'future'
  return 'now'
}

export interface Delta {
  position: Position
  years: number // 반올림한 정수 (절대값)
  minutes: number // 절대값, 소수
  /** 반올림한 년수를 시간·분으로 (표시용). 문구는 shared/copy의 formatDelta가 만든다. */
  hours: number
  mins: number
}

export function computeDelta(
  exploreAge: number,
  currentAge: number,
  lifeSpan: number = LIFE_SPAN_YEARS,
): Delta {
  const position = classifyPosition(exploreAge, currentAge)
  const diffYears = exploreAge - currentAge
  const years = Math.round(Math.abs(diffYears))
  // 분은 반올림한 년수 기준으로 계산해 "20년 전 (-4시간 48분)"처럼 문구가 서로 맞게 한다.
  const absMin = (years / lifeSpan) * MINUTES_PER_DAY
  let h = Math.floor(absMin / 60)
  let m = Math.round(absMin - h * 60)
  if (m === 60) {
    h += 1
    m = 0
  }
  return { position, years, minutes: absMin, hours: h, mins: m }
}
