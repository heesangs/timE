// 극좌표 → SVG 좌표, 호 path. 시계와 첫 화면 시계가 함께 쓴다.

/** 각도 위의 점 좌표 (12시 = 0°, 시계방향). */
export function polarToXY(cx: number, cy: number, r: number, angle: number): { x: number; y: number } {
  const rad = ((angle - 90) * Math.PI) / 180
  return { x: cx + r * Math.cos(rad), y: cy + r * Math.sin(rad) }
}

/** 현재 각도 → 바늘 각도 호(Arc)의 SVG path d. 같은 각도면 ''. */
export function arcPath(cx: number, cy: number, r: number, fromAngle: number, toAngle: number): string {
  const a = Math.min(fromAngle, toAngle)
  const b = Math.max(fromAngle, toAngle)
  if (b - a < 0.01) return ''
  const start = polarToXY(cx, cy, r, a)
  const end = polarToXY(cx, cy, r, b)
  const largeArc = b - a > 180 ? 1 : 0
  return `M ${start.x.toFixed(2)} ${start.y.toFixed(2)} A ${r} ${r} 0 ${largeArc} 1 ${end.x.toFixed(2)} ${end.y.toFixed(2)}`
}
