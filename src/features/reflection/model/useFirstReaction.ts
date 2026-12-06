import { useEffect, useState } from 'react'
import type { Reaction, SelfLife } from '../../../domain/types'
import { motionMs } from '../../../shared/lib/motion'

/** 바늘이 멈춘 뒤 첫 반응 질문까지 */
const FIRST_REACTION_DELAY_MS = 2000

/**
 * 첫 반응 질문: 첫 방문에 현재(NOW)에서 바늘이 멈추고 2초 뒤 한 번 묻는다.
 * 물어본 시각을 바로 저장해 다시 묻지 않는다. 바늘을 잡으면(NOW를 벗어나면) 고르지 않아도 사라진다.
 */
export function useFirstReaction(
  atNow: boolean,
  data: SelfLife | null,
  handTransitionMs: number,
  update: (fn: (d: SelfLife) => SelfLife) => void,
) {
  const [firstReactionOpen, setFirstReactionOpen] = useState(false)
  const firstReactionPending = atNow && data !== null && data.firstReactionAskedAt === null
  const firstReactionDelay = motionMs(handTransitionMs) + FIRST_REACTION_DELAY_MS
  useEffect(() => {
    if (!firstReactionPending) return
    const id = window.setTimeout(() => {
      setFirstReactionOpen(true)
      update((d) => ({ ...d, firstReactionAskedAt: new Date().toISOString() }))
    }, firstReactionDelay)
    return () => window.clearTimeout(id)
  }, [firstReactionPending, firstReactionDelay, update])

  const showFirstReaction = firstReactionOpen && atNow
  const onSelectFirstReaction = (r: Reaction) => {
    update((d) => ({ ...d, firstReaction: r }))
    setFirstReactionOpen(false)
  }
  return { showFirstReaction, onSelectFirstReaction }
}
