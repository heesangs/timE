-- public 스키마의 모든 테이블은 RLS가 켜져 있어야 한다 (docs/DATABASE.md 7절, AGENTS.md 1절 10).
-- 테이블이 없어도 통과한다. 새 테이블을 만들고 RLS를 빠뜨리면 실패한다.
begin;
select plan(1);

select is(
  array(
    select c.relname::text
    from pg_catalog.pg_class c
    join pg_catalog.pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity
    order by 1
  ),
  array[]::text[],
  'public 테이블은 모두 RLS가 켜져 있다'
);

select * from finish();
rollback;
