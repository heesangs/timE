-- 수집 워커 DB 역할(ingestion_writer): 인물 작업본을 ai_extracted로만 넣을 수 있고, 공개·검토 상태를 정하거나
-- 사용자 데이터를 읽을 수 없다. docs/DATABASE.md 4.5·6.2·7.2·7.6절, AGENTS.md 9절.
begin;
select plan(13);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'owner@example.test');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-0000000000c1', 'self', '00000000-0000-0000-0000-0000000000c1', '1990-01-01', 'day');

-- 테스트 안에서만 postgres가 ingestion_writer로 바꿀 수 있게 한다 (rollback으로 되돌린다).
grant ingestion_writer to postgres with set true;

-- 문장 하나만 ingestion_writer로 실행한다. pgTAP 함수는 postgres로 돈다.
-- 오류가 나면 throws_ok의 하위 트랜잭션이 되돌려지면서 role 설정도 함께 되돌아간다.
create function pg_temp.as_ingestion(p_sql text) returns void language plpgsql as $f$
begin
  set local role ingestion_writer;
  execute p_sql;
  reset role;
end;
$f$;

select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (id, kind, display_name, birth_on, birth_precision)
     values ('10000000-0000-0000-0000-0000000000c2', 'public_figure', '허구 인물', '1879-01-01', 'year')$s$) $q$,
  '공개 인물 작업본을 넣을 수 있다');
select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('20000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c2',
             'past', 'choice', 'date', '1900-01-01', 'year', '허구의 선택')$s$) $q$,
  '공개 인물 사건 작업본을 넣을 수 있다');

select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind, display_name, draft_status) values ('public_figure', 'x', 'verified')$s$) $q$,
  '42501', null, 'draft_status를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind, display_name, visibility) values ('public_figure', 'x', 'public')$s$) $q$,
  '42501', null, 'visibility를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_age, title, published_version_id)
     values ('10000000-0000-0000-0000-0000000000c2', 'past', 'choice', 'age', 20, 'x', null)$s$) $q$,
  '42501', null, 'published_version_id를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind) values ('self')$s$) $q$,
  '42501', null, 'self Person을 만들 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-0000000000c1', 'past', 'memory', 'age', 20, 'x')$s$) $q$,
  '42501', null, '사용자의 self Person에 사건을 넣을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.people$s$) $q$, '42501', null, 'people을 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.profiles$s$) $q$, '42501', null, 'profiles를 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select action from public.audit_log$s$) $q$, '42501', null, 'audit_log를 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$update public.life_events set title = 'x' where id = '20000000-0000-0000-0000-0000000000c1'$s$) $q$,
  '42501', null, '고칠 수 없다 (insert만)');


select is((select draft_status || ':' || coalesce(published_version_id::text, 'null') from public.people
           where id = '10000000-0000-0000-0000-0000000000c2'),
          'ai_extracted:null', '넣은 Person은 ai_extracted, 공개 버전 없음');
select is((select draft_status || ':' || coalesce(author_profile_id::text, 'null') || ':' || age_min
           from public.life_events where id = '20000000-0000-0000-0000-0000000000c1'),
          'ai_extracted:null:20.00', '넣은 사건은 ai_extracted, 작성자 없음, 나이 계산됨');

select * from finish();
rollback;
