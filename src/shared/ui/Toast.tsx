import styles from './Toast.module.css'

export interface ToastProps {
  /** 보여 줄 문구. null이면 아무것도 보이지 않는다. */
  message: string | null
  /** 같은 문구가 다시 와도 새로 나타나게 하는 값 (useToast의 id). */
  messageKey: number
}

/**
 * 화면 하단의 짧은 알림. 표시만 담당하고, 시간 관리는 useToast가 한다.
 * 임시 모양이다. 디자인 컴포넌트가 정해지면 이 파일과 css만 바꾼다.
 * 알림 영역(role="status")은 항상 두어 화면 낭독기가 새 문구를 읽게 한다.
 */
export function Toast({ message, messageKey }: ToastProps) {
  return (
    <div className={styles.region} role="status" aria-live="polite">
      {message && (
        <p key={messageKey} className={styles.toast}>
          {message}
        </p>
      )}
    </div>
  )
}
