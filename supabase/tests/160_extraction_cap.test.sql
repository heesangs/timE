-- B2-3 (B): 추출 상한. 검토 대기 중인 공개 인물 사건이 상한 이상이면 수집 워커가 새 작업본을 넣지 못한다.
-- 사람(editor)은 막지 않는다. 상한은 admin만 바꾼다. ADR-019(제안). 인물은 모두 허구다.
begin;
select plan(16);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000016e01', 'e1@example.test'),
  ('00000000-0000-0000-0000-000000016f01', 'r1@example.test'),
  ('00000000-0000-0000-0000-000000016c01', 'admin@example.test'),
  ('00000000-0000-0000-0000-000000016b01', 'u@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000016e01', 'editor'),
  ('00000000-0000-0000-0000-000000016f01', 'reviewer'),
  ('00000000-0000-0000-0000-000000016c01', 'admin');
-- self 기록은 대기 수에 들어가지 않는다
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000016b01', 'self', '00000000-0000-0000-0000-000000016b01', '1990-01-01', 'day');
insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
select '10000000-0000-0000-0000-000000016b01', 'past', 'memory', 'age', 20, '나의 기억 ' || i from generate_series(1, 5) i;

grant ingestion_writer to postgres with set true;
create function pg_temp.as_ingestion(p_sql text) returns void language plpgsql as $f$
begin
  set local role ingestion_writer;
  execute p_sql;
  reset role;
end;
$f$;
create function pg_temp.login(p_uid text) returns void language sql as $f$
  select set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_uid), true);
$f$;
grant execute on function pg_temp.login(text) to authenticated;
-- 워커로 ingestion_capacity를 부른다
create function pg_temp.capacity() returns text language plpgsql as $f$
declare r record;
begin
  set local role ingestion_writer;
  select * into r from public.ingestion_capacity();
  reset role;
  return r.pending || ':' || r.cap || ':' || r.paused;
end;
$f$;

select is((select extraction_cap from private.review_settings), 100, '처음 상한은 100');
select ok(not has_function_privilege('authenticated', 'public.ingestion_capacity()', 'execute'),
          '로그인 사용자는 상한 확인 함수를 실행할 수 없다');
select ok(not has_function_privilege('ingestion_writer', 'public.admin_set_extraction_cap(int)', 'execute'),
          '수집 워커는 상한을 바꿀 수 없다');

-- ---- 상한 바꾸기 (admin) -----------------------------------------------------------
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000016f01');
select throws_ok($$ select public.admin_set_extraction_cap(3) $$, '42501', null, 'reviewer는 상한을 바꿀 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000016c01');
select throws_ok($$ select public.admin_set_extraction_cap(0) $$, '22023', null, '상한은 1-10000');
select lives_ok($$ select public.admin_set_extraction_cap(3) $$, 'admin은 상한을 바꾼다');
reset role;
select is((select (detail ->> 'old') || '->' || (detail ->> 'new') from public.audit_log where action = 'admin_set_extraction_cap'),
          '100->3', '상한 변경은 감사 기록에 남는다');

-- ---- 상한까지 워커가 넣는다 --------------------------------------------------------------
select lives_ok($q$ select pg_temp.as_ingestion($s$insert into public.people (id, kind, display_name, birth_on, birth_precision)
     values ('10000000-0000-0000-0000-000000016d01', 'public_figure', '허구 인물', '1879-01-01', 'year')$s$) $q$,
     '상한 아래에서는 인물 작업본을 넣는다');
select lives_ok($q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     select '10000000-0000-0000-0000-000000016d01', 'past', 'failure', 'date', make_date(1900 + i, 1, 1), 'year', '허구 사건 ' || i
     from generate_series(1, 3) i$s$) $q$,
     '상한 아래에서는 사건 작업본을 넣는다 (한 문장 안에서는 행마다 검사)');
select is(pg_temp.capacity(), '3:3:true', '대기 수·상한·멈춤 여부를 알려준다 (self 제외)');

select throws_ok($q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('10000000-0000-0000-0000-000000016d01', 'past', 'failure', 'date', '1950-01-01', 'year', '허구 사건 넘침')$s$) $q$,
     '55000', null, '상한에 닿으면 워커는 사건을 넣을 수 없다');
select throws_ok($q$ select pg_temp.as_ingestion($s$insert into public.people (kind, display_name) values ('public_figure', '허구 인물 둘')$s$) $q$,
     '55000', null, '상한에 닿으면 워커는 인물도 넣을 수 없다');

-- 사람은 막지 않는다
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000016e01');
select lives_ok($$ select public.create_public_person('허구 편집 인물', 'fictional-edit-16', '1801-01-01', 'year', '1870-01-01', 'year') $$,
                'editor는 상한과 관계없이 쓸 수 있다');

-- 검토가 끝나 대기가 줄면 다시 넣을 수 있다
reset role;
update public.life_events set deleted_at = now() where title = '허구 사건 1';
select is(pg_temp.capacity(), '2:3:false', '대기가 줄면 멈춤이 풀린다');
select lives_ok($q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('10000000-0000-0000-0000-000000016d01', 'past', 'failure', 'date', '1950-01-01', 'year', '허구 사건 다시')$s$) $q$,
     '상한 아래로 내려가면 워커가 다시 넣는다');
select throws_ok($q$ select pg_temp.as_ingestion($s$select * from private.review_settings$s$) $q$,
     '42501', null, '워커는 설정을 직접 읽을 수 없다');

select * from finish();
rollback;
