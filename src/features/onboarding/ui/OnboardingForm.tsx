import { useId, useState, type FormEvent } from 'react'
import { birthDateErrors, onboarding } from '../../../shared/copy/copy'
import { birthDateRange, LIFE_SPAN_YEARS, validateBirthDate, type BirthDateError } from '../../../domain/time/lifeClock'
import { IntroClock } from './IntroClock'
import styles from './OnboardingForm.module.css'

export interface OnboardingFormProps {
  onSubmit: (birthDate: string) => void
}

/** 첫 화면: 이 앱이 무엇인지 소개하고 생년월일 하나만 받는다. */
export function OnboardingForm({ onSubmit }: OnboardingFormProps) {
  const [value, setValue] = useState('')
  const [error, setError] = useState<BirthDateError | null>(null)
  const id = useId()
  const [range] = useState(() => birthDateRange())

  const handleSubmit = (e: FormEvent) => {
    e.preventDefault()
    const err = validateBirthDate(value)
    if (err) {
      setError(err)
      return
    }
    onSubmit(value)
  }

  return (
    <div className={styles.intro}>
      <div className={styles.clock}>
        <IntroClock />
      </div>

      <p className={styles.eyebrow}>{onboarding.eyebrow}</p>
      <h1 className={styles.headline}>
        {onboarding.headline.map((line) => (
          <span key={line}>{line}</span>
        ))}
      </h1>
      <p className={styles.body}>
        {onboarding.body(LIFE_SPAN_YEARS).map((line) => (
          <span key={line}>{line}</span>
        ))}
      </p>

      <form className={styles.form} onSubmit={handleSubmit} noValidate>
        <label className={styles.label} htmlFor={id}>
          {onboarding.birthDateLabel}
        </label>
        <input
          id={id}
          className={`${styles.input} tabular`}
          type="date"
          value={value}
          min={range.min}
          max={range.max}
          required
          autoComplete="bday"
          onChange={(e) => {
            setValue(e.target.value)
            if (error) setError(null)
          }}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-error` : undefined}
        />
        {error && (
          <p id={`${id}-error`} className={styles.error} role="alert">
            {birthDateErrors[error]}
          </p>
        )}
        <button className={styles.submit} type="submit">
          <span>{onboarding.submit}</span>
          <svg viewBox="0 0 24 24" aria-hidden="true">
            <path d="M4 12h15M13 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </button>
      </form>
    </div>
  )
}
