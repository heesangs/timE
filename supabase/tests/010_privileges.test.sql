-- 기본 권한: 클라이언트(anon·authenticated)는 정확히 여기 적은 권한만 가진다.
-- B0-2에서는 아무 권한도 없었고, B0-3에서 본인 행 권한과 함수 실행 권한을 명시적으로 열었다.
-- B2-1: 선택(event_choices)만 사건과 같은 범위로 열고, 출처·근거·추출 기록·분류어는 닫아 둔다(출처는 event_sources로만).
-- 권한이 늘어나면 이 테스트가 실패한다. docs/DATABASE.md 7.1·7.2·7.6절, ADR-010·014.
begin;
select plan(43);

-- anon: 테이블 권한 없음
select table_privs_are('public', t, 'anon', array[]::text[], format('anon: %s 테이블 권한 없음', t))
from unnest(array['profiles', 'profile_roles', 'people', 'person_versions',
                  'life_events', 'life_event_versions', 'audit_log',
                  'source_documents', 'extraction_runs', 'claims', 'taxonomy_terms',
                  'event_choices', 'event_terms', 'person_terms', 'review_flags', 'review_samples']) t;

-- authenticated: 본인 행을 읽는 SELECT만 테이블 단위. DELETE는 어디에도 없다.
select table_privs_are('public', t, 'authenticated', p, format('authenticated: %s 테이블 권한 %s', t, p))
from (values ('profiles', array['SELECT']), ('people', array['SELECT']), ('life_events', array['SELECT']),
             ('profile_roles', array[]::text[]), ('person_versions', array[]::text[]),
             ('life_event_versions', array[]::text[]), ('audit_log', array[]::text[]),
             ('event_choices', array['SELECT']), ('source_documents', array[]::text[]),
             ('extraction_runs', array[]::text[]), ('claims', array[]::text[]),
             ('taxonomy_terms', array[]::text[]), ('event_terms', array[]::text[]),
             ('person_terms', array[]::text[]), ('review_flags', array[]::text[]),
             ('review_samples', array[]::text[])) v(t, p);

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
    'event_choices.INSERT.event_id', 'event_choices.INSERT.options', 'event_choices.INSERT.outcome',
    'event_choices.INSERT.rationale',
    'event_choices.UPDATE.options', 'event_choices.UPDATE.outcome', 'event_choices.UPDATE.rationale',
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
  array['event_choices.event_choices_insert_editable:authenticated',
        'event_choices.event_choices_select_editable:authenticated',
        'event_choices.event_choices_update_editable:authenticated',
        'life_events.events_insert_editable:authenticated', 'life_events.events_select_editable:authenticated',
        'life_events.events_update_editable:authenticated', 'people.people_select_editable:authenticated',
        'people.people_update_editable:authenticated', 'profiles.profiles_select_own:authenticated',
        'profiles.profiles_update_own:authenticated'],
  'anon·authenticated·public 대상 RLS 정책은 정해진 10개뿐'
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
  array['public.event_sources', 'public.person_timeline', 'public.public_person'],
  'anon: 공개 읽기 함수만 실행 가능'
);

select is(
  array(
    select n.nspname || '.' || p.proname from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('private', 'public') and has_function_privilege('authenticated', p.oid, 'execute')
    order by 1
  ),
  array['private.can_edit_event', 'private.can_edit_person',
        'public.add_claim', 'public.add_source_document',
        'public.admin_grant_role', 'public.admin_revoke_role', 'public.admin_set_extraction_cap',
        'public.create_public_person',
        'public.event_sources', 'public.mark_disputed', 'public.my_review_feedback',
        'public.person_timeline', 'public.public_person', 'public.resolve_review_flag', 'public.restore_event',
        'public.review_approve', 'public.review_approve_green', 'public.review_claim', 'public.review_item',
        'public.review_queue', 'public.review_reject', 'public.review_sample_finish', 'public.review_sample_start',
        'public.set_event_terms', 'public.set_person_terms', 'public.soft_delete_event', 'public.unpublish'],
  'authenticated: RLS 정책용 can_edit_person·can_edit_event와 공개 함수만 실행 가능 (특권 함수는 안에서 역할 확인)'
);

select is(
  array(
    select p.proname::text from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private' and has_function_privilege('ingestion_writer', p.oid, 'execute')
    order by 1
  ),
  array['is_self_event', 'is_self_person'],
  'ingestion_writer: RLS 정책용 is_self_person·is_self_event만 실행 가능'
);

-- 수집 워커가 실행할 수 있는 public 함수는 상한 확인뿐이다. 승인·채택·표시 처리 함수는 실행할 수 없다 (D10).
select is(
  array(
    select p.proname::text from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and has_function_privilege('ingestion_writer', p.oid, 'execute')
    order by 1
  ),
  array['ingestion_capacity'],
  'ingestion_writer: public 함수는 ingestion_capacity만 실행 가능'
);

-- 수집 워커: 인물 테이블에 정해진 열만 insert하고, 어휘의 일부 열만 읽는다. 검토 상태·추출 방식은 쓸 수 없다.
select is(
  array(
    select table_name || '.' || privilege_type || '.' || column_name
    from information_schema.column_privileges
    where table_schema = 'public' and grantee = 'ingestion_writer'
      and table_name not in ('people', 'life_events')
    order by 1
  ),
  array(select unnest(array[
    'claims.INSERT.confidence', 'claims.INSERT.event_id', 'claims.INSERT.excerpt', 'claims.INSERT.extraction_run_id',
    'claims.INSERT.field', 'claims.INSERT.id', 'claims.INSERT.locator', 'claims.INSERT.person_id',
    'claims.INSERT.source_document_id', 'claims.INSERT.value',
    'event_choices.INSERT.event_id', 'event_choices.INSERT.options', 'event_choices.INSERT.outcome',
    'event_choices.INSERT.rationale',
    'event_terms.INSERT.claim_id', 'event_terms.INSERT.event_id', 'event_terms.INSERT.term_id',
    'event_terms.INSERT.weight',
    'extraction_runs.INSERT.cost_usd', 'extraction_runs.INSERT.finished_at', 'extraction_runs.INSERT.id',
    'extraction_runs.INSERT.model', 'extraction_runs.INSERT.prompt_version',
    'extraction_runs.INSERT.source_document_id', 'extraction_runs.INSERT.started_at', 'extraction_runs.INSERT.stats',
    'extraction_runs.INSERT.status', 'extraction_runs.INSERT.taxonomy_version',
    'person_terms.INSERT.claim_id', 'person_terms.INSERT.person_id', 'person_terms.INSERT.term_id',
    'person_terms.INSERT.weight',
    'review_flags.INSERT.claim_id', 'review_flags.INSERT.event_id', 'review_flags.INSERT.extraction_run_id',
    'review_flags.INSERT.id', 'review_flags.INSERT.kind', 'review_flags.INSERT.message',
    'review_flags.INSERT.person_id',
    'source_documents.INSERT.author', 'source_documents.INSERT.content_hash', 'source_documents.INSERT.fetched_at',
    'source_documents.INSERT.id', 'source_documents.INSERT.license', 'source_documents.INSERT.published_on',
    'source_documents.INSERT.retention', 'source_documents.INSERT.source_type', 'source_documents.INSERT.title',
    'source_documents.INSERT.url',
    'taxonomy_terms.SELECT.facet', 'taxonomy_terms.SELECT.id', 'taxonomy_terms.SELECT.slug',
    'taxonomy_terms.SELECT.status', 'taxonomy_terms.SELECT.taxonomy_version'
  ]) order by 1),
  'ingestion_writer: B2-1 테이블 열 권한은 정해진 열만 (claims.status·extracted_by·reviewed_* 없음)'
);

select * from finish();
rollback;
