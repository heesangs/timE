// 시계 화면의 런타임 상태 (저장 안 함). 전이는 reducer.ts가 유일한 기준이다.
export type Phase = 'ONBOARDING' | 'NOW' | 'SCRUBBING' | 'PAST' | 'FUTURE' | 'REFLECTION'

export interface UiState {
  phase: Phase
  handAngle: number // 0~360
  hasExplored: boolean // 이번 세션에 과거/미래 방문 여부
  reflectionAskedThisSession: boolean
  highlightDotId: string | null
  /** 프로그램 회전(온보딩/귀환/스냅)에 쓰는 transition 길이. 드래그 중에는 무시된다. */
  handTransitionMs: number
}
