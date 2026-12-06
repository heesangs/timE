// 기준 수명, 생년월일, 나이 계산. 전부 순수 함수.
// 기준 수명(lifeSpan)은 사용자가 설정에서 고른다. 생략하면 100년.
import type { LifeSpan } from '../types'

export const LIFE_SPAN_YEARS: LifeSpan = 100
/** 설정에서 고를 수 있는 기준 수명 */
export const LIFE_SPAN_OPTIONS: readonly LifeSpan[] = [100, 80]
/** 생년월일로 받을 수 있는 최대 나이 (가장 긴 기준 수명) */
export const MAX_AGE_YEARS = 100
export const DAY_MS = 86_400_000
export const YEAR_DAYS = 365.25

export function isLifeSpan(v: unknown): v is LifeSpan {
  return v === 100 || v === 80
}

// ---- 나이 ----------------------------------------------------------------

/** 'YYYY-MM-DD' → 로컬 자정 Date. 잘못된 형식이면 null. */
export function parseBirthDate(birthDate: string): Date | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(birthDate)
  if (!m) return null
  const y = Number(m[1])
  const mo = Number(m[2])
  const d = Number(m[3])
  const date = new Date(y, mo - 1, d)
  if (date.getFullYear() !== y || date.getMonth() !== mo - 1 || date.getDate() !== d) return null
  return date
}

/** 소수 나이. (today - birthDate) / 365.25일. 0 미만은 0으로. */
export function ageFromBirthDate(birthDate: string, today: Date = new Date()): number {
  const birth = parseBirthDate(birthDate)
  if (!birth) return 0
  const days = (today.getTime() - birth.getTime()) / DAY_MS
  return Math.max(0, days / YEAR_DAYS)
}

export type BirthDateError = 'required' | 'future' | 'tooOld'

/** 생년월일 유효성: 과거 날짜, 100세 미만. */
export function validateBirthDate(value: string, today: Date = new Date()): BirthDateError | null {
  if (!value) return 'required'
  const date = parseBirthDate(value)
  if (!date) return 'required'
  const startOfToday = new Date(today.getFullYear(), today.getMonth(), today.getDate())
  if (date.getTime() >= startOfToday.getTime()) return 'future'
  if (ageFromBirthDate(value, today) >= MAX_AGE_YEARS) return 'tooOld'
  return null
}

function toInputDate(d: Date): string {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

/** 생년월일 입력의 min/max ('YYYY-MM-DD'): 어제까지, 100세 미만. */
export function birthDateRange(today: Date = new Date()): { min: string; max: string } {
  return {
    max: toInputDate(new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)),
    min: toInputDate(new Date(today.getFullYear() - MAX_AGE_YEARS, today.getMonth(), today.getDate() + 1)),
  }
}

/** 현재 나이로 이 기준 수명을 고를 수 있는지 (이미 지난 수명은 고를 수 없다). */
export function canUseLifeSpan(currentAge: number, lifeSpan: LifeSpan): boolean {
  return currentAge < lifeSpan
}

export function clampAge(age: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return Math.min(lifeSpan, Math.max(0, age))
}

/** 표시용 정수 나이. */
export function displayAge(age: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return Math.floor(clampAge(age, lifeSpan))
}

/** 소수 1자리로 반올림한 나이 (Trace.age 저장용). */
export function roundAge(age: number, lifeSpan: number = LIFE_SPAN_YEARS): number {
  return Math.round(clampAge(age, lifeSpan) * 10) / 10
}
