-- 클라이언트 직접 접근: 본인 행만, 바꿔도 되는 열만. docs/DATABASE.md 7.2·7.6절, ADR-010.
-- 남의 행은 공개 행이라도 직접 읽을 수 없고, 서비스 역할(editor·reviewer·admin)도 다른 사용자의 self를 볼 수 없다.
begin;
select plan(45);

-- a: self 주인, b: 다른 사용자(self 공개), s: editor+reviewer+admin
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000005a1', 'a@example.test'),
  ('00000000-0000-0000-0000-0000000005b1', 'b@example.test'),
  ('00000000-0000-0000-0000-0000000005c1', 's@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-0000000005c1', 'editor'),
  ('00000000-0000-0000-0000-0000000005c1', 'reviewer'),
  ('00000000-0000-0000-0000-0000000005c1', 'admin');

insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision) values
  ('10000000-0000-0000-0000-0000000005a1', 'self', '00000000-0000-0000-0000-0000000005a1', '1990-03-15', 'day'),
  ('10000000-0000-0000-0000-0000000005b1', 'self', '00000000-0000-0000-0000-0000000005b1', '1985-01-01', 'year');
update public.people set visibility = 'public' where id = '10000000-0000-0000-0000-0000000005b1';
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title, visibility)
values ('20000000-0000-0000-0000-0000000005b1', '10000000-0000-0000-0000-0000000005b1',
        'past', 'memory', 'age', 20, '#공개된', 'public');
-- 크리에이터 Person: 소유자가 있지만 공개 인물이라 검토를 받는다
insert into public.people (id, kind, owner_profile_id, display_name)
values ('10000000-0000-0000-0000-0000000005d1', 'creator', '00000000-0000-0000-0000-0000000005a1', '허구 크리에이터');

-- ---- a로 로그인 -------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005a1", "role": "authenticated"}', true);
set local role authenticated;

select lives_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-0000000005a1', 'past', 'memory', 'age', 20, '#치열했던') $$,
  '본인 self에 사건을 넣을 수 있다 (id는 DB가 만든다)');
select set_config('t.ev', (select id::text from public.life_events where title = '#치열했던'), true);
select is((select draft_status || ':' || (published_version_id is not null)::text || ':' || author_profile_id::text
           from public.life_events where id = current_setting('t.ev')::uuid),
          'verified:true:00000000-0000-0000-0000-0000000005a1', 'self 사건은 verified, 공개 버전, 작성자 = 본인');
select lives_ok(
  $$ update public.life_events set title = '#평온했던', sensitive = true where id = current_setting('t.ev')::uuid $$,
  '본인 사건을 고칠 수 있다');
select is((select title from public.life_events where id = current_setting('t.ev')::uuid),
          '#평온했던', '고친 내용이 저장된다');
select lives_ok(
  $$ update public.people set display_name = '나', birth_on = '1990-03-16' where id = '10000000-0000-0000-0000-0000000005a1' $$,
  '본인 Person의 이름·생년월일을 고칠 수 있다');
select lives_ok(
  $$ update public.profiles set display_name = '나', show_birth_year = true where id = '00000000-0000-0000-0000-0000000005a1' $$,
  '본인 profiles를 고칠 수 있다');

-- 남의 행: 공개 self라도 직접 읽을 수 없다
select is((select count(*)::int from public.people), 2, 'people: 본인 self와 본인 크리에이터 Person만 보인다');
select is((select count(*)::int from public.life_events where person_id = '10000000-0000-0000-0000-0000000005b1'),
          0, '다른 사용자의 공개 사건도 직접 읽을 수 없다');
select is((select count(*)::int from public.profiles), 1, 'profiles: 본인 행만');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-0000000005b1', 'past', 'memory', 'age', 20, '남의 것') $$,
  '42501', null, '다른 사용자의 self에 사건을 넣을 수 없다');
update public.life_events set title = '바꿈' where id = '20000000-0000-0000-0000-0000000005b1';
update public.profiles set display_name = '바꿈' where id = '00000000-0000-0000-0000-0000000005b1';

-- 크리에이터 Person의 소유자가 넣은 사건은 검토를 받는다
insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
values ('10000000-0000-0000-0000-0000000005d1', 'past', 'choice', 'age', 20, '허구의 선택');
select is((select draft_status || ':' || (published_version_id is null)::text
           from public.life_events where title = '허구의 선택'),
          'in_review:true', '크리에이터 Person 사건은 in_review, 공개 버전 없음');

-- 특권 열은 바꿀 수 없다 (열 권한)
select throws_ok(format('update public.people set %I = %I where id = %L', c, c, '10000000-0000-0000-0000-0000000005a1'),
                 '42501', null, format('people.%s는 바꿀 수 없다', c))
from unnest(array['kind', 'owner_profile_id', 'slug', 'death_on', 'draft_status', 'published_version_id',
                  'last_editor_profile_id', 'deleted_at']) c;
select throws_ok(format('update public.life_events set %I = %I where id = %L', c, c, current_setting('t.ev')),
                 '42501', null, format('life_events.%s는 바꿀 수 없다', c))
from unnest(array['person_id', 'author_profile_id', 'last_editor_profile_id', 'draft_status',
                  'published_version_id', 'age_min', 'age_max', 'deleted_at']) c;
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title, draft_status)
     values ('10000000-0000-0000-0000-0000000005a1', 'past', 'memory', 'age', 20, 'x', 'verified') $$,
  '42501', null, 'insert에서도 draft_status를 지정할 수 없다');
select throws_ok(
  $$ insert into public.people (kind, owner_profile_id) values ('self', '00000000-0000-0000-0000-0000000005a1') $$,
  '42501', null, 'people은 직접 만들 수 없다 (함수로만)');

-- 직접 DELETE 불가, 버전·역할·감사 테이블 읽기 불가
select throws_ok($$ delete from public.life_events $$,
                 '42501', null, 'life_events를 직접 지울 수 없다');
select throws_ok($$ delete from public.people $$, '42501', null, 'people을 직접 지울 수 없다');
select throws_ok($$ delete from public.profiles $$, '42501', null, 'profiles를 직접 지울 수 없다');
select throws_ok(format('select * from public.%I', t), '42501', null, format('%s를 읽을 수 없다', t))
from unnest(array['person_versions', 'life_event_versions', 'profile_roles', 'audit_log']) t;

-- ---- s(editor·reviewer·admin)로 로그인: 다른 사용자의 self는 볼 수도 고칠 수도 없다 -----------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005c1", "role": "authenticated"}', true);
select is((select count(*)::int from public.people where kind = 'self'), 0, '서비스 역할도 다른 사용자의 self를 볼 수 없다');
select is((select count(*)::int from public.life_events where person_id = '10000000-0000-0000-0000-0000000005a1'),
          0, '서비스 역할도 다른 사용자의 self 사건을 볼 수 없다');
select is((select count(*)::int from public.people where id = '10000000-0000-0000-0000-0000000005d1'),
          1, 'editor는 공개 인물(크리에이터)을 볼 수 있다');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-0000000005a1', 'past', 'memory', 'age', 20, '남의 것') $$,
  '42501', null, '서비스 역할도 다른 사용자의 self에 사건을 넣을 수 없다');
update public.people set display_name = '바꿈' where id = '10000000-0000-0000-0000-0000000005a1';

-- ---- anon ------------------------------------------------------------------
set local role anon;
select throws_ok($$ select * from public.people $$, '42501', null, 'anon은 people을 직접 읽을 수 없다');

reset role;
select is((select title from public.life_events where id = '20000000-0000-0000-0000-0000000005b1'),
          '#공개된', '남의 사건 update는 아무 행도 바꾸지 못했다');
select is((select coalesce(display_name, 'null') from public.profiles where id = '00000000-0000-0000-0000-0000000005b1'),
          'null', '남의 profiles update는 아무 행도 바꾸지 못했다');
select is((select display_name from public.people where id = '10000000-0000-0000-0000-0000000005a1'),
          '나', '서비스 역할의 다른 사용자 self update는 아무 행도 바꾸지 못했다');
select is((select last_editor_profile_id from public.life_events where id = current_setting('t.ev')::uuid),
          '00000000-0000-0000-0000-0000000005a1'::uuid, '사건을 고친 사람이 마지막 편집자로 남는다');

select * from finish();
rollback;
