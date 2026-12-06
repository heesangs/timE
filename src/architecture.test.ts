// 폴더 경계 규칙 검사 (로드맵 1-8, AGENTS.md 2절). 새 패키지 없이 소스 원문을 읽어 검사한다.
import { describe, expect, it } from 'vitest'

const sources = import.meta.glob<string>('./**/*.{ts,tsx}', { query: '?raw', import: 'default', eager: true })

/** './features/x/ui/A.tsx' → 'features/x/ui/A.tsx'. 테스트 파일은 제외한다. */
const files = Object.entries(sources)
  .map(([key, code]) => ({ path: key.replace(/^\.\//, ''), code }))
  .filter((f) => !/\.test\.tsx?$/.test(f.path))

function dirname(p: string): string {
  return p.split('/').slice(0, -1).join('/')
}

function normalize(p: string): string {
  const out: string[] = []
  for (const part of p.split('/')) {
    if (part === '' || part === '.') continue
    if (part === '..') out.pop()
    else out.push(part)
  }
  return out.join('/')
}

/** 파일의 import 대상. 상대 경로는 src 기준 경로로, 패키지는 이름 그대로. */
function importsOf(file: { path: string; code: string }): string[] {
  const specs = [...file.code.matchAll(/(?:from|import)\s*['"]([^'"]+)['"]/g)].map((m) => m[1]!)
  return specs.map((s) => (s.startsWith('.') ? normalize(`${dirname(file.path)}/${s}`) : s))
}

function stripComments(code: string): string {
  return code.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:'"`])\/\/.*$/gm, '$1')
}

function violations(check: (file: { path: string; code: string }) => string[]): string[] {
  return files.flatMap((f) => check(f).map((v) => `${f.path}: ${v}`))
}

describe('폴더 경계', () => {
  it('소스 파일을 읽는다', () => {
    expect(files.length).toBeGreaterThan(20)
  })

  it('domain은 React·문구·feature·저장소·app을 모른다', () => {
    const found = violations((f) =>
      f.path.startsWith('domain/')
        ? importsOf(f).filter((t) => t === 'react' || /^(features|shared|data|app)\//.test(t))
        : [],
    )
    expect(found).toEqual([])
  })

  it('feature끼리 직접 import하지 않는다', () => {
    const found = violations((f) => {
      const own = /^features\/([^/]+)\//.exec(f.path)?.[1]
      if (!own) return []
      return importsOf(f).filter((t) => {
        const other = /^features\/([^/]+)\//.exec(t)?.[1]
        return other !== undefined && other !== own
      })
    })
    expect(found).toEqual([])
  })

  it('shared와 data는 feature와 app을 모른다', () => {
    const found = violations((f) =>
      /^(shared|data)\//.test(f.path) ? importsOf(f).filter((t) => /^(features|app)\//.test(t)) : [],
    )
    expect(found).toEqual([])
  })

  it('data/ 밖에서는 저장소 인터페이스와 그 구현만 import한다 (storage·스키마 직접 사용 금지)', () => {
    const allowed = new Set(['data/repositories', 'data/local/LocalLifeRepository'])
    const found = violations((f) =>
      f.path.startsWith('data/')
        ? []
        : importsOf(f).filter((t) => t.startsWith('data/') && !allowed.has(t.replace(/\.tsx?$/, ''))),
    )
    expect(found).toEqual([])
  })

  it('localStorage는 data/에서만 쓴다', () => {
    const found = violations((f) =>
      !f.path.startsWith('data/') && /\blocalStorage\b/.test(stripComments(f.code)) ? ['localStorage'] : [],
    )
    expect(found).toEqual([])
  })

  it('한국어 문구는 shared/copy에만 둔다', () => {
    const literal = /(['"`])(?:(?!\1)[^\\\n]|\\.)*[가-힣](?:(?!\1)[^\\\n]|\\.)*\1/g
    const found = violations((f) =>
      f.path.startsWith('shared/copy/') ? [] : (stripComments(f.code).match(literal) ?? []),
    )
    expect(found).toEqual([])
  })
})
