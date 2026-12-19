// 어휘 시드 마이그레이션이 v1.json과 같은지 검사한다. 병합 전이면 다시 만든다: node scripts/gen-taxonomy-sql.mjs
// 병합 뒤에 어휘를 추가했다면 시드를 고치지 말고 새 마이그레이션을 쓰고, 이 검사를 그에 맞게 고친다.
import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'
import { SQL_PATH, VOCAB_PATH, renderTaxonomySql } from './gen-taxonomy-sql.mjs'

const vocab = JSON.parse(readFileSync(VOCAB_PATH, 'utf8'))

it('taxonomy_seed_v1.sql이 v1.json에서 다시 만든 것과 같다', () => {
  expect(readFileSync(SQL_PATH, 'utf8')).toBe(renderTaxonomySql(vocab))
})

it('승인되지 않은 어휘로는 시드를 만들지 않는다', () => {
  expect(() => renderTaxonomySql({ ...vocab, status: 'draft' })).toThrow()
})
