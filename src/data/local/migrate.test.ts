import { describe, expect, it } from 'vitest'
import type { AppData } from '../../domain/types'
import { parseSelfLife } from '../schemas/selfLife'
import { LOCAL_SELF_ID, migrateV1toV2 } from './migrate'

/** 실제 v1 형태: UUID와 UUID가 아닌 id(비보안 환경의 newId)가 섞여 있다. */
const v1: AppData = {
  version: 1,
  birthDate: '1990-05-01',
  lifeSpan: 80,
  firstReaction: 'rushed',
  firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
  traces: [
    { id: '6f1c2a5e-8a8b-4f7e-9a51-0d3c2b1a9e77', age: 34.2, kind: 'past', text: '첫 직장', createdAt: '2026-01-02T00:00:00.000Z' },
    { id: 'm4k2x9-1a2b3c', age: 60, kind: 'future', text: '바다 옆 집', createdAt: '2026-01-03T00:00:00.000Z' },
  ],
  reflections: [{ before: 'rushed', after: 'hopeful', createdAt: '2026-01-04T00:00:00.000Z' }],
}

describe('migrateV1toV2', () => {
  it('근사 없이 그대로 옮긴다', () => {
    expect(migrateV1toV2(v1)).toEqual({
      version: 2,
      person: { id: LOCAL_SELF_ID, birthOn: '1990-05-01', birthPrecision: 'day' },
      lifeSpanPref: 80,
      firstReaction: 'rushed',
      firstReactionAskedAt: '2026-01-01T00:00:00.000Z',
      events: [
        {
          id: '6f1c2a5e-8a8b-4f7e-9a51-0d3c2b1a9e77',
          kind: 'past',
          eventType: 'memory',
          anchor: 'age',
          startAge: 34.2,
          endAge: null,
          title: '첫 직장',
          recordedAt: '2026-01-02T00:00:00.000Z',
        },
        {
          id: 'm4k2x9-1a2b3c',
          kind: 'plan',
          eventType: 'wish',
          anchor: 'age',
          startAge: 60,
          endAge: null,
          title: '바다 옆 집',
          recordedAt: '2026-01-03T00:00:00.000Z',
        },
      ],
      reflections: [{ before: 'rushed', after: 'hopeful', createdAt: '2026-01-04T00:00:00.000Z' }],
    })
  })

  it('변환 결과는 v2 검증을 통과하고, 저장했다 읽어도 같다', () => {
    const v2 = migrateV1toV2(v1)
    expect(parseSelfLife(JSON.stringify(v2))).toEqual(v2)
  })

  it('v1 파서가 받아들인 긴 기록도 v2에서 버리지 않는다', () => {
    const long = { ...v1, traces: [{ ...v1.traces[0]!, text: '스무 자가 넘는 아주 긴 기록 본문이 들어 있는 경우' }] }
    expect(parseSelfLife(JSON.stringify(migrateV1toV2(long)))?.events).toHaveLength(1)
  })
})

describe('parseSelfLife', () => {
  const base = migrateV1toV2(v1)
  const raw = (overrides: Record<string, unknown>) => JSON.stringify({ ...base, ...overrides })

  it('비었거나 깨졌거나 version이 다르면 null', () => {
    expect(parseSelfLife(null)).toBeNull()
    expect(parseSelfLife('{broken')).toBeNull()
    expect(parseSelfLife('42')).toBeNull()
    expect(parseSelfLife(raw({ version: 1 }))).toBeNull()
    expect(parseSelfLife(raw({ person: { id: 'self', birthOn: 19900501, birthPrecision: 'day' } }))).toBeNull()
  })

  it('기준 수명·반응이 잘못되면 기본값으로 읽는다', () => {
    const data = parseSelfLife(raw({ lifeSpanPref: 90, firstReaction: 'angry', firstReactionAskedAt: 1 }))
    expect(data?.lifeSpanPref).toBe(100)
    expect(data?.firstReaction).toBeNull()
    expect(data?.firstReactionAskedAt).toBeNull()
  })

  it('잘못된 기록·관점 응답은 하나씩 걸러낸다', () => {
    const [good] = base.events
    const data = parseSelfLife(
      raw({
        events: [good, { ...good, kind: 'past', eventType: 'wish' }, { ...good, startAge: 'x' }, null],
        reflections: [{ before: 'x', after: 'hopeful', createdAt: 'c' }, ...base.reflections],
      }),
    )
    expect(data?.events).toEqual([good])
    expect(data?.reflections).toEqual(base.reflections)
  })

  it('events·reflections가 배열이 아니면 빈 배열', () => {
    const data = parseSelfLife(raw({ events: 'x', reflections: undefined }))
    expect(data?.events).toEqual([])
    expect(data?.reflections).toEqual([])
  })
})
