-- 휴지통: 지우면 즉시 공개에서 빠지고, 30일 안에만 복구한다. 직접 DELETE는 없다. docs/DATABASE.md 4.6·7.3·7.6절.
begin;
select plan(17);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000008a1', 'a@example.test'),
  ('00000000-0000-0000-0000-0000000008b1', 'b@example.test'),
  ('00000000-0000-0000-0000-0000000008e1', 'e@example.test');
insert into public.profile_roles (profile_id, role) values ('00000000-0000-0000-0000-0000000008e1', 'editor');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-0000000008a1', 'self', '00000000-0000-0000-0000-0000000008a1', '1990-01-01', 'day');
update public.people set visibility = 'public' where id = '10000000-0000-0000-0000-0000000008a1';
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title, visibility) values
  ('20000000-0000-0000-0000-0000000008a1', '10000000-0000-0000-0000-0000000008a1', 'past', 'memory', 'age', 20, '#치열했던', 'public'),
  ('20000000-0000-0000-0000-0000000008a2', '10000000-0000-0000-0000-0000000008a1', 'past', 'memory', 'age', 21, '#오래된', 'private');
-- 승인된 공개 인물 사건 (승인은 서버 권한으로 흉내 낸다. 검토 함수는 070에서 검사)
insert into public.people (id, kind, display_name, birth_on, birth_precision, death_on, death_precision)
values ('10000000-0000-0000-0000-0000000008d1', 'public_figure', '허구 인물', '1879-01-01', 'year', '1955-01-01', 'year');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
values ('20000000-0000-0000-0000-0000000008d1', '10000000-0000-0000-0000-0000000008d1', 'past', 'choice', 'date', '1914-01-01', 'year', '허구의 선택');
with ev as (
  insert into public.life_event_versions (event_id, version_no, kind, event_type, anchor, start_on, start_precision, title, age_min, age_max)
  values ('20000000-0000-0000-0000-0000000008d1', 1, 'past', 'choice', 'date', '1914-01-01', 'year', '허구의 선택', 34, 35.99) returning id)
update public.life_events set published_version_id = (select id from ev), draft_status = 'verified'
where id = '20000000-0000-0000-0000-0000000008d1';

set local role authenticated;
-- ---- 남은 지우거나 복구할 수 없다 --------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}', true);
select throws_ok($$ select public.soft_delete_event('20000000-0000-0000-0000-0000000008a1') $$, 'P0002', null, '남의 사건은 지울 수 없다');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008e1", "role": "authenticated"}', true);
select throws_ok($$ select public.soft_delete_event('20000000-0000-0000-0000-0000000008a1') $$, 'P0002', null, 'editor도 다른 사용자의 self 사건은 지울 수 없다');

-- ---- 주인이 지우고 복구한다 ----------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}', true);
select lives_ok($$ select public.soft_delete_event('20000000-0000-0000-0000-0000000008a1') $$, '주인은 자기 사건을 지울 수 있다');
select is((select (deleted_at is not null) || ':' || (published_version_id is null) from public.life_events
           where id = '20000000-0000-0000-0000-0000000008a1'), 'true:true', '지우면 deleted_at이 생기고 공개 버전이 내려간다');
select is((select count(*)::int from public.person_timeline('10000000-0000-0000-0000-0000000008a1')), 0, '지운 직후 공개에서 사라진다');
select throws_ok($$ select public.soft_delete_event('20000000-0000-0000-0000-0000000008a1') $$, '55000', null, '이미 지운 것은 다시 지울 수 없다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}', true);
select throws_ok($$ select public.restore_event('20000000-0000-0000-0000-0000000008a1') $$, 'P0002', null, '남의 사건은 복구할 수 없다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}', true);
select lives_ok($$ select public.restore_event('20000000-0000-0000-0000-0000000008a1') $$, '주인은 30일 안에 복구할 수 있다');
select is((select title from public.person_timeline('10000000-0000-0000-0000-0000000008a1')), '#치열했던',
          'self 사건을 복구하면 새 공개 버전으로 다시 공개된다');
select throws_ok($$ select public.restore_event('20000000-0000-0000-0000-0000000008a1') $$, '55000', null, '지우지 않은 것은 복구할 수 없다');

-- 30일이 지나면 복구할 수 없다
select public.soft_delete_event('20000000-0000-0000-0000-0000000008a2');
reset role;
update public.life_events set deleted_at = now() - interval '31 days' where id = '20000000-0000-0000-0000-0000000008a2';
set local role authenticated;
select throws_ok($$ select public.restore_event('20000000-0000-0000-0000-0000000008a2') $$, '55000', null, '30일이 지나면 복구할 수 없다');

-- ---- 공개 인물 사건: editor가 지우고 복구하면 다시 검토 ---------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000008e1", "role": "authenticated"}', true);
select lives_ok($$ select public.soft_delete_event('20000000-0000-0000-0000-0000000008d1') $$, 'editor는 공개 인물 사건을 지울 수 있다');
select lives_ok($$ select public.restore_event('20000000-0000-0000-0000-0000000008d1') $$, 'editor는 공개 인물 사건을 복구할 수 있다');
select is((select draft_status || ':' || (published_version_id is null) from public.life_events
           where id = '20000000-0000-0000-0000-0000000008d1'), 'in_review:true', '복구한 공개 인물 사건은 다시 승인을 받아야 공개된다');

reset role;
select is((select array_agg(action order by id) from public.audit_log where target_id = '20000000-0000-0000-0000-0000000008a1'),
          array['soft_delete_event', 'restore_event'], '지우기와 복구가 감사 기록에 남는다');
select is((select count(*)::int from public.life_events where id = '20000000-0000-0000-0000-0000000008a2'), 1,
          '30일 지난 행도 물리 삭제는 예약 작업(3-8)이 한다');
select is((select actor_profile_id from public.audit_log where target_id = '20000000-0000-0000-0000-0000000008d1' and action = 'restore_event'),
          '00000000-0000-0000-0000-0000000008e1'::uuid, '감사 기록의 행위자는 로그인한 사용자');

select * from finish();
rollback;
