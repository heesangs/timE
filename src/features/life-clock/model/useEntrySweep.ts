import { useEffect, useState, type Dispatch } from 'react'
import type { Action } from './reducer'

/**
 * 진입 연출: 바늘이 00:00에서 현재까지 회전한다.
 * 저장된 데이터로 시작하면 첫 렌더 직후 한 번, 생년월일을 입력하면 `startSweep()` 때마다 돈다.
 * `revealStagger`는 재방문(저장된 데이터로 시작)일 때 점을 순차 등장시킬지.
 */
export function useEntrySweep(hasSavedData: boolean, currentAngle: number, dispatch: Dispatch<Action>) {
  const [sweepKey, setSweepKey] = useState(() => (hasSavedData ? 1 : 0))
  const [revealStagger] = useState(() => hasSavedData)
  useEffect(() => {
    if (sweepKey === 0) return
    let raf2 = 0
    const raf1 = requestAnimationFrame(() => {
      raf2 = requestAnimationFrame(() => dispatch({ type: 'SET_HAND', angle: currentAngle }))
    })
    return () => {
      cancelAnimationFrame(raf1)
      cancelAnimationFrame(raf2)
    }
    // sweepKey가 바뀔 때만 실행한다. currentAngle은 그 시점의 값을 쓴다.
  }, [sweepKey]) // eslint-disable-line react-hooks/exhaustive-deps

  const startSweep = () => setSweepKey((k) => k + 1)
  return { revealStagger, startSweep }
}
