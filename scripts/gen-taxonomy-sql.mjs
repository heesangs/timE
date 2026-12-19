// 분류 어휘 v1(JSON) → 시드 마이그레이션(SQL). docs/TAXONOMY.md 4·6절.
// 만들기: node scripts/gen-taxonomy-sql.mjs
// 시드가 병합된 뒤에는 다시 만들지 않는다(병합된 마이그레이션은 고치지 않는다). 어휘를 추가할 때는 새 마이그레이션을 쓴다.
// scripts/gen-taxonomy-sql.test.ts가 생성 파일이 원본과 같은지 검사한다 (CI).
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

export const VOCAB_PATH = fileURLToPath(new URL('../ingestion/taxonomy/v1.json', import.meta.url))
export const SQL_PATH = fileURLToPath(new URL('../supabase/migrations/20261219120000_taxonomy_seed_v1.sql', import.meta.url))

const lit = (v) => `'${String(v).replaceAll("'", "''")}'`
const rows = (list) => list.map((cols) => `  (${cols.map(lit).join(', ')})`).join(',\n')

/** @param {{ taxonomyVersion: number, status: string, terms: Array<{ facet: string, slug: string, label: string, definition: string, parent: string | null }> }} vocab */
export function renderTaxonomySql(vocab) {
  if (vocab.status !== 'approved') throw new Error('승인된 어휘만 시드로 만든다')
  const version = Number(vocab.taxonomyVersion)
  const roots = vocab.terms.filter((t) => !t.parent)
  const children = vocab.terms.filter((t) => t.parent)
  return `-- 자동 생성 파일. 직접 고치지 않는다.
-- 원본: ingestion/taxonomy/v1.json (2026-12-19 승인), 생성: node scripts/gen-taxonomy-sql.mjs
-- B1: 분류 어휘 v${version} 시드 ${vocab.terms.length}개. 부모를 먼저 넣는다 (docs/TAXONOMY.md 4절).
-- 되돌리기: 어휘를 쓰는 연결(event_terms, person_terms)이 없을 때 taxonomy_version = ${version} 행을 자식부터 지운다.

insert into public.taxonomy_terms (taxonomy_version, facet, slug, label, definition)
select ${version}, v.facet, v.slug, v.label, v.definition
from (values
${rows(roots.map((t) => [t.facet, t.slug, t.label, t.definition]))}
) as v (facet, slug, label, definition);

insert into public.taxonomy_terms (taxonomy_version, facet, slug, label, definition, parent_id)
select ${version}, v.facet, v.slug, v.label, v.definition,
       (select p.id from public.taxonomy_terms p
        where p.taxonomy_version = ${version} and p.facet = v.facet and p.slug = v.parent)
from (values
${rows(children.map((t) => [t.facet, t.slug, t.label, t.definition, t.parent]))}
) as v (facet, slug, label, definition, parent);
`
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  writeFileSync(SQL_PATH, renderTaxonomySql(JSON.parse(readFileSync(VOCAB_PATH, 'utf8'))))
  console.log(`wrote ${SQL_PATH}`)
}
