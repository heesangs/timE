-- B1: v1 분류 어휘 시드. 내용이 원본(v1.json)과 같은지는 scripts/gen-taxonomy-sql.test.ts가 검사하고,
-- 여기서는 DB에 들어간 개수·계층과 2026-12-19에 승인한 결정을 확인한다.
begin;
select plan(7);

select results_eq(
  $$ select facet, count(*)::int from public.taxonomy_terms where taxonomy_version = 1 group by facet order by facet $$,
  $$ values ('concern', 14), ('interest', 14), ('theme', 15), ('trait', 12), ('value', 15) $$,
  'v1 어휘는 facet마다 정해진 개수가 있다 (합계 70)');
select is((select count(*)::int from public.taxonomy_terms where taxonomy_version = 1 and (status <> 'active' or definition is null)),
          0, '모든 v1 어휘가 active이고 정의가 있다');
select is((select count(*)::int from public.taxonomy_terms where taxonomy_version = 1 and parent_id is not null),
          10, '부모가 있는 어휘는 10개다');
select is_empty(
  $$ select c.slug from public.taxonomy_terms c join public.taxonomy_terms p on p.id = c.parent_id
     where c.taxonomy_version = 1
       and (p.taxonomy_version <> 1 or p.facet <> c.facet or p.parent_id is not null) $$,
  '부모는 같은 버전·같은 facet에 있고 2단계를 넘지 않는다');
select is((select p.slug from public.taxonomy_terms c join public.taxonomy_terms p on p.id = c.parent_id
           where c.taxonomy_version = 1 and c.facet = 'theme' and c.slug = 'parenting'),
          'family-life', '자식이 원본에 적힌 부모에 연결된다');
select is((select count(*)::int from public.taxonomy_terms
           where taxonomy_version = 1 and facet = 'theme' and slug in ('hardship', 'founding') and parent_id is null),
          2, '역경과 창업·시작에는 부모가 없다');
select results_eq(
  $$ select slug, label from public.taxonomy_terms where taxonomy_version = 1 and facet = 'trait'
     and slug in ('ambitious', 'collaborative', 'independent-minded', 'reflective') order by slug $$,
  $$ values ('ambitious', '큰 포부'), ('collaborative', '협력'), ('independent-minded', '독립심'), ('reflective', '성찰') $$,
  '고친 이름이 들어 있다');

select * from finish();
rollback;
