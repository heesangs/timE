import type { Reaction } from '../domain/types'
import type { Phase } from '../features/life-clock/model/types'
import { ReturnButton } from '../features/life-clock/ui/ReturnButton'
import { GuideCaption } from '../features/reflection/ui/GuideCaption'
import { ReflectionCard } from '../features/reflection/ui/ReflectionCard'
import { QuestionCard } from '../features/traces/ui/QuestionCard'
import type { CardStatus } from './useTraceSubmit'

export interface BottomPanelProps {
  phase: Phase
  /** QuestionCard를 바늘 위치마다 새로 만들기 위한 key 재료 */
  handAngle: number
  hasExplored: boolean
  showFirstReaction: boolean
  onSelectFirstReaction: (r: Reaction) => void
  onReturn: () => void
  questionReady: boolean
  cardStatus: CardStatus
  /** "34세 (오전 8시 09분)" */
  exploreAgeTimeLong: string
  onSubmitTrace: (text: string, fromRect: DOMRect) => void
  reflectionReady: boolean
  firstReaction: Reaction | null
  /** 현재 시각 "오후 12시 00분" */
  timeLongNow: string
  onSelectReflection: (after: Reaction) => void
}

/** 화면 아래 영역: 상태(phase)마다 안내, 질문 카드, 관점 질문 중 하나를 보여준다. */
export function BottomPanel(props: BottomPanelProps) {
  switch (props.phase) {
    case 'NOW':
      return props.showFirstReaction ? (
        <GuideCaption variant="firstReaction" onSelectReaction={props.onSelectFirstReaction} />
      ) : (
        <GuideCaption variant="guide" />
      )
    case 'PAST':
    case 'FUTURE':
      return (
        <>
          <ReturnButton visible={props.hasExplored} onClick={props.onReturn} />
          {props.questionReady && props.cardStatus !== 'hidden' && (
            <QuestionCard
              key={`${props.phase}-${props.handAngle}`}
              mode={props.phase === 'PAST' ? 'past' : 'future'}
              ageTimeLong={props.exploreAgeTimeLong}
              submitted={props.cardStatus === 'submitted'}
              onSubmit={props.onSubmitTrace}
            />
          )}
        </>
      )
    case 'REFLECTION':
      return props.reflectionReady ? (
        <ReflectionCard
          firstReaction={props.firstReaction}
          timeLong={props.timeLongNow}
          onSelect={props.onSelectReflection}
        />
      ) : null
    default:
      return null
  }
}
