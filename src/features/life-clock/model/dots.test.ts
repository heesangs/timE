import { describe, expect, it } from 'vitest'
import type { EventKind, LifeEvent } from '../../../domain/types'
import { layoutDots, nearestDot } from './dots'

describe('점(Trace)', () => {
  const t = (id: string, startAge: number, recordedAt: string, kind: EventKind = 'past'): LifeEvent => ({
    id,
    kind,
    eventType: kind === 'past' ? 'memory' : 'wish',
    anchor: 'age',
    startAge,
    endAge: null,
    title: id,
    recordedAt,
  })

  it('겹치는 점은 4px씩 바깥으로', () => {
    const dots = layoutDots([
      t('b', 34.2, '2026-01-02T00:00:00Z'),
      t('a', 34.0, '2026-01-01T00:00:00Z'),
      t('c', 60, '2026-01-03T00:00:00Z', 'plan'),
      t('d', 34.4, '2026-01-04T00:00:00Z'),
    ])
    expect(dots.map((d) => d.id)).toEqual(['a', 'b', 'c', 'd'])
    expect(dots.map((d) => d.radiusOffset)).toEqual([0, 4, 0, 8])
    expect(dots[2]!.angle).toBe(216)
  })

  it('±3° 이내 가장 가까운 점', () => {
    const dots = [
      { id: 'x', angle: 100 },
      { id: 'y', angle: 104 },
      { id: 'z', angle: 110 },
    ]
    expect(nearestDot(102.5, dots)?.id).toBe('y')
    expect(nearestDot(101, dots)?.id).toBe('x')
    expect(nearestDot(108, dots)?.id).toBe('z')
    expect(nearestDot(120, dots)).toBeNull()
  })
})
