import { polarToXY } from '../../../domain/time/lifeClock'
import styles from './IntroClock.module.css'

const C = 120
const R = 92
const LABELS = [
  { angle: 0, text: '00 / 24', r: R + 16 },
  { angle: 90, text: '06', r: R + 20 },
  { angle: 180, text: '12', r: R + 16 },
  { angle: 270, text: '18', r: R + 20 },
] as const

/** 첫 화면의 장식용 시계. 하루 24시간 다이얼임을 보여준다. 조작은 없다. */
export function IntroClock() {
  const ticks = Array.from({ length: 120 }, (_, i) => {
    const angle = i * 3
    const quarter = angle % 90 === 0
    const major = angle % 30 === 0
    const len = quarter ? 14 : major ? 10 : 5
    const outer = polarToXY(C, C, R, angle)
    const inner = polarToXY(C, C, R - len, angle)
    return { i, quarter, major, outer, inner }
  })
  const minute = polarToXY(C, C, R - 18, 0)
  const hour = polarToXY(C, C, R - 34, 125)

  return (
    <svg className={styles.svg} viewBox="0 0 240 240" aria-hidden="true">
      <circle className={styles.dial} cx={C} cy={C} r={R} />
      {ticks.map((t) => (
        <line
          key={t.i}
          className={t.quarter ? styles.tickQuarter : t.major ? styles.tickMajor : styles.tick}
          x1={t.outer.x}
          y1={t.outer.y}
          x2={t.inner.x}
          y2={t.inner.y}
        />
      ))}
      {LABELS.map((l) => {
        const p = polarToXY(C, C, l.r, l.angle)
        return (
          <text key={l.text} className={styles.label} x={p.x} y={p.y}>
            {l.text}
          </text>
        )
      })}
      <g className={styles.hands}>
        <line x1={C} y1={C} x2={minute.x} y2={minute.y} />
        <line className={styles.hourHand} x1={C} y1={C} x2={hour.x} y2={hour.y} />
        <circle cx={C} cy={C} r={3} />
      </g>
    </svg>
  )
}
