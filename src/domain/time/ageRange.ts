// 사건의 나이 범위 (docs/DATABASE.md 3.2, ADR-005).
// DB 함수 private.compute_age_range와 같은 규칙이어야 한다. 사례는 ageRange.cases.json에 함께 둔다.
import { YEAR_DAYS } from './age'
import { dateBounds, daysBetween, type PartialDate } from './partialDate'

/** 양 끝을 포함하는 나이 구간 (소수 2자리). 정확도가 낮을수록 넓다. */
export interface AgeRange {
  min: number
  max: number
}

/** 사용자 기록·계획: 나이 자체가 원본이다. 생년월일을 바꿔도 나이가 유지된다. */
export interface AgeAnchor {
  anchor: 'age'
  startAge: number
  endAge?: number | null
}

/** 인물 사건: 날짜가 원본이고 나이는 생년월일에서 계산한다. */
export interface DateAnchor {
  anchor: 'date'
  start: PartialDate
  end?: PartialDate | null
}

export type EventTime = AgeAnchor | DateAnchor

/**
 * 사건의 나이 범위. 계산할 수 없으면 null
 * (날짜 기준인데 생년월일이 없음, 끝이 시작보다 앞섬, 사건이 출생보다 확실히 앞섬).
 * 날짜 기준: 최소 = 사건 구간의 시작 − 출생 구간의 끝, 최대 = 사건(또는 끝) 구간의 끝 − 출생 구간의 시작.
 * 최소가 0보다 작으면 0으로 올린다 (출생 전 사건은 없다).
 */
export function computeAgeRange(time: EventTime, birth: PartialDate | null): AgeRange | null {
  if (time.anchor === 'age') {
    const max = time.endAge ?? time.startAge
    if (max < time.startAge) return null
    return { min: round2(time.startAge), max: round2(max) }
  }
  if (!birth) return null
  const b = dateBounds(birth)
  const start = dateBounds(time.start)
  const last = time.end ? dateBounds(time.end) : start
  if (daysBetween(start.lo, last.hi) < 0) return null
  const min = Math.max(0, daysBetween(b.hi, start.lo) / YEAR_DAYS)
  const max = daysBetween(b.lo, last.hi) / YEAR_DAYS
  if (max < 0) return null
  return { min: round2(min), max: round2(max) }
}

/** 두 나이 구간이 겹치는지 (양 끝 포함). */
export function overlaps(a: AgeRange, b: AgeRange): boolean {
  return a.min <= b.max && b.min <= a.max
}

/** 이 나이가 확실히 사망 이후인지. 사망 나이 구간 안이면 아직 모른다고 보고 false. */
export function isAfterDeath(age: number, death: AgeRange | null): boolean {
  return death !== null && age > death.max
}

/**
 * 여러 사람의 사건을 절대 나이 축에 나란히 놓는다 (ADR-013: 35세 대 35세).
 * range가 있으면 그 구간과 겹치는 사건만 남긴다. 나이가 이른 것부터, 같으면 범위가 좁은(확실한) 것부터.
 */
export function alignByAge<E extends { ageRange: AgeRange }>(
  lives: readonly { personId: string; events: readonly E[] }[],
  range?: AgeRange,
): { personId: string; event: E }[] {
  return lives
    .flatMap((life) => life.events.map((event) => ({ personId: life.personId, event })))
    .filter(({ event }) => !range || overlaps(event.ageRange, range))
    .sort(
      (a, b) =>
        a.event.ageRange.min - b.event.ageRange.min ||
        a.event.ageRange.max - a.event.ageRange.min - (b.event.ageRange.max - b.event.ageRange.min),
    )
}

function round2(n: number): number {
  return Math.round(n * 100) / 100
}
