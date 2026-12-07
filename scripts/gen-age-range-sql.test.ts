// 나이 범위 pgTAP 테스트가 공유 사례(JSON)와 같은지 검사한다. 다르면: node scripts/gen-age-range-sql.mjs
import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'
import { CASES_PATH, SQL_PATH, renderAgeRangeSql } from './gen-age-range-sql.mjs'

it('supabase/tests/age_range_cases.test.sql이 ageRange.cases.json에서 다시 만든 것과 같다', () => {
  const shared = JSON.parse(readFileSync(CASES_PATH, 'utf8'))
  expect(readFileSync(SQL_PATH, 'utf8')).toBe(renderAgeRangeSql(shared))
})
