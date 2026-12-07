import { useCallback, useEffect, useRef, useState } from 'react'
import type { SelfLife } from '../domain/types'
import type { LifeRepository } from '../data/repositories'

/**
 * 내 인생 데이터와 오늘 날짜. 처음 데이터는 App.tsx가 저장소에서 읽어 넘긴다.
 * 현재 나이는 저장하지 않고 매번 계산하므로 오늘 날짜를 1분마다 갱신한다.
 * `update`는 바꾼 데이터를 바로 저장한다. 저장에 실패하면 onSaveError를 부른다 (로드맵 2-7).
 * 화면의 데이터는 그대로 두므로, 그 사이에 내보내기로 살릴 수 있다.
 */
export function useLifeData(repo: LifeRepository, initialData: SelfLife | null, onSaveError: () => void) {
  const [data, setData] = useState<SelfLife | null>(initialData)

  const [today, setToday] = useState(() => new Date())
  useEffect(() => {
    const id = window.setInterval(() => setToday(new Date()), 60_000)
    return () => window.clearInterval(id)
  }, [])

  const onSaveErrorRef = useRef(onSaveError)
  useEffect(() => {
    onSaveErrorRef.current = onSaveError
  })

  /** 저장만 한다. 실패하면 알린다. */
  const persist = useCallback(
    (next: SelfLife) => {
      repo.saveSelf(next).catch(() => onSaveErrorRef.current())
    },
    [repo],
  )

  const update = useCallback(
    (fn: (d: SelfLife) => SelfLife) => {
      setData((prev) => {
        if (!prev) return prev
        const next = fn(prev)
        persist(next)
        return next
      })
    },
    [persist],
  )

  return { data, setData, update, persist, today }
}
