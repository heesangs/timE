import { useMemo, useReducer, useRef } from 'react'
import type { LifeSpan, SelfLife } from '../domain/types'
import type { LifeRepository } from '../data/repositories'
import { HAND_MS, initialUiState, reducer } from '../features/life-clock/model/reducer'
import { ageFromBirthDate, displayAge, LIFE_SPAN_YEARS } from '../domain/time/age'
import { ageToAngle, ageToMinutes, angleToAge } from '../domain/time/clock'
import { isEventInLifeSpan, layoutDots } from '../features/life-clock/model/dots'
import { formatAgeTimeLong, formatAriaValueText, formatTimeLong } from '../shared/copy/format'
import { useBackgroundTone } from '../features/life-clock/model/useBackgroundTone'
import { useEntrySweep } from '../features/life-clock/model/useEntrySweep'
import { useKeyStep } from '../features/life-clock/model/useKeyStep'
import { useDotTooltip } from '../features/life-clock/model/useDotTooltip'
import { useFirstReaction } from '../features/reflection/model/useFirstReaction'
import { useReflectionFlow } from '../features/reflection/model/useReflectionFlow'
import { useAnimatedAngle } from '../features/life-clock/model/useAnimatedAngle'
import { OnboardingForm } from '../features/onboarding/ui/OnboardingForm'
import { LifeClock } from '../features/life-clock/ui/LifeClock'
import { AgeReadout } from '../features/life-clock/ui/AgeReadout'
import { AppHeader } from './AppHeader'
import { BottomPanel } from './BottomPanel'
import { useLifeData } from './useLifeData'
import { useTraceSubmit } from './useTraceSubmit'
import { useSettings } from './useSettings'
import { SettingsSheet } from '../features/settings/ui/SettingsSheet'
import { DotFlight } from '../features/traces/ui/DotFlight'
import { Toast } from '../shared/ui/Toast'
import { useToast } from '../shared/lib/useToast'
import { toast as toastCopy } from '../shared/copy/copy'
import styles from './App.module.css'

interface LifeAppProps {
  repo: LifeRepository
  /** 저장소에서 읽어 온 처음 데이터. 없으면 첫 화면부터. */
  initialData: SelfLife | null
}

/** 화면 본체. 저장소 로드가 끝난 뒤에 그린다 (App.tsx). */
export function LifeApp({ repo, initialData }: LifeAppProps) {
  const { toastMessage, toastKey, showToast } = useToast()
  const { data, setData, update, persist, today } = useLifeData(repo, initialData, () =>
    showToast(toastCopy.saveFailed),
  )
  const [ui, dispatch] = useReducer(reducer, data !== null, initialUiState)
  const svgRef = useRef<SVGSVGElement>(null)

  const lifeSpan: LifeSpan = data?.lifeSpanPref ?? LIFE_SPAN_YEARS
  const currentAge = data ? ageFromBirthDate(data.person.birthOn, today) : 0
  const currentAngle = ageToAngle(currentAge, lifeSpan)
  const dots = useMemo(() => layoutDots(data?.events ?? [], lifeSpan), [data?.events, lifeSpan])
  const hiddenTraceCount = data ? data.events.filter((e) => !isEventInLifeSpan(e, lifeSpan)).length : 0

  const isScrubbing = ui.phase === 'SCRUBBING'
  const isExploring = ui.phase === 'PAST' || ui.phase === 'FUTURE'

  // 프로그램 회전 중에는 배경 톤과 상단 숫자가 바늘을 따라간다.
  const animatedAngle = useAnimatedAngle(ui.handAngle, isScrubbing ? 0 : ui.handTransitionMs)
  const displayAngle = isScrubbing ? ui.handAngle : animatedAngle
  const exploreAge = angleToAge(ui.handAngle, lifeSpan)
  const displayedAge = angleToAge(displayAngle, lifeSpan)

  // ---- 배경 톤 ----------------------------------------------------------
  useBackgroundTone(displayAngle, ui.phase === 'ONBOARDING')

  // ---- 진입 연출: 바늘이 00:00에서 현재까지 회전 -------------------------
  const { revealStagger, startSweep } = useEntrySweep(data !== null, currentAngle, dispatch)

  const onBirthDateSubmit = async (birthDate: string) => {
    const next = await repo.createSelf(birthDate)
    setData(next)
    dispatch({ type: 'ENTER_NOW', angle: 0, transitionMs: HAND_MS.enter })
    startSweep()
  }

  // ---- 질문 카드와 기록 제출 → 점으로 날아가는 모션 -------------------------
  const exploringKind = ui.phase === 'PAST' ? 'past' : ui.phase === 'FUTURE' ? 'future' : null
  const { cardStatus, setCardStatus, flight, setFlight, flyingId, questionReady, onSubmitTrace } = useTraceSubmit(
    data,
    exploringKind,
    exploreAge,
    lifeSpan,
    svgRef,
    update,
  )

  // ---- 베젤 드래그 / 키보드 --------------------------------------------
  const keyStep = useKeyStep(dispatch, currentAngle, lifeSpan)

  const onScrubStart = (angle: number) => {
    setCardStatus('open')
    dispatch({ type: 'SCRUB_START', angle })
  }
  const onScrubMove = (angle: number) => dispatch({ type: 'SCRUB_MOVE', angle })
  const onScrubEnd = () => dispatch({ type: 'SCRUB_END', currentAngle, lifeSpan })

  const onKeyStep = (deltaYears: number) => {
    setCardStatus('open')
    keyStep(deltaYears)
  }

  // ---- 툴팁: 점을 ±3° 이내로 지나면 1.5초 -------------------------------
  useDotTooltip(ui.handAngle, isScrubbing, isExploring, dots, flyingId, dispatch)

  // ---- 첫 반응 질문 (첫 방문, NOW에서 바늘이 멈춘 뒤 2초) -----------------
  const { showFirstReaction, onSelectFirstReaction } = useFirstReaction(
    ui.phase === 'NOW',
    data,
    ui.handTransitionMs,
    update,
  )

  // ---- 귀환과 관점 질문 ---------------------------------------------------
  const onReturn = () => dispatch({ type: 'RETURN_TO_NOW', currentAngle })
  const { reflectionReady, onSelectReflection } = useReflectionFlow(
    ui.phase === 'REFLECTION',
    ui.handTransitionMs,
    update,
    () => dispatch({ type: 'REFLECTION_DONE' }),
  )

  // ---- 설정과 전체 초기화 ---------------------------------------------------
  const {
    settingsOpen,
    openSettings,
    closeSettings,
    onReset,
    onChangeLifeSpan,
    onChangeBirthDate,
    onExport,
    onImportText,
  } = useSettings({
    repo,
    data,
    currentAge,
    today,
    setData,
    persist,
    clearCard: () => {
      setFlight(null)
      setCardStatus('open')
    },
    showToast,
    dispatch,
  })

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

  return (
    <>
    <main className={styles.app} inert={settingsOpen}>
      <AppHeader onOpenSettings={openSettings} />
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
      <div className={styles.bottom}>
        <BottomPanel
          phase={ui.phase}
          handAngle={ui.handAngle}
          hasExplored={ui.hasExplored}
          showFirstReaction={showFirstReaction}
          onSelectFirstReaction={onSelectFirstReaction}
          onReturn={onReturn}
          questionReady={questionReady}
          cardStatus={cardStatus}
          exploreAgeTimeLong={formatAgeTimeLong(exploreAge, lifeSpan)}
          onSubmitTrace={onSubmitTrace}
          reflectionReady={reflectionReady}
          firstReaction={data.firstReaction}
          timeLongNow={timeLongNow}
          onSelectReflection={onSelectReflection}
        />
      </div>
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
        birthDate={data.person.birthOn}
        currentAge={currentAge}
        hiddenTraceCount={hiddenTraceCount}
        onChangeLifeSpan={onChangeLifeSpan}
        onChangeBirthDate={onChangeBirthDate}
        onResetAll={onReset}
        onExport={onExport}
        onImportText={onImportText}
        onClose={closeSettings}
      />
    )}
    <Toast message={toastMessage} messageKey={toastKey} />
    </>
  )
}
