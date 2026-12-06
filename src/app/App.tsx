import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from 'react'
import type { AppData, LifeSpan, Reaction, Trace } from '../domain/types'
import { HAND_MS, initialUiState, reducer } from '../features/life-clock/model/reducer'
import { ageFromBirthDate, canUseLifeSpan, displayAge, LIFE_SPAN_YEARS, roundAge } from '../domain/time/age'
import { ageToAngle, ageToMinutes, angleToAge, angleToMinutes, degPerYear } from '../domain/time/clock'
import { isTraceInLifeSpan, layoutDots, nearestDot } from '../features/life-clock/model/dots'
import { polarToXY } from '../shared/lib/polar'
import { formatAgeTimeLong, formatAriaValueText, formatTimeLong } from '../shared/copy/format'
import { PAPER_HEX, rgbToHex, themeForBackground, toneAtMinutes } from '../features/life-clock/model/tone'
import { clearAppData, createAppData, loadAppData, saveAppData } from '../data/local/storage'
import { motionMs } from '../shared/lib/motion'
import { reset as resetCopy } from '../shared/copy/copy'
import { useDwell } from '../shared/lib/useDwell'
import { useAnimatedAngle } from '../features/life-clock/model/useAnimatedAngle'
import { OnboardingForm } from '../features/onboarding/ui/OnboardingForm'
import { LifeClock } from '../features/life-clock/ui/LifeClock'
import { CX, CY, DOT_RADIUS, VIEW } from '../features/life-clock/model/geometry'
import { AgeReadout } from '../features/life-clock/ui/AgeReadout'
import { QuestionCard } from '../features/traces/ui/QuestionCard'
import { ReflectionCard } from '../features/reflection/ui/ReflectionCard'
import { ReturnButton } from '../features/life-clock/ui/ReturnButton'
import { GuideCaption } from '../features/reflection/ui/GuideCaption'
import { AppHeader } from './AppHeader'
import { SettingsSheet } from '../features/settings/ui/SettingsSheet'
import { DotFlight, type Point } from '../features/traces/ui/DotFlight'
import styles from './App.module.css'

const DWELL_MS = 500 // 손 뗀 뒤 질문 카드까지
const FIRST_REACTION_DELAY_MS = 2000 // 바늘이 멈춘 뒤 첫 반응 질문까지
const TOOLTIP_MS = 1500
const SUBMITTED_LINGER_MS = 1000 // "남겼어요" 표시 시간
const REFLECTION_LINGER_MS = 4000 // 비교 문구 표시 후 NOW로
const KEY_IDLE_MS = 500 // 키보드 조작이 멈춘 뒤 손 뗀 것으로 간주

interface Flight {
  traceId: string
  text: string
  fromRect: DOMRect
  to: Point
}

function newId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID()
  // 비보안 컨텍스트(LAN 테스트 등) 대비
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
}

export default function App() {
  const [data, setData] = useState<AppData | null>(() => loadAppData())
  const [ui, dispatch] = useReducer(reducer, data !== null, initialUiState)
  const svgRef = useRef<SVGSVGElement>(null)

  // 현재 나이는 저장하지 않고 매번 계산한다. 1분마다 갱신.
  const [today, setToday] = useState(() => new Date())
  useEffect(() => {
    const id = window.setInterval(() => setToday(new Date()), 60_000)
    return () => window.clearInterval(id)
  }, [])

  const lifeSpan: LifeSpan = data?.lifeSpan ?? LIFE_SPAN_YEARS
  const currentAge = data ? ageFromBirthDate(data.birthDate, today) : 0
  const currentAngle = ageToAngle(currentAge, lifeSpan)
  const dots = useMemo(() => layoutDots(data?.traces ?? [], lifeSpan), [data?.traces, lifeSpan])
  const hiddenTraceCount = data ? data.traces.filter((t) => !isTraceInLifeSpan(t, lifeSpan)).length : 0

  const isScrubbing = ui.phase === 'SCRUBBING'
  const isExploring = ui.phase === 'PAST' || ui.phase === 'FUTURE'

  // 프로그램 회전 중에는 배경 톤과 상단 숫자가 바늘을 따라간다.
  const animatedAngle = useAnimatedAngle(ui.handAngle, isScrubbing ? 0 : ui.handTransitionMs)
  const displayAngle = isScrubbing ? ui.handAngle : animatedAngle
  const exploreAge = angleToAge(ui.handAngle, lifeSpan)
  const displayedAge = angleToAge(displayAngle, lifeSpan)

  const update = useCallback((fn: (d: AppData) => AppData) => {
    setData((prev) => {
      if (!prev) return prev
      const next = fn(prev)
      saveAppData(next)
      return next
    })
  }, [])

  // ---- 배경 톤 ----------------------------------------------------------
  useEffect(() => {
    const root = document.documentElement
    // 첫 화면은 종이 톤, 시계 화면은 바늘 시각에 따른 하늘 톤.
    const onboardingScreen = ui.phase === 'ONBOARDING'
    const rgb = toneAtMinutes(angleToMinutes(displayAngle))
    const bg = onboardingScreen ? PAPER_HEX : rgbToHex(rgb)
    root.style.setProperty('--color-bg', bg)
    root.dataset.theme = onboardingScreen ? 'light' : themeForBackground(rgb)
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', bg)
  }, [displayAngle, ui.phase])

  // ---- 진입 연출: 바늘이 00:00에서 현재까지 회전 -------------------------
  const [sweepKey, setSweepKey] = useState(() => (data ? 1 : 0))
  const [revealStagger] = useState(() => data !== null)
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

  const onBirthDateSubmit = (birthDate: string) => {
    const next = createAppData(birthDate)
    saveAppData(next)
    setData(next)
    dispatch({ type: 'ENTER_NOW', angle: 0, transitionMs: HAND_MS.enter })
    setSweepKey((k) => k + 1)
  }

  // ---- 베젤 드래그 / 키보드 --------------------------------------------
  const [cardStatus, setCardStatus] = useState<'open' | 'submitted' | 'hidden'>('open')
  const keyIdleTimer = useRef<number | null>(null)

  const onScrubStart = (angle: number) => {
    setCardStatus('open')
    dispatch({ type: 'SCRUB_START', angle })
  }
  const onScrubMove = (angle: number) => dispatch({ type: 'SCRUB_MOVE', angle })
  const onScrubEnd = () => dispatch({ type: 'SCRUB_END', currentAngle, lifeSpan })

  const onKeyStep = (deltaYears: number) => {
    setCardStatus('open')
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

  // ---- 질문 카드 제출 → 점으로 날아가는 모션 ------------------------------
  const [flight, setFlight] = useState<Flight | null>(null)
  const flyingId = flight?.traceId ?? null

  // ---- 툴팁: 점을 ±3° 이내로 지나면 1.5초 -------------------------------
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
    // 날아가는 중인 점은 아직 툴팁 대상이 아니다.
    const near = nearestDot(
      ui.handAngle,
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
  }, [ui.handAngle, isScrubbing, isExploring, dots, flyingId])

  // ---- 첫 반응 질문 (첫 방문, NOW에서 바늘이 멈춘 뒤 2초) -----------------
  const [firstReactionOpen, setFirstReactionOpen] = useState(false)
  const firstReactionPending = ui.phase === 'NOW' && data !== null && data.firstReactionAskedAt === null
  const firstReactionDelay = motionMs(ui.handTransitionMs) + FIRST_REACTION_DELAY_MS
  useEffect(() => {
    if (!firstReactionPending) return
    const id = window.setTimeout(() => {
      setFirstReactionOpen(true)
      update((d) => ({ ...d, firstReactionAskedAt: new Date().toISOString() }))
    }, firstReactionDelay)
    return () => window.clearTimeout(id)
  }, [firstReactionPending, firstReactionDelay, update])
  // 바늘을 잡으면(NOW를 벗어나면) 선택하지 않아도 사라진다.
  const showFirstReaction = firstReactionOpen && ui.phase === 'NOW'
  const onSelectFirstReaction = (r: Reaction) => {
    update((d) => ({ ...d, firstReaction: r }))
    setFirstReactionOpen(false)
  }

  // ---- 질문 카드 (PAST/FUTURE에서 0.5초 머문 뒤) --------------------------
  const questionReady = useDwell(isExploring, DWELL_MS)
  const submittedTimer = useRef<number | null>(null)

  const onSubmitTrace = (text: string, fromRect: DOMRect) => {
    if (!data || !isExploring) return
    const trace: Trace = {
      id: newId(),
      age: roundAge(exploreAge, lifeSpan),
      kind: ui.phase === 'PAST' ? 'past' : 'future',
      text,
      // 제출 이벤트 핸들러 안이라 렌더 중 호출이 아니다 (오탐).
      // oxlint-disable-next-line react/purity
      createdAt: new Date().toISOString(),
    }
    const nextTraces = [...data.traces, trace]
    update((d) => ({ ...d, traces: [...d.traces, trace] }))

    // 점이 박힐 화면 좌표
    const layout = layoutDots(nextTraces, lifeSpan).find((d) => d.id === trace.id)
    const svg = svgRef.current
    if (layout && svg) {
      const rect = svg.getBoundingClientRect()
      const scale = rect.width / VIEW
      const p = polarToXY(CX, CY, DOT_RADIUS + layout.radiusOffset, layout.angle)
      setFlight({ traceId: trace.id, text, fromRect, to: { x: rect.left + p.x * scale, y: rect.top + p.y * scale } })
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

  // ---- 귀환과 관점 질문 ---------------------------------------------------
  const onReturn = () => dispatch({ type: 'RETURN_TO_NOW', currentAngle })
  const reflectionReady = useDwell(ui.phase === 'REFLECTION', motionMs(ui.handTransitionMs) + 100)
  const reflectionTimer = useRef<number | null>(null)
  useEffect(() => {
    if (ui.phase !== 'REFLECTION' && reflectionTimer.current !== null) {
      window.clearTimeout(reflectionTimer.current)
      reflectionTimer.current = null
    }
  }, [ui.phase])
  const onSelectReflection = (after: Reaction) => {
    update((d) => ({
      ...d,
      reflections: [...d.reflections, { before: d.firstReaction, after, createdAt: new Date().toISOString() }],
    }))
    reflectionTimer.current = window.setTimeout(() => {
      reflectionTimer.current = null
      dispatch({ type: 'REFLECTION_DONE' })
    }, REFLECTION_LINGER_MS)
  }

  // ---- 전체 초기화 (상단 나이 길게 누르기) --------------------------------
  const onReset = () => {
    if (!window.confirm(resetCopy.confirm)) return
    clearAppData()
    setData(null)
    setFlight(null)
    setCardStatus('open')
    setSettingsOpen(false)
    dispatch({ type: 'RESET' })
  }

  // ---- 설정: 기준 수명, 나이 재설정 ---------------------------------------
  const [settingsOpen, setSettingsOpen] = useState(false)
  const closeSettings = useCallback(() => setSettingsOpen(false), [setSettingsOpen])

  /** 저장 후 바늘을 새 현재 시각으로 돌린다. */
  const recalibrate = (next: AppData) => {
    saveAppData(next)
    setData(next)
    setFlight(null)
    setCardStatus('open')
    const age = ageFromBirthDate(next.birthDate, today)
    dispatch({ type: 'RECALIBRATE', currentAngle: ageToAngle(age, next.lifeSpan) })
  }

  const onChangeLifeSpan = (next: LifeSpan) => {
    if (!data || !canUseLifeSpan(currentAge, next)) return
    recalibrate({ ...data, lifeSpan: next })
  }

  const onChangeBirthDate = (birthDate: string) => {
    if (!data) return
    const age = ageFromBirthDate(birthDate, today)
    // 새 나이가 지금 기준 수명을 넘으면 100년으로 되돌린다.
    const nextLifeSpan = canUseLifeSpan(age, data.lifeSpan) ? data.lifeSpan : LIFE_SPAN_YEARS
    recalibrate({ ...data, birthDate, lifeSpan: nextLifeSpan })
  }

  // ---- 렌더 ---------------------------------------------------------------
  if (ui.phase === 'ONBOARDING' || !data) {
    return (
      <main className={`${styles.app} ${styles.onboarding}`}>
        <AppHeader />
        <OnboardingForm onSubmit={onBirthDateSubmit} />
      </main>
    )
  }

  const timeLongNow = formatTimeLong(ageToMinutes(currentAge, lifeSpan))

  let bottom: React.ReactNode = null
  switch (ui.phase) {
    case 'NOW':
      bottom = showFirstReaction ? (
        <GuideCaption variant="firstReaction" onSelectReaction={onSelectFirstReaction} />
      ) : (
        <GuideCaption variant="guide" />
      )
      break
    case 'PAST':
    case 'FUTURE':
      bottom = (
        <>
          <ReturnButton visible={ui.hasExplored} onClick={onReturn} />
          {questionReady && cardStatus !== 'hidden' && (
            <QuestionCard
              key={`${ui.phase}-${ui.handAngle}`}
              mode={ui.phase === 'PAST' ? 'past' : 'future'}
              ageTimeLong={formatAgeTimeLong(exploreAge, lifeSpan)}
              submitted={cardStatus === 'submitted'}
              onSubmit={onSubmitTrace}
            />
          )}
        </>
      )
      break
    case 'REFLECTION':
      bottom = reflectionReady ? (
        <ReflectionCard firstReaction={data.firstReaction} timeLong={timeLongNow} onSelect={onSelectReflection} />
      ) : null
      break
    default:
      bottom = null
  }

  return (
    <>
    <main className={styles.app} inert={settingsOpen}>
      <AppHeader onOpenSettings={() => setSettingsOpen(true)} />
      <div className={styles.top}>
        <AgeReadout
          exploreAge={displayedAge}
          currentAge={currentAge}
          lifeSpan={lifeSpan}
          showDelta={isScrubbing || isExploring}
          onLongPress={onReset}
        />
      </div>
      <div className={styles.center}>
        <div className={styles.clock}>
          <LifeClock
            svgRef={svgRef}
            currentAngle={currentAngle}
            handAngle={ui.handAngle}
            dots={dots}
            isScrubbing={isScrubbing}
            transitionMs={ui.handTransitionMs}
            pulse={ui.phase === 'NOW'}
            showArc={isScrubbing || isExploring}
            highlightDotId={ui.highlightDotId}
            hiddenDotId={flyingId}
            revealStagger={revealStagger}
            ariaValueNow={displayAge(exploreAge, lifeSpan)}
            ariaValueMax={lifeSpan}
            ariaValueText={formatAriaValueText(exploreAge, lifeSpan)}
            onScrubStart={onScrubStart}
            onScrubMove={onScrubMove}
            onScrubEnd={onScrubEnd}
            onKeyStep={onKeyStep}
          />
        </div>
      </div>
      <div className={styles.bottom}>{bottom}</div>
      {flight && (
        <DotFlight
          key={flight.traceId}
          text={flight.text}
          fromRect={flight.fromRect}
          to={flight.to}
          onDone={() => setFlight(null)}
        />
      )}
    </main>
    {settingsOpen && (
      <SettingsSheet
        lifeSpan={lifeSpan}
        birthDate={data.birthDate}
        currentAge={currentAge}
        hiddenTraceCount={hiddenTraceCount}
        onChangeLifeSpan={onChangeLifeSpan}
        onChangeBirthDate={onChangeBirthDate}
        onResetAll={onReset}
        onClose={closeSettings}
      />
    )}
    </>
  )
}
