// 현재 화면 상태 전이를 고정한다. 구조 정리 중 동작이 바뀌면 여기서 실패해야 한다.
import { describe, expect, it } from 'vitest'
import type { Phase, UiState } from '../../../domain/types'
import { HAND_MS, initialUiState, reducer } from './reducer'

const ALL_PHASES: Phase[] = ['ONBOARDING', 'NOW', 'SCRUBBING', 'PAST', 'FUTURE', 'REFLECTION']
const LIFE = 100
/** 현재 나이 50세 = 180° (기준 수명 100) */
const NOW_ANGLE = 180

function at(phase: Phase, patch: Partial<UiState> = {}): UiState {
  return { ...initialUiState(true), phase, handAngle: NOW_ANGLE, ...patch }
}

describe('initialUiState', () => {
  it('생년월일이 있으면 NOW, 없으면 ONBOARDING에서 바늘 0°로 시작', () => {
    expect(initialUiState(true)).toEqual({
      phase: 'NOW',
      handAngle: 0,
      hasExplored: false,
      reflectionAskedThisSession: false,
      highlightDotId: null,
      handTransitionMs: HAND_MS.enter,
    })
    expect(initialUiState(false).phase).toBe('ONBOARDING')
  })
})

describe('ENTER_NOW', () => {
  it('ONBOARDING → NOW, 각도와 전환 시간을 정한다', () => {
    const s = reducer(initialUiState(false), { type: 'ENTER_NOW', angle: 0, transitionMs: 1200 })
    expect(s.phase).toBe('NOW')
    expect(s.handAngle).toBe(0)
    expect(s.handTransitionMs).toBe(1200)
  })

  it.each(ALL_PHASES.filter((p) => p !== 'ONBOARDING'))('%s에서는 무시', (phase) => {
    const s = at(phase)
    expect(reducer(s, { type: 'ENTER_NOW', angle: 10, transitionMs: 1 })).toBe(s)
  })
})

describe('SET_HAND', () => {
  it('phase를 유지하고 각도를 0~360으로 자른다', () => {
    expect(reducer(at('NOW'), { type: 'SET_HAND', angle: 400 })).toMatchObject({ phase: 'NOW', handAngle: 360 })
    expect(reducer(at('PAST'), { type: 'SET_HAND', angle: -5 })).toMatchObject({ phase: 'PAST', handAngle: 0 })
  })

  it('드래그 중에는 무시', () => {
    const s = at('SCRUBBING')
    expect(reducer(s, { type: 'SET_HAND', angle: 10 })).toBe(s)
  })
})

describe('SCRUB_START', () => {
  it.each(['NOW', 'PAST', 'FUTURE', 'REFLECTION', 'SCRUBBING'] as Phase[])('%s → SCRUBBING, 강조 해제', (phase) => {
    const s = reducer(at(phase, { highlightDotId: 'd1' }), { type: 'SCRUB_START', angle: 90 })
    expect(s).toMatchObject({ phase: 'SCRUBBING', handAngle: 90, highlightDotId: null })
  })

  it('ONBOARDING에서는 무시', () => {
    const s = initialUiState(false)
    expect(reducer(s, { type: 'SCRUB_START', angle: 90 })).toBe(s)
  })
})

describe('SCRUB_MOVE', () => {
  it('드래그 중에만 움직인다', () => {
    expect(reducer(at('SCRUBBING', { handAngle: 100 }), { type: 'SCRUB_MOVE', angle: 110 }).handAngle).toBe(110)
    const s = at('NOW')
    expect(reducer(s, { type: 'SCRUB_MOVE', angle: 110 })).toBe(s)
  })

  it('360°↔0° 경계를 넘으면 튀지 않고 끝에 붙는다', () => {
    expect(reducer(at('SCRUBBING', { handAngle: 355 }), { type: 'SCRUB_MOVE', angle: 5 }).handAngle).toBe(360)
    expect(reducer(at('SCRUBBING', { handAngle: 5 }), { type: 'SCRUB_MOVE', angle: 355 }).handAngle).toBe(0)
  })
})

describe('KEY_STEP', () => {
  it('SCRUBBING으로 들어가 deltaAngle만큼 옮기고 0~360으로 자른다', () => {
    expect(reducer(at('NOW'), { type: 'KEY_STEP', deltaAngle: 3.6 })).toMatchObject({
      phase: 'SCRUBBING',
      handAngle: NOW_ANGLE + 3.6,
    })
    expect(reducer(at('PAST', { handAngle: 1 }), { type: 'KEY_STEP', deltaAngle: -18 }).handAngle).toBe(0)
  })

  it('ONBOARDING에서는 무시', () => {
    const s = initialUiState(false)
    expect(reducer(s, { type: 'KEY_STEP', deltaAngle: 3.6 })).toBe(s)
  })
})

describe('SCRUB_END', () => {
  it('현재보다 0.5세 넘게 이전이면 PAST, 탐색 표시', () => {
    const s = reducer(at('SCRUBBING', { handAngle: 90 }), { type: 'SCRUB_END', currentAngle: NOW_ANGLE, lifeSpan: LIFE })
    expect(s).toMatchObject({ phase: 'PAST', hasExplored: true, handAngle: 90 })
  })

  it('현재보다 0.5세 넘게 이후면 FUTURE', () => {
    const s = reducer(at('SCRUBBING', { handAngle: 270 }), { type: 'SCRUB_END', currentAngle: NOW_ANGLE, lifeSpan: LIFE })
    expect(s).toMatchObject({ phase: 'FUTURE', hasExplored: true })
  })

  it('현재 ±0.5세면 현재로 스냅 (탐색 전이면 NOW)', () => {
    // 1.8° = 0.5세 (기준 수명 100)
    const s = reducer(at('SCRUBBING', { handAngle: NOW_ANGLE + 1.8 }), {
      type: 'SCRUB_END',
      currentAngle: NOW_ANGLE,
      lifeSpan: LIFE,
    })
    expect(s).toMatchObject({ phase: 'NOW', handAngle: NOW_ANGLE, handTransitionMs: HAND_MS.snap })
  })

  it('탐색 후 처음 현재로 스냅하면 REFLECTION', () => {
    const s = reducer(at('SCRUBBING', { handAngle: NOW_ANGLE, hasExplored: true }), {
      type: 'SCRUB_END',
      currentAngle: NOW_ANGLE,
      lifeSpan: LIFE,
    })
    expect(s).toMatchObject({ phase: 'REFLECTION', reflectionAskedThisSession: true })
  })

  it('기준 수명에 따라 판정이 달라진다 (80년: 180° = 40세)', () => {
    // 현재 45세 = 202.5° (80년). 바늘 180°는 40세 → PAST
    const s = reducer(at('SCRUBBING', { handAngle: 180 }), { type: 'SCRUB_END', currentAngle: 202.5, lifeSpan: 80 })
    expect(s.phase).toBe('PAST')
  })

  it('드래그 중이 아니면 무시', () => {
    const s = at('NOW')
    expect(reducer(s, { type: 'SCRUB_END', currentAngle: NOW_ANGLE, lifeSpan: LIFE })).toBe(s)
  })
})

describe('RETURN_TO_NOW', () => {
  it('탐색 후 첫 귀환이면 REFLECTION, 세션당 한 번', () => {
    const first = reducer(at('PAST', { handAngle: 90, hasExplored: true, highlightDotId: 'd1' }), {
      type: 'RETURN_TO_NOW',
      currentAngle: NOW_ANGLE,
    })
    expect(first).toMatchObject({
      phase: 'REFLECTION',
      handAngle: NOW_ANGLE,
      handTransitionMs: HAND_MS.return,
      reflectionAskedThisSession: true,
      highlightDotId: null,
    })

    const second = reducer({ ...first, phase: 'FUTURE' }, { type: 'RETURN_TO_NOW', currentAngle: NOW_ANGLE })
    expect(second.phase).toBe('NOW')
  })

  it.each(['ONBOARDING', 'NOW', 'SCRUBBING', 'REFLECTION'] as Phase[])('%s에서는 무시', (phase) => {
    const s = at(phase)
    expect(reducer(s, { type: 'RETURN_TO_NOW', currentAngle: NOW_ANGLE })).toBe(s)
  })
})

describe('REFLECTION_DONE', () => {
  it('REFLECTION → NOW', () => {
    expect(reducer(at('REFLECTION'), { type: 'REFLECTION_DONE' }).phase).toBe('NOW')
  })

  it.each(ALL_PHASES.filter((p) => p !== 'REFLECTION'))('%s에서는 무시', (phase) => {
    const s = at(phase)
    expect(reducer(s, { type: 'REFLECTION_DONE' })).toBe(s)
  })
})

describe('SET_HIGHLIGHT', () => {
  it('강조할 점을 바꾸고, 같으면 같은 객체를 돌려준다', () => {
    expect(reducer(at('NOW'), { type: 'SET_HIGHLIGHT', id: 'd1' }).highlightDotId).toBe('d1')
    const s = at('NOW', { highlightDotId: 'd1' })
    expect(reducer(s, { type: 'SET_HIGHLIGHT', id: 'd1' })).toBe(s)
  })
})

describe('RECALIBRATE', () => {
  it.each(['NOW', 'SCRUBBING', 'PAST', 'FUTURE', 'REFLECTION'] as Phase[])(
    '%s → NOW, 새 현재로, 탐색 기록 초기화',
    (phase) => {
      const s = reducer(at(phase, { hasExplored: true, highlightDotId: 'd1', reflectionAskedThisSession: true }), {
        type: 'RECALIBRATE',
        currentAngle: 400,
      })
      expect(s).toMatchObject({
        phase: 'NOW',
        handAngle: 360,
        handTransitionMs: HAND_MS.return,
        hasExplored: false,
        highlightDotId: null,
        reflectionAskedThisSession: true,
      })
    },
  )

  it('ONBOARDING에서는 무시', () => {
    const s = initialUiState(false)
    expect(reducer(s, { type: 'RECALIBRATE', currentAngle: 90 })).toBe(s)
  })
})

describe('RESET', () => {
  it.each(ALL_PHASES)('%s → 첫 화면 초기 상태', (phase) => {
    expect(reducer(at(phase, { hasExplored: true }), { type: 'RESET' })).toEqual(initialUiState(false))
  })
})
