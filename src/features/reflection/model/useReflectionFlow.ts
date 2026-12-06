import { useEffect, useRef } from 'react'
import type { Reaction, SelfLife } from '../../../domain/types'
import { motionMs } from '../../../shared/lib/motion'
import { useDwell } from '../../../shared/lib/useDwell'

/** 비교 문구를 보여준 뒤 현재로 돌아가기까지 */
const REFLECTION_LINGER_MS = 4000

/**
 * 관점 질문: 바늘이 현재로 돌아온 뒤 카드를 띄우고, 고르면 저장한 다음
 * 비교 문구를 4초 보여주고 onDone을 부른다. 관점 질문 상태를 벗어나면 대기 중인 타이머를 취소한다.
 */
export function useReflectionFlow(
  inReflection: boolean,
  handTransitionMs: number,
  update: (fn: (d: SelfLife) => SelfLife) => void,
  onDone: () => void,
) {
  const reflectionReady = useDwell(inReflection, motionMs(handTransitionMs) + 100)
  const reflectionTimer = useRef<number | null>(null)
  useEffect(() => {
    if (!inReflection && reflectionTimer.current !== null) {
      window.clearTimeout(reflectionTimer.current)
      reflectionTimer.current = null
    }
  }, [inReflection])
  const onSelectReflection = (after: Reaction) => {
    update((d) => ({
      ...d,
      reflections: [...d.reflections, { before: d.firstReaction, after, createdAt: new Date().toISOString() }],
    }))
    reflectionTimer.current = window.setTimeout(() => {
      reflectionTimer.current = null
      onDone()
    }, REFLECTION_LINGER_MS)
  }
  return { reflectionReady, onSelectReflection }
}
