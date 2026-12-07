import { useCallback, useState, type Dispatch } from 'react'
import type { LifeSpan, SelfLife } from '../domain/types'
import { ageFromBirthDate, canUseLifeSpan, LIFE_SPAN_YEARS } from '../domain/time/age'
import { ageToAngle } from '../domain/time/clock'
import type { LifeRepository } from '../data/repositories'
import type { Action } from '../features/life-clock/model/reducer'
import { reset as resetCopy, settings as settingsCopy, toast as toastCopy } from '../shared/copy/copy'
import { downloadText } from '../shared/lib/download'

interface UseSettingsOptions {
  repo: LifeRepository
  data: SelfLife | null
  currentAge: number
  today: Date
  setData: (data: SelfLife | null) => void
  /** 저장하고, 실패하면 알린다 (useLifeData). */
  persist: (data: SelfLife) => void
  /** 질문 카드와 날아가는 점을 정리한다. */
  clearCard: () => void
  showToast: (message: string) => void
  dispatch: Dispatch<Action>
}

/**
 * 설정 시트 열기·닫기, 기준 수명·생년월일 바꾸기, 기록 내보내기·가져오기, 전체 초기화.
 * 바꾸면 저장하고 바늘을 새 현재 시각으로 돌린다.
 */
export function useSettings({
  repo,
  data,
  currentAge,
  today,
  setData,
  persist,
  clearCard,
  showToast,
  dispatch,
}: UseSettingsOptions) {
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

  /** 화면에 반영하고 바늘을 새 현재 시각으로 돌린다. */
  const applyAndRecalibrate = (next: SelfLife) => {
    setData(next)
    clearCard()
    const age = ageFromBirthDate(next.person.birthOn, today)
    dispatch({ type: 'RECALIBRATE', currentAngle: ageToAngle(age, next.lifeSpanPref) })
  }

  /** 새 나이가 기준 수명을 넘으면 100년으로 되돌린다. */
  const fitLifeSpan = (next: SelfLife): SelfLife => {
    const age = ageFromBirthDate(next.person.birthOn, today)
    return canUseLifeSpan(age, next.lifeSpanPref) ? next : { ...next, lifeSpanPref: LIFE_SPAN_YEARS }
  }

  const onChangeLifeSpan = (next: LifeSpan) => {
    if (!data || !canUseLifeSpan(currentAge, next)) return
    const updated = { ...data, lifeSpanPref: next }
    persist(updated)
    applyAndRecalibrate(updated)
  }

  const onChangeBirthDate = (birthDate: string) => {
    if (!data) return
    const updated = fitLifeSpan({ ...data, person: { ...data.person, birthOn: birthDate } })
    persist(updated)
    applyAndRecalibrate(updated)
  }

  // ---- 기록 옮기기 (로드맵 2-6) ----------------------------------------------
  const onExport = async () => {
    if (!data) return
    downloadText(settingsCopy.exportFileName(today), await repo.exportSelf(data))
  }

  /** 파일을 읽고, 확인을 받은 뒤 지금 기록을 바꾼다. 지금 기록은 저장소가 따로 보관한다. */
  const onImportText = async (text: string) => {
    const imported = await repo.parseExport(text)
    if (!imported) {
      showToast(toastCopy.importInvalid)
      return
    }
    if (!window.confirm(settingsCopy.importConfirm)) return
    const next = fitLifeSpan(imported)
    try {
      await repo.replaceSelf(next)
    } catch {
      showToast(toastCopy.saveFailed)
      return
    }
    setSettingsOpen(false)
    applyAndRecalibrate(next)
    showToast(toastCopy.imported)
  }

  return {
    settingsOpen,
    openSettings,
    closeSettings,
    onReset,
    onChangeLifeSpan,
    onChangeBirthDate,
    onExport: () => void onExport(),
    onImportText: (text: string) => void onImportText(text),
  }
}
