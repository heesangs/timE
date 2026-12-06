// 시계 SVG의 크기와 포인터·베젤 판정.
import { normalizeAngle } from '../../../domain/time/clock'

export const VIEW = 400
export const CX = 200
export const CY = 200
export const R = 150
export const DOT_RADIUS = R + 2

/** 포인터 좌표 → 12시 기준 시계방향 각도 [0, 360). */
export function pointerAngle(cx: number, cy: number, x: number, y: number): number {
  const rad = Math.atan2(y - cy, x - cx)
  return normalizeAngle((rad * 180) / Math.PI + 90)
}

/** 포인터가 베젤 링(0.85R ~ 1.15R) 안에 있는지. */
export function isInBezel(
  cx: number,
  cy: number,
  r: number,
  x: number,
  y: number,
  inner = 0.85,
  outer = 1.15,
): boolean {
  const d = Math.hypot(x - cx, y - cy)
  return d >= r * inner && d <= r * outer
}
