import { useEffect, useRef, type Dispatch } from 'react'
import { nearestDot, type DotLayout } from './dots'
import type { Action } from './reducer'

const TOOLTIP_MS = 1500

/**
 * 툴팁: 드래그·탐색 중 바늘이 점을 ±3° 이내로 지나면 그 점을 1.5초 강조한다.
 * 날아가는 중인 점(flyingId)은 아직 툴팁 대상이 아니다.
 */
export function useDotTooltip(
  handAngle: number,
  isScrubbing: boolean,
  isExploring: boolean,
  dots: readonly DotLayout[],
  flyingId: string | null,
  dispatch: Dispatch<Action>,
): void {
  const lastNearId = useRef<string | null>(null)
  const tooltipTimer = useRef<number | null>(null)
  useEffect(() => {
    const clearTimer = () => {
      if (tooltipTimer.current !== null) {
        window.clearTimeout(tooltipTimer.current)
        tooltipTimer.current = null
      }
    }
    if (!isScrubbing && !isExploring) {
      lastNearId.current = null
      clearTimer()
      return
    }
    const near = nearestDot(
      handAngle,
      flyingId ? dots.filter((d) => d.id !== flyingId) : dots,
    )
    if (!near) {
      lastNearId.current = null
      clearTimer()
      dispatch({ type: 'SET_HIGHLIGHT', id: null })
      return
    }
    if (near.id === lastNearId.current) return
    lastNearId.current = near.id
    clearTimer()
    dispatch({ type: 'SET_HIGHLIGHT', id: near.id })
    tooltipTimer.current = window.setTimeout(() => {
      tooltipTimer.current = null
      dispatch({ type: 'SET_HIGHLIGHT', id: null })
    }, TOOLTIP_MS)
  }, [handAngle, isScrubbing, isExploring, dots, flyingId, dispatch])
}
