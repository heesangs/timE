// 기록(점)을 시계 위에 배치하고, 바늘에 가까운 점을 찾는다.
import type { EventKind, LifeEvent } from '../../../domain/types'
import { LIFE_SPAN_YEARS } from '../../../domain/time/age'
import { ageToAngle, NOW_SNAP_YEARS } from '../../../domain/time/clock'

/** 바늘과 점의 각도 차이가 이 값 이내면 툴팁을 띄운다. */
export const DOT_TOOLTIP_DEG = 3
/** 같은 나이(±0.5세)의 점은 이 만큼 바깥으로 밀어 표시한다. */
export const DOT_OVERLAP_OFFSET = 4

// ---- 점(기록) -------------------------------------------------------------

export interface DotLayout {
  id: string
  angle: number
  /** 겹침으로 바깥으로 밀린 px (viewBox 단위) */
  radiusOffset: number
  kind: EventKind
  text: string
}

/** 기준 수명 안에 있는 기록인지. 밖의 기록은 지우지 않고 숨긴다. */
export function isEventInLifeSpan(event: Pick<LifeEvent, 'startAge'>, lifeSpan: number = LIFE_SPAN_YEARS): boolean {
  return event.startAge <= lifeSpan
}

/**
 * 저장 순서대로 배치하고, 같은 나이(±0.5세)의 이전 점 개수만큼 바깥으로 민다.
 * 기준 수명 밖의 기록은 그리지 않는다.
 */
export function layoutDots(events: readonly LifeEvent[], lifeSpan: number = LIFE_SPAN_YEARS): DotLayout[] {
  const sorted = events
    .filter((e) => isEventInLifeSpan(e, lifeSpan))
    .sort((a, b) => a.recordedAt.localeCompare(b.recordedAt))
  return sorted.map((t, i) => {
    let overlaps = 0
    for (let j = 0; j < i; j++) {
      const prev = sorted[j]
      if (prev && Math.abs(prev.startAge - t.startAge) <= NOW_SNAP_YEARS) overlaps += 1
    }
    return {
      id: t.id,
      angle: ageToAngle(t.startAge, lifeSpan),
      radiusOffset: overlaps * DOT_OVERLAP_OFFSET,
      kind: t.kind,
      text: t.title,
    }
  })
}

/** 바늘 각도와 ±DOT_TOOLTIP_DEG 이내인 점 중 가장 가까운 하나. 없으면 null. */
export function nearestDot<T extends { angle: number }>(
  handAngle: number,
  dots: readonly T[],
  withinDeg: number = DOT_TOOLTIP_DEG,
): T | null {
  let best: T | null = null
  let bestDiff = Infinity
  for (const dot of dots) {
    const diff = Math.abs(dot.angle - handAngle)
    if (diff <= withinDeg && diff < bestDiff) {
      best = dot
      bestDiff = diff
    }
  }
  return best
}
