import { useCallback, useState, type Dispatch } from 'react'
import type { LifeSpan, SelfLife } from '../domain/types'
import { ageFromBirthDate, canUseLifeSpan, LIFE_SPAN_YEARS } from '../domain/time/age'
import { ageToAngle } from '../domain/time/clock'
import type { LifeRepository } from '../data/repositories'
import type { Action } from '../features/life-clock/model/reducer'
import { reset as resetCopy } from '../shared/copy/copy'

/**
 * 설정 시트 열기·닫기, 기준 수명·생년월일 바꾸기, 전체 초기화.
 * 바꾸면 저장하고 바늘을 새 현재 시각으로 돌린다. clearCard는 질문 카드와 날아가는 점을 정리한다.
 */
export function useSettings(
  repo: LifeRepository,
  data: SelfLife | null,
  currentAge: number,
  today: Date,
  setData: (data: SelfLife | null) => void,
  clearCard: () => void,
  dispatch: Dispatch<Action>,
) {
  // ---- 전체 초기화 (상단 나이 길게 누르기, 설정의 모든 기록 지우기) ----------
  const onReset = () => {
    if (!window.confirm(resetCopy.confirm)) return
    void repo.deleteAll()
    setData(null)
    clearCard()
    setSettingsOpen(false)
    dispatch({ type: 'RESET' })
  }

  const [settingsOpen, setSettingsOpen] = useState(false)
  const openSettings = () => setSettingsOpen(true)
  const closeSettings = useCallback(() => setSettingsOpen(false), [setSettingsOpen])

  /** 저장 후 바늘을 새 현재 시각으로 돌린다. */
  const recalibrate = (next: SelfLife) => {
    void repo.saveSelf(next)
    setData(next)
    clearCard()
    const age = ageFromBirthDate(next.person.birthOn, today)
    dispatch({ type: 'RECALIBRATE', currentAngle: ageToAngle(age, next.lifeSpanPref) })
  }

  const onChangeLifeSpan = (next: LifeSpan) => {
    if (!data || !canUseLifeSpan(currentAge, next)) return
    recalibrate({ ...data, lifeSpanPref: next })
  }

  const onChangeBirthDate = (birthDate: string) => {
    if (!data) return
    const age = ageFromBirthDate(birthDate, today)
    // 새 나이가 지금 기준 수명을 넘으면 100년으로 되돌린다.
    const nextLifeSpan = canUseLifeSpan(age, data.lifeSpanPref) ? data.lifeSpanPref : LIFE_SPAN_YEARS
    recalibrate({ ...data, person: { ...data.person, birthOn: birthDate }, lifeSpanPref: nextLifeSpan })
  }

  return { settingsOpen, openSettings, closeSettings, onReset, onChangeLifeSpan, onChangeBirthDate }
}
