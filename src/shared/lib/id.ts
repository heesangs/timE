/** 기록 id. 보통 UUID, 비보안 컨텍스트(LAN 테스트 등)에서는 UUID가 아닌 문자열이다. */
export function newId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID()
  // 비보안 컨텍스트(LAN 테스트 등) 대비
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
}
