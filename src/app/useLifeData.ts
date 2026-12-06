import { useCallback, useEffect, useState } from 'react'
import type { SelfLife } from '../domain/types'
import { loadSelfLife, saveSelfLife } from '../data/local/storage'

/**
 * 저장된 데이터와 오늘 날짜.
 * 현재 나이는 저장하지 않고 매번 계산하므로 오늘 날짜를 1분마다 갱신한다.
 * `update`는 바꾼 데이터를 바로 저장한다.
 */
export function useLifeData() {
  const [data, setData] = useState<SelfLife | null>(() => loadSelfLife())

  const [today, setToday] = useState(() => new Date())
  useEffect(() => {
    const id = window.setInterval(() => setToday(new Date()), 60_000)
    return () => window.clearInterval(id)
  }, [])

  const update = useCallback((fn: (d: SelfLife) => SelfLife) => {
    setData((prev) => {
      if (!prev) return prev
      const next = fn(prev)
      saveSelfLife(next)
      return next
    })
  }, [])

  return { data, setData, update, today }
}
