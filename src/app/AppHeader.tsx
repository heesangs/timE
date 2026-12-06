import { brand, settings } from '../shared/copy/copy'
import styles from './AppHeader.module.css'

export interface AppHeaderProps {
  /** 있으면 오른쪽에 설정 버튼을 보여준다. */
  onOpenSettings?: () => void
}

export function AppHeader({ onOpenSettings }: AppHeaderProps) {
  return (
    <header className={styles.header}>
      <div className={styles.brand}>
        <svg className={styles.logo} viewBox="0 0 32 32" aria-hidden="true">
          <circle cx="16" cy="16" r="13" fill="none" stroke="currentColor" strokeWidth="2" />
          <path d="M16 8.5V16l5 4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
        <div className={styles.text}>
          <span className={styles.name}>{brand.name}</span>
          <span className={styles.tagline}>{brand.tagline}</span>
        </div>
      </div>
      {onOpenSettings && (
        <button type="button" className={styles.settings} onClick={onOpenSettings} aria-label={settings.open}>
          <svg viewBox="0 0 24 24" aria-hidden="true">
            <path
              d="M12 15.2a3.2 3.2 0 1 0 0-6.4 3.2 3.2 0 0 0 0 6.4Z"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.6"
            />
            <path
              d="M19.4 13.5a7.6 7.6 0 0 0 0-3l2-1.6-2-3.4-2.4 1a7.5 7.5 0 0 0-2.6-1.5L14 2.5h-4l-.4 2.5A7.5 7.5 0 0 0 7 6.5l-2.4-1-2 3.4 2 1.6a7.6 7.6 0 0 0 0 3l-2 1.6 2 3.4 2.4-1a7.5 7.5 0 0 0 2.6 1.5l.4 2.5h4l.4-2.5a7.5 7.5 0 0 0 2.6-1.5l2.4 1 2-3.4-2-1.6Z"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.6"
              strokeLinejoin="round"
            />
          </svg>
        </button>
      )}
    </header>
  )
}
