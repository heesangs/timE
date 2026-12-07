// 나이 범위 공유 사례(JSON) → pgTAP 테스트(SQL). AGENTS.md 4절: computeAgeRange와 DB 함수가 같은 사례를 통과해야 한다.
// 사례를 고치면 다시 만든다: node scripts/gen-age-range-sql.mjs
// scripts/gen-age-range-sql.test.ts가 생성 파일이 사례와 같은지 검사한다 (CI).
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

export const CASES_PATH = fileURLToPath(new URL('../src/domain/time/ageRange.cases.json', import.meta.url))
export const SQL_PATH = fileURLToPath(new URL('../supabase/tests/age_range_cases.test.sql', import.meta.url))

const lit = (v) => (v === null || v === undefined ? 'null' : `'${String(v).replaceAll("'", "''")}'`)
const num = (v) => (v === null || v === undefined ? 'null' : String(v))

/** @param {{ cases: Array<{ name: string, birth: { on: string, precision: string } | null, event: Record<string, unknown>, expected: { age_min: number, age_max: number } | null }> }} shared */
export function renderAgeRangeSql(shared) {
  const lines = [
    '-- 자동 생성 파일. 직접 고치지 않는다.',
    '-- 원본: src/domain/time/ageRange.cases.json, 생성: node scripts/gen-age-range-sql.mjs',
    '-- private.compute_age_range가 src/domain/time/ageRange.ts와 같은 결과를 내는지 검사한다 (ADR-005).',
    'begin;',
    `select plan(${shared.cases.length});`,
    '',
  ]
  for (const c of shared.cases) {
    const e = c.event
    const args = [
      lit(e.anchor),
      `${num(e.start_age)}::numeric`,
      `${num(e.end_age)}::numeric`,
      `${lit(e.start_on)}::date`,
      lit(e.start_precision),
      `${lit(e.end_on)}::date`,
      lit(e.end_precision),
      `${lit(c.birth?.on)}::date`,
      lit(c.birth?.precision),
    ].join(', ')
    const expected = c.expected ? `array[${c.expected.age_min}, ${c.expected.age_max}]::numeric[]` : 'array[null, null]::numeric[]'
    lines.push(
      'select is(',
      `  (select array[r.age_min, r.age_max] from private.compute_age_range(${args}) r),`,
      `  ${expected},`,
      `  ${lit(c.name)}`,
      ');',
    )
  }
  lines.push('', 'select * from finish();', 'rollback;', '')
  return lines.join('\n')
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  writeFileSync(SQL_PATH, renderAgeRangeSql(JSON.parse(readFileSync(CASES_PATH, 'utf8'))))
  console.log(`wrote ${SQL_PATH}`)
}
