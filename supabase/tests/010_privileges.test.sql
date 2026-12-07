-- 기본 권한: 클라이언트(anon·authenticated)는 정확히 여기 적은 권한만 가진다.
-- B0-2에서는 아무 권한도 없었고, B0-3에서 본인 행 권한과 함수 실행 권한을 명시적으로 열었다.
-- 권한이 늘어나면 이 테스트가 실패한다. docs/DATABASE.md 7.1·7.2·7.6절, ADR-010·014.
begin;
select plan(23);

-- anon: 테이블 권한 없음
select table_privs_are('public', t, 'anon', array[]::text[], format('anon: %s 테이블 권한 없음', t))
from unnest(array['profiles', 'profile_roles', 'people', 'person_versions',
                  'life_events', 'life_event_versions', 'audit_log']) t;

-- authenticated: 본인 행을 읽는 SELECT만 테이블 단위. DELETE는 어디에도 없다.
select table_privs_are('public', t, 'authenticated', p, format('authenticated: %s 테이블 권한 %s', t, p))
from (values ('profiles', array['SELECT']), ('people', array['SELECT']), ('life_events', array['SELECT']),
             ('profile_roles', array[]::text[]), ('person_versions', array[]::text[]),
             ('life_event_versions', array[]::text[]), ('audit_log', array[]::text[])) v(t, p);

-- 열 단위 쓰기 권한: 정확히 이 열들만. 특권 열(kind, owner_profile_id, author_profile_id, last_editor_profile_id,
-- draft_status, published_version_id, age_*, deleted_at, slug, death_*)은 없다.
select is(
  array(
    select table_name || '.' || privilege_type || '.' || column_name
    from information_schema.column_privileges
    where table_schema = 'public' and grantee = 'authenticated' and privilege_type <> 'SELECT'
    order by 1
  ),
  array(select unnest(array[
    'life_events.INSERT.anchor', 'life_events.INSERT.end_age', 'life_events.INSERT.end_on',
    'life_events.INSERT.end_precision', 'life_events.INSERT.event_type', 'life_events.INSERT.kind',
    'life_events.INSERT.person_id', 'life_events.INSERT.sensitive', 'life_events.INSERT.start_age',
    'life_events.INSERT.start_on', 'life_events.INSERT.start_precision', 'life_events.INSERT.summary',
    'life_events.INSERT.title', 'life_events.INSERT.visibility',
    'life_events.UPDATE.anchor', 'life_events.UPDATE.end_age', 'life_events.UPDATE.end_on',
    'life_events.UPDATE.end_precision', 'life_events.UPDATE.event_type', 'life_events.UPDATE.kind',
    'life_events.UPDATE.sensitive', 'life_events.UPDATE.start_age', 'life_events.UPDATE.start_on',
    'life_events.UPDATE.start_precision', 'life_events.UPDATE.summary', 'life_events.UPDATE.title',
    'life_events.UPDATE.visibility',
    'people.UPDATE.birth_on', 'people.UPDATE.birth_precision', 'people.UPDATE.display_name',
    'people.UPDATE.visibility',
    'profiles.UPDATE.display_name', 'profiles.UPDATE.life_span_pref', 'profiles.UPDATE.show_birth_year'
  ]) order by 1),
  'authenticated: 열 단위 쓰기 권한은 정해진 열만'
);
select is(
  (select count(*)::int from information_schema.column_privileges
   where table_schema = 'public' and grantee = 'anon'),
  0,
  'anon: public 열 단위 권한 없음'
);

-- 정책: 본인 행(또는 editor의 공개 인물) 범위만. anon·public 대상 정책은 없다.
select is(
  array(
    select tablename || '.' || policyname || ':' || array_to_string(roles, ',') from pg_catalog.pg_policies
    where schemaname = 'public' and roles && array['anon', 'authenticated', 'public']::name[]
    order by 1
  ),
  array['life_events.events_insert_editable:authenticated', 'life_events.events_select_editable:authenticated',
        'life_events.events_update_editable:authenticated', 'people.people_select_editable:authenticated',
        'people.people_update_editable:authenticated', 'profiles.profiles_select_own:authenticated',
        'profiles.profiles_update_own:authenticated'],
  'anon·authenticated·public 대상 RLS 정책은 정해진 7개뿐'
);

-- private 스키마와 그 함수
select schema_privs_are('private', 'anon', array[]::text[], 'anon: private 스키마 권한 없음');
select schema_privs_are('private', 'authenticated', array[]::text[], 'authenticated: private 스키마 권한 없음');
select schema_privs_are('private', 'ingestion_writer', array[]::text[], 'ingestion_writer: private 스키마 권한 없음');

select is(
  array(
    select n.nspname || '.' || p.proname from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('private', 'public') and has_function_privilege('anon', p.oid, 'execute')
    order by 1
  ),
  array['public.person_timeline', 'public.public_person'],
  'anon: 공개 읽기 함수만 실행 가능'
);

select is(
  array(
    select n.nspname || '.' || p.proname from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('private', 'public') and has_function_privilege('authenticated', p.oid, 'execute')
    order by 1
  ),
  array['private.can_edit_person',
        'public.admin_grant_role', 'public.admin_revoke_role', 'public.create_public_person',
        'public.mark_disputed', 'public.person_timeline', 'public.public_person', 'public.restore_event',
        'public.review_approve', 'public.review_reject', 'public.soft_delete_event', 'public.unpublish'],
  'authenticated: RLS 정책용 can_edit_person과 공개 함수만 실행 가능 (특권 함수는 안에서 역할 확인)'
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
