import { useEffect, useState } from 'react'
import type { SelfLife } from '../domain/types'
import { localLifeRepository } from '../data/local/LocalLifeRepository'
import { LifeApp } from './LifeApp'

/** 지금은 로그인이 없어 항상 로컬 저장소를 쓴다. 로그인이 생기면 여기서 Supabase 저장소로 바꾼다 (Phase 3). */
const repo = localLifeRepository

/**
 * 저장소에서 내 인생을 읽은 뒤 화면을 그린다.
 * 화면 상태(reducer)의 처음 값이 "저장된 데이터가 있는가"로 정해지므로, 읽기 전에는 아무것도 그리지 않는다.
 */
export default function App() {
  const [loaded, setLoaded] = useState<{ data: SelfLife | null } | null>(null)
  useEffect(() => {
    let alive = true
    void repo.loadSelf().then((data) => {
      if (alive) setLoaded({ data })
    })
    return () => {
      alive = false
    }
  }, [])

  if (!loaded) return null
  return <LifeApp repo={repo} initialData={loaded.data} />
}
