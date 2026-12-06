// 일부만 아는 날짜. 인물 사건은 연도만, 연·월만 아는 경우가 많다 (docs/DATABASE.md 3.1).
// 모르는 부분은 내려서 저장한다: 연도만 알면 'YYYY-01-01' + 'year'.
// 날짜 계산은 시간대와 일광 절약 시간의 영향을 받지 않도록 UTC 날짜 수로 한다.

export type DatePrecision = 'day' | 'month' | 'year' | 'decade'

export interface PartialDate {
  on: string // 'YYYY-MM-DD', 정확도보다 작은 단위는 01
  precision: DatePrecision
}

/** 달력 날짜 하나 (양 끝을 포함하는 구간의 한쪽 끝). */
export interface CalendarDate {
  y: number
  m: number // 1~12
  d: number
}

export const DATE_PRECISIONS: readonly DatePrecision[] = ['day', 'month', 'year', 'decade']

export function isDatePrecision(v: unknown): v is DatePrecision {
  return v === 'day' || v === 'month' || v === 'year' || v === 'decade'
}

/** 'YYYY-MM-DD' → 달력 날짜. 없는 날짜(2월 30일 등)면 null. */
export function parseCalendarDate(on: string): CalendarDate | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(on)
  if (!match) return null
  const y = Number(match[1])
  const m = Number(match[2])
  const d = Number(match[3])
  if (m < 1 || m > 12 || d < 1 || d > daysInMonth(y, m)) return null
  return { y, m, d }
}

/** 형식이 맞고, 정확도보다 작은 단위가 내려져(01) 있는지. */
export function isPartialDate(v: unknown): v is PartialDate {
  if (!v || typeof v !== 'object') return false
  const pd = v as Record<string, unknown>
  if (typeof pd.on !== 'string' || !isDatePrecision(pd.precision)) return false
  const date = parseCalendarDate(pd.on)
  if (!date) return false
  switch (pd.precision) {
    case 'day':
      return true
    case 'month':
      return date.d === 1
    case 'year':
      return date.m === 1 && date.d === 1
    case 'decade':
      return date.y % 10 === 0 && date.m === 1 && date.d === 1
  }
}

/** 정확도만큼의 구간 [lo, hi]. 양 끝을 포함한다. 예: 1914 + year → 1914-01-01 ~ 1914-12-31. */
export function dateBounds(pd: PartialDate): { lo: CalendarDate; hi: CalendarDate } {
  const date = parseCalendarDate(pd.on)
  if (!date) throw new Error('invalid partial date')
  const { y, m } = date
  switch (pd.precision) {
    case 'day':
      return { lo: date, hi: date }
    case 'month':
      return { lo: { y, m, d: 1 }, hi: { y, m, d: daysInMonth(y, m) } }
    case 'year':
      return { lo: { y, m: 1, d: 1 }, hi: { y, m: 12, d: 31 } }
    case 'decade': {
      const start = y - (y % 10)
      return { lo: { y: start, m: 1, d: 1 }, hi: { y: start + 9, m: 12, d: 31 } }
    }
  }
}

/** b - a (일). */
export function daysBetween(a: CalendarDate, b: CalendarDate): number {
  return (utcTime(b.y, b.m, b.d) - utcTime(a.y, a.m, a.d)) / 86_400_000
}

function daysInMonth(y: number, m: number): number {
  return new Date(utcTime(y, m + 1, 0)).getUTCDate()
}

/** Date.UTC는 0~99년을 1900년대로 읽으므로 setUTCFullYear로 만든다. */
function utcTime(y: number, m: number, d: number): number {
  const t = new Date(0)
  t.setUTCFullYear(y, m - 1, d)
  return t.getTime()
}
