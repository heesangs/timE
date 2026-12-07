import { useCallback, useEffect, useState } from 'react'

/** 토스트가 떠 있는 시간 */
export const TOAST_MS = 4000

/** 토스트 문구와 타이머. 새 문구가 오면 이전 문구를 바꾸고 시간을 다시 잰다. */
export function useToast() {
  const [toast, setToast] = useState<{ message: string; id: number } | null>(null)

  const showToast = useCallback((message: string) => {
    setToast((prev) => ({ message, id: (prev?.id ?? 0) + 1 }))
  }, [])

  useEffect(() => {
    if (!toast) return
    const timer = window.setTimeout(() => setToast(null), TOAST_MS)
    return () => window.clearTimeout(timer)
  }, [toast])

  return { toastMessage: toast?.message ?? null, toastKey: toast?.id ?? 0, showToast }
}
