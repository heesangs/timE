import { useEffect, useRef, useState, type RefObject } from 'react'
import type { LifeEvent, SelfLife, TraceKind } from '../domain/types'
import { roundAge } from '../domain/time/age'
import { layoutDots } from '../features/life-clock/model/dots'
import { CX, CY, DOT_RADIUS, VIEW } from '../features/life-clock/model/geometry'
import type { Point } from '../features/traces/ui/DotFlight'
import { newId } from '../shared/lib/id'
import { polarToXY } from '../shared/lib/polar'
import { useDwell } from '../shared/lib/useDwell'

const DWELL_MS = 500 // 손 뗀 뒤 질문 카드까지
const SUBMITTED_LINGER_MS = 1000 // "남겼어요" 표시 시간

export type CardStatus = 'open' | 'submitted' | 'hidden'

export interface Flight {
  traceId: string
  text: string
  fromRect: DOMRect
  to: Point
}

/**
 * 질문 카드와 기록 제출. 과거·미래에서 0.5초 머물면 카드를 띄우고,
 * 제출하면 기록을 저장한 뒤 카드에서 시계 위 점 자리로 날아가는 모션(flight)을 만든다.
 * 시계(점 배치·좌표)와 기록 카드를 함께 엮으므로 app에 둔다.
 */
export function useTraceSubmit(
  data: SelfLife | null,
  exploringKind: TraceKind | null,
  exploreAge: number,
  lifeSpan: number,
  svgRef: RefObject<SVGSVGElement | null>,
  update: (fn: (d: SelfLife) => SelfLife) => void,
) {
  const [cardStatus, setCardStatus] = useState<CardStatus>('open')
  const [flight, setFlight] = useState<Flight | null>(null)
  const flyingId = flight?.traceId ?? null

  const questionReady = useDwell(exploringKind !== null, DWELL_MS)
  const submittedTimer = useRef<number | null>(null)

  const onSubmitTrace = (text: string, fromRect: DOMRect) => {
    if (!data || !exploringKind) return
    const past = exploringKind === 'past'
    const event: LifeEvent = {
      id: newId(),
      kind: past ? 'past' : 'plan',
      eventType: past ? 'memory' : 'wish',
      anchor: 'age',
      startAge: roundAge(exploreAge, lifeSpan),
      endAge: null,
      title: text,
      // 제출 이벤트 핸들러 안이라 렌더 중 호출이 아니다 (오탐).
      // oxlint-disable-next-line react/purity
      recordedAt: new Date().toISOString(),
    }
    const nextEvents = [...data.events, event]
    update((d) => ({ ...d, events: [...d.events, event] }))

    // 점이 박힐 화면 좌표
    const layout = layoutDots(nextEvents, lifeSpan).find((d) => d.id === event.id)
    const svg = svgRef.current
    if (layout && svg) {
      const rect = svg.getBoundingClientRect()
      const scale = rect.width / VIEW
      const p = polarToXY(CX, CY, DOT_RADIUS + layout.radiusOffset, layout.angle)
      setFlight({ traceId: event.id, text, fromRect, to: { x: rect.left + p.x * scale, y: rect.top + p.y * scale } })
    }

    setCardStatus('submitted')
    if (submittedTimer.current !== null) window.clearTimeout(submittedTimer.current)
    submittedTimer.current = window.setTimeout(() => {
      submittedTimer.current = null
      setCardStatus('hidden')
    }, SUBMITTED_LINGER_MS)
  }
  useEffect(
    () => () => {
      if (submittedTimer.current !== null) window.clearTimeout(submittedTimer.current)
    },
    [],
  )

  return { cardStatus, setCardStatus, flight, setFlight, flyingId, questionReady, onSubmitTrace }
}
