// 분류 어휘(v1)와 정답셋 파일의 형식 검사 (로드맵 B1). 규칙: docs/TAXONOMY.md, ingestion/eval/README.md
import { readFileSync } from 'node:fs'
import * as v from 'valibot'
import { describe, expect, it } from 'vitest'
import { computeAgeRange, type EventTime } from '../../src/domain/time/ageRange'
import { isPartialDate, type PartialDate } from '../../src/domain/time/partialDate'
import taxonomy from '../taxonomy/v1.json'

const MAX_EXCERPT = 300
const MAX_EVENT_TERMS = 3
const MIN_WEIGHT = 0.5
const MIN_PERSON_TERM_EVIDENCE = 2

// ---- 어휘 -----------------------------------------------------------------

const termKeys = new Set(taxonomy.terms.map((t) => `${t.facet}:${t.slug}`))
const eventTypes = new Map(taxonomy.eventTypes.map((e) => [e.slug, e]))

describe('분류 어휘 v1', () => {
  it('facet:slug가 겹치지 않고, slug는 영문 소문자와 -', () => {
    expect(termKeys.size).toBe(taxonomy.terms.length)
    for (const t of taxonomy.terms) expect(t.slug).toMatch(/^[a-z]+(-[a-z]+)*$/)
  })

  it('모든 분류어의 facet이 정의되어 있다', () => {
    const facets = new Set(taxonomy.facets.map((f) => f.slug))
    for (const t of taxonomy.terms) expect(facets.has(t.facet), t.slug).toBe(true)
  })

  it('부모는 같은 facet에 있고, 2단계까지만', () => {
    for (const t of taxonomy.terms) {
      if (!t.parent) continue
      const parent = taxonomy.terms.find((p) => p.facet === t.facet && p.slug === t.parent)
      expect(parent, `${t.facet}:${t.slug}`).toBeDefined()
      expect(parent?.parent, `${t.facet}:${t.slug}의 부모에 부모가 있다`).toBeNull()
    }
  })

  it('facet마다 10~15개', () => {
    for (const f of taxonomy.facets) {
      const n = taxonomy.terms.filter((t) => t.facet === f.slug).length
      expect(n, f.slug).toBeGreaterThanOrEqual(10)
      expect(n, f.slug).toBeLessThanOrEqual(15)
    }
  })

  it('사건 유형 우선순위는 사용자 전용을 뺀 모든 유형을 한 번씩 담는다', () => {
    const forPeople = taxonomy.eventTypes.filter((e) => !e.userOnly).map((e) => e.slug)
    expect([...taxonomy.eventTypePrecedence].sort()).toEqual([...forPeople].sort())
  })

  it('칩 연결 대상 분류어가 있다', () => {
    for (const c of taxonomy.chipLinks) expect(termKeys.has(c.term), c.chip).toBe(true)
  })

  it('docs/TAXONOMY.md의 표와 같다', () => {
    const doc = readFileSync(new URL('../../docs/TAXONOMY.md', import.meta.url), 'utf8')
    const docTerms = [...doc.matchAll(/^\| `([a-z]+:[a-z-]+)` \| (.+?) \| (.+?) \| (.*?) ?\|$/gm)].map((m) => m.slice(1, 5).join(' | '))
    const docTypes = [...doc.matchAll(/^\| `([a-z_]+)` \|/gm)].map((m) => m[1])
    const docChips = [...doc.matchAll(/^\| (#\S+) \| (\w+) \| `([a-z]+:[a-z-]+)` \|/gm)].map((m) => `${m[1]} ${m[2]} ${m[3]}`)
    const labels = new Map(taxonomy.terms.map((t) => [`${t.facet}:${t.slug}`, t.label]))
    expect(docTerms).toEqual(
      taxonomy.terms.map((t) => {
        const parent = t.parent ? `${t.facet}:${t.parent}` : null
        return [`${t.facet}:${t.slug}`, t.label, t.definition, parent ? `\`${parent}\` ${labels.get(parent)}` : ''].join(' | ')
      }),
    )
    expect(docTypes).toEqual(taxonomy.eventTypes.map((e) => e.slug))
    expect(docChips).toEqual(taxonomy.chipLinks.map((c) => `${c.chip} ${c.kind} ${c.term}`))
  })
})

// ---- 정답셋 파일 형식 --------------------------------------------------------

const partialDate = v.custom<PartialDate>(isPartialDate, '날짜는 { on, precision }이고 정확도보다 작은 단위는 01')

const evidence = v.object({
  source: v.string(),
  locator: v.pipe(v.string(), v.minLength(1)),
  excerpt: v.pipe(v.string(), v.minLength(1), v.maxLength(MAX_EXCERPT)),
  field: v.pipe(v.string(), v.minLength(1)),
})

const termLink = v.object({
  term: v.string(),
  weight: v.pipe(v.number(), v.minValue(MIN_WEIGHT), v.maxValue(1)),
})

const time = v.variant('anchor', [
  v.object({ anchor: v.literal('date'), start: partialDate, end: v.optional(v.nullable(partialDate)) }),
  v.object({
    anchor: v.literal('age'),
    startAge: v.pipe(v.number(), v.minValue(0)),
    endAge: v.optional(v.nullable(v.pipe(v.number(), v.minValue(0)))),
  }),
])

const goldFile = v.object({
  fictional: v.optional(v.boolean()),
  taxonomyVersion: v.literal(1),
  person: v.object({
    slug: v.pipe(v.string(), v.regex(/^[a-z0-9]+(-[a-z0-9]+)*$/)),
    displayName: v.pipe(v.string(), v.minLength(1)),
    birth: v.nullable(partialDate),
    death: v.nullable(partialDate),
    evidence: v.array(evidence),
  }),
  sources: v.pipe(
    v.array(
      v.object({
        id: v.string(),
        title: v.string(),
        author: v.nullable(v.string()),
        sourceType: v.string(),
        url: v.nullable(v.string()),
        license: v.pipe(v.string(), v.minLength(1)),
        retention: v.picklist(['reference_only', 'excerpt', 'licensed_full']),
      }),
    ),
    v.minLength(1),
  ),
  events: v.array(
    v.object({
      id: v.string(),
      kind: v.picklist(['past', 'plan']),
      eventType: v.string(),
      time,
      title: v.pipe(v.string(), v.minLength(1), v.maxLength(80)),
      evidence: v.pipe(v.array(evidence), v.minLength(1)),
      choice: v.optional(
        v.object({
          options: v.pipe(v.array(v.object({ label: v.string(), chosen: v.boolean() })), v.minLength(2)),
          rationale: v.nullable(v.string()),
          outcome: v.nullable(v.string()),
          evidence: v.array(evidence),
        }),
      ),
      terms: v.optional(v.pipe(v.array(termLink), v.maxLength(MAX_EVENT_TERMS)), []),
      note: v.optional(v.string()),
    }),
  ),
  personTerms: v.optional(
    v.array(
      v.object({
        term: v.string(),
        weight: v.pipe(v.number(), v.minValue(MIN_WEIGHT), v.maxValue(1)),
        evidenceEvents: v.pipe(v.array(v.string()), v.minLength(MIN_PERSON_TERM_EVIDENCE)),
      }),
    ),
    [],
  ),
  writtenBy: v.string(),
  reviewedBy: v.nullable(v.string()),
  reviewedAt: v.nullable(v.string()),
})

type GoldFile = v.InferOutput<typeof goldFile>

/** 스키마로 못 잡는 규칙: 어휘, 출처 연결, 근거 필드, 나이 계산. 어긋난 곳을 문장으로 돌려준다. */
export function checkGoldFile(raw: unknown): string[] {
  const parsed = v.safeParse(goldFile, raw)
  if (!parsed.success) return parsed.issues.map((i) => `${v.getDotPath(i) ?? '(root)'}: ${i.message}`)
  const g: GoldFile = parsed.output
  const problems: string[] = []
  const sourceIds = new Set(g.sources.map((s) => s.id))
  const eventIds = new Set(g.events.map((e) => e.id))
  const checkEvidence = (where: string, list: readonly { source: string }[]) => {
    for (const ev of list) if (!sourceIds.has(ev.source)) problems.push(`${where}: 없는 출처 ${ev.source}`)
  }
  const fieldsOf = (list: readonly { field: string }[]) => new Set(list.map((ev) => ev.field))

  checkEvidence('person', g.person.evidence)
  const personFields = fieldsOf(g.person.evidence)
  if (g.person.birth && !personFields.has('birth')) problems.push('person: birth 근거 없음')
  if (g.person.death && !personFields.has('death')) problems.push('person: death 근거 없음')

  for (const e of g.events) {
    const where = `events.${e.id}`
    const type = eventTypes.get(e.eventType)
    if (!type) problems.push(`${where}: 없는 사건 유형 ${e.eventType}`)
    else if (type.userOnly) problems.push(`${where}: ${e.eventType}은 사용자 기록 전용`)
    else if (!type.kinds.includes(e.kind)) problems.push(`${where}: ${e.eventType}에 kind=${e.kind}는 쓸 수 없음`)

    checkEvidence(where, e.evidence)
    if (!fieldsOf(e.evidence).has('time')) problems.push(`${where}: time 근거 없음`)

    if (e.choice) {
      if (e.eventType !== 'choice' && e.eventType !== 'turning_point') problems.push(`${where}: choice는 choice·turning_point에만`)
      checkEvidence(`${where}.choice`, e.choice.evidence)
      const fields = fieldsOf(e.choice.evidence)
      if (e.choice.rationale !== null && !fields.has('choice.rationale')) problems.push(`${where}: 선택 이유 근거 없음`)
      if (e.choice.outcome !== null && !fields.has('choice.outcome')) problems.push(`${where}: 선택 결과 근거 없음`)
    }

    for (const t of e.terms) if (!termKeys.has(t.term)) problems.push(`${where}: 없는 분류어 ${t.term}`)

    const eventTime: EventTime =
      e.time.anchor === 'age'
        ? { anchor: 'age', startAge: e.time.startAge, endAge: e.time.endAge ?? null }
        : { anchor: 'date', start: e.time.start, end: e.time.end ?? null }
    if (!computeAgeRange(eventTime, g.person.birth)) problems.push(`${where}: 나이 범위를 계산할 수 없음`)
  }

  for (const pt of g.personTerms) {
    if (!termKeys.has(pt.term)) problems.push(`personTerms: 없는 분류어 ${pt.term}`)
    for (const id of pt.evidenceEvents) if (!eventIds.has(id)) problems.push(`personTerms.${pt.term}: 없는 사건 ${id}`)
  }
  return problems
}

const examples = import.meta.glob<unknown>('./examples/*.json', { eager: true, import: 'default' })
const people = import.meta.glob<unknown>('./people/*.json', { eager: true, import: 'default' })

describe('정답셋 파일', () => {
  it('형식 예시가 있다', () => {
    expect(Object.keys(examples).length).toBeGreaterThan(0)
  })

  for (const [path, raw] of Object.entries({ ...examples, ...people })) {
    it(path, () => {
      expect(checkGoldFile(raw)).toEqual([])
    })
  }

  it('people/의 파일은 허구가 아니고, 파일 이름이 slug와 같다', () => {
    for (const [path, raw] of Object.entries(people)) {
      const g = raw as Partial<GoldFile>
      expect(g.fictional, path).not.toBe(true)
      expect(path, path).toBe(`./people/${g.person?.slug}.json`)
    }
  })
})
