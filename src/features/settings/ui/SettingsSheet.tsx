import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import type { LifeSpan } from '../../../domain/types'
import { birthDateErrors, settings } from '../../../shared/copy/copy'
import {
  birthDateRange,
  canUseLifeSpan,
  LIFE_SPAN_OPTIONS,
  validateBirthDate,
  type BirthDateError,
} from '../../../domain/time/lifeClock'
import styles from './SettingsSheet.module.css'

export interface SettingsSheetProps {
  lifeSpan: LifeSpan
  birthDate: string
  currentAge: number
  /** 지금 기준 수명 밖이라 숨겨진 기록 수 */
  hiddenTraceCount: number
  onChangeLifeSpan: (lifeSpan: LifeSpan) => void
  onChangeBirthDate: (birthDate: string) => void
  onResetAll: () => void
  onClose: () => void
}

/** 설정: 기준 수명, 생년월일(나이) 재설정, 전체 초기화. */
export function SettingsSheet({
  lifeSpan,
  birthDate,
  currentAge,
  hiddenTraceCount,
  onChangeLifeSpan,
  onChangeBirthDate,
  onResetAll,
  onClose,
}: SettingsSheetProps) {
  const titleId = useId()
  const dateId = useId()
  const sheetRef = useRef<HTMLDivElement>(null)
  const [dateValue, setDateValue] = useState(birthDate)
  const [dateError, setDateError] = useState<BirthDateError | null>(null)
  const [dateSaved, setDateSaved] = useState(false)
  const [range] = useState(() => birthDateRange())

  // 열리면 시트로 포커스, Esc로 닫기.
  useEffect(() => {
    sheetRef.current?.focus()
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  const submitDate = (e: FormEvent) => {
    e.preventDefault()
    const err = validateBirthDate(dateValue)
    if (err) {
      setDateError(err)
      setDateSaved(false)
      return
    }
    onChangeBirthDate(dateValue)
    setDateSaved(true)
  }

  const unavailable = LIFE_SPAN_OPTIONS.filter((o) => !canUseLifeSpan(currentAge, o))

  return (
    <div className={styles.backdrop} onClick={onClose}>
      <div
        ref={sheetRef}
        className={styles.sheet}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        onClick={(e) => e.stopPropagation()}
      >
        <div className={styles.head}>
          <h2 id={titleId} className={styles.title}>
            {settings.title}
          </h2>
          <button type="button" className={styles.close} onClick={onClose} aria-label={settings.close}>
            <svg viewBox="0 0 24 24" aria-hidden="true">
              <path d="M6 6l12 12M18 6L6 18" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
            </svg>
          </button>
        </div>

        <section className={styles.section}>
          <h3 className={styles.label}>{settings.lifeSpanLabel}</h3>
          <div className={styles.segmented} role="radiogroup" aria-label={settings.lifeSpanLabel}>
            {LIFE_SPAN_OPTIONS.map((option) => {
              const disabled = !canUseLifeSpan(currentAge, option)
              return (
                <button
                  key={option}
                  type="button"
                  role="radio"
                  aria-checked={lifeSpan === option}
                  disabled={disabled}
                  className={`${styles.segment} ${lifeSpan === option ? styles.segmentOn : ''}`}
                  onClick={() => {
                    if (option !== lifeSpan) onChangeLifeSpan(option)
                  }}
                >
                  {settings.lifeSpanOption(option)}
                </button>
              )
            })}
          </div>
          <p className={styles.hint}>{settings.lifeSpanHint(lifeSpan)}</p>
          {unavailable.map((o) => (
            <p key={o} className={styles.hint}>
              {settings.lifeSpanUnavailable(o)}
            </p>
          ))}
          {hiddenTraceCount > 0 && <p className={styles.hint}>{settings.hiddenTraces(hiddenTraceCount)}</p>}
        </section>

        <form className={styles.section} onSubmit={submitDate} noValidate>
          <label className={styles.label} htmlFor={dateId}>
            {settings.birthDateLabel}
          </label>
          <div className={styles.row}>
            <input
              id={dateId}
              className={`${styles.input} tabular`}
              type="date"
              value={dateValue}
              min={range.min}
              max={range.max}
              onChange={(e) => {
                setDateValue(e.target.value)
                setDateError(null)
                setDateSaved(false)
              }}
              aria-invalid={dateError ? true : undefined}
              aria-describedby={`${dateId}-hint`}
            />
            <button type="submit" className={styles.primary} disabled={dateValue === birthDate}>
              {settings.birthDateSave}
            </button>
          </div>
          <p id={`${dateId}-hint`} className={dateError ? styles.error : styles.hint} role={dateError ? 'alert' : undefined}>
            {dateError ? birthDateErrors[dateError] : dateSaved ? settings.saved : settings.birthDateHint}
          </p>
        </form>

        <section className={styles.section}>
          <h3 className={styles.label}>{settings.resetLabel}</h3>
          <button type="button" className={styles.danger} onClick={onResetAll}>
            {settings.resetAll}
          </button>
        </section>
      </div>
    </div>
  )
}
