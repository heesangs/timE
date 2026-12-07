-- 기본 권한: B0-2 시점에는 클라이언트(anon·authenticated)가 어떤 테이블·내부 함수도 쓸 수 없다.
-- 본인 행 권한은 B0-3에서 명시적으로 연다. docs/DATABASE.md 7.1·7.2·7.6절, ADR-010.
begin;
select plan(21);

-- 테이블 권한: 없음 (select·insert·update·delete 모두). 직접 DELETE도 여기서 막힌다.
select table_privs_are('public', t, r, array[]::text[], format('%s: %s 테이블 권한 없음', r, t))
from unnest(array['profiles', 'profile_roles', 'people', 'person_versions',
                  'life_events', 'life_event_versions', 'audit_log']) t
cross join unnest(array['anon', 'authenticated']) r;

-- 열 단위 권한도 없음
select is(
  (select count(*)::int from information_schema.column_privileges
   where table_schema = 'public' and grantee in ('anon', 'authenticated')),
  0,
  'anon·authenticated: public 열 단위 권한 없음'
);

-- 정책도 없음 (RLS가 켜져 있고 정책이 없으면 모두 거부)
select is(
  (select count(*)::int from pg_catalog.pg_policies
   where schemaname = 'public' and roles && array['anon', 'authenticated', 'public']::name[]),
  0,
  'anon·authenticated·public 대상 RLS 정책 없음'
);

-- private 스키마와 그 함수
select schema_privs_are('private', 'anon', array[]::text[], 'anon: private 스키마 권한 없음');
select schema_privs_are('private', 'authenticated', array[]::text[], 'authenticated: private 스키마 권한 없음');
select schema_privs_are('private', 'ingestion_writer', array[]::text[], 'ingestion_writer: private 스키마 권한 없음');

select is(
  array(
    select p.proname::text from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('private', 'public')
      and (has_function_privilege('anon', p.oid, 'execute')
           or has_function_privilege('authenticated', p.oid, 'execute'))
    order by 1
  ),
  array[]::text[],
  'anon·authenticated: private·public 함수 실행 권한 없음'
);

select is(
  array(
    select p.proname::text from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private' and has_function_privilege('ingestion_writer', p.oid, 'execute')
    order by 1
  ),
  array['is_self_person'],
  'ingestion_writer: RLS 정책용 is_self_person만 실행 가능'
);

select * from finish();
rollback;
