import { useEffect, useRef, type Dispatch } from 'react'
import { degPerYear } from '../../../domain/time/clock'
import type { Action } from './reducer'

/** 키보드 조작이 멈춘 뒤 손 뗀 것으로 간주하는 시간 */
const KEY_IDLE_MS = 500

/**
 * 키보드 ← → 로 바늘을 deltaYears만큼 옮긴다.
 * 조작이 KEY_IDLE_MS 동안 멈추면 드래그를 끝낸 것과 같이 SCRUB_END를 보낸다.
 */
export function useKeyStep(dispatch: Dispatch<Action>, currentAngle: number, lifeSpan: number) {
  const keyIdleTimer = useRef<number | null>(null)

  const keyStep = (deltaYears: number) => {
    dispatch({ type: 'KEY_STEP', deltaAngle: deltaYears * degPerYear(lifeSpan) })
    if (keyIdleTimer.current !== null) window.clearTimeout(keyIdleTimer.current)
    keyIdleTimer.current = window.setTimeout(() => {
      keyIdleTimer.current = null
      dispatch({ type: 'SCRUB_END', currentAngle, lifeSpan })
    }, KEY_IDLE_MS)
  }
  useEffect(
    () => () => {
      if (keyIdleTimer.current !== null) window.clearTimeout(keyIdleTimer.current)
    },
    [],
  )

  return keyStep
}
