-- B2-3 (B 4/4) 추출 상한: 검토를 기다리는 공개 인물 사건이 상한 이상이면 수집 워커가 새 작업본을 넣지 못한다.
-- 만드는 양을 사람의 검토 속도에 맞추기 위해서다. ADR-019(제안). 사람(editor)이 쓰는 것은 막지 않는다.

-- 설정은 한 행. private 스키마라 클라이언트가 볼 수 없다.
create table private.review_settings (
  id             boolean primary key default true check (id),
  extraction_cap int not null default 100 check (extraction_cap between 1 and 10000),
  updated_at     timestamptz not null default now()
);
insert into private.review_settings default values;

-- 검토 대기 중(ai_extracted·in_review)이고 지워지지 않은 공개 인물 사건 수
create function private.extraction_pending()
returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int
  from public.life_events e join public.people p on p.id = e.person_id
  where p.kind <> 'self' and e.deleted_at is null and e.draft_status in ('ai_extracted', 'in_review');
$$;
revoke all on function private.extraction_pending() from public;

create function private.extraction_paused()
returns boolean
language sql stable security definer set search_path = '' as $$
  select private.extraction_pending() >= (select s.extraction_cap from private.review_settings s);
$$;
revoke all on function private.extraction_paused() from public;

-- 워커가 실행 전에 물어본다: 대기 수, 상한, 멈춤 여부
create function public.ingestion_capacity()
returns table (pending int, cap int, paused boolean)
language sql stable security definer set search_path = '' as $$
  select private.extraction_pending(), s.extraction_cap, private.extraction_pending() >= s.extraction_cap
  from private.review_settings s;
$$;
revoke all on function public.ingestion_capacity() from public;
grant execute on function public.ingestion_capacity() to ingestion_writer;

-- 워커가 넣을 때만 검사한다. 호출한 DB 역할은 트리거의 WHEN 조건이 호출한 쪽 권한으로 본다.
-- 함수 본문은 definer라서 워커에게 private 스키마 권한을 주지 않아도 된다.
create function private.ingest_cap_check()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.extraction_paused() then
    raise exception 'extraction paused: review queue is at the cap' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function private.ingest_cap_check() from public;
create trigger people_ingest_cap before insert on public.people
  for each row when (current_user = 'ingestion_writer') execute function private.ingest_cap_check();
create trigger events_ingest_cap before insert on public.life_events
  for each row when (current_user = 'ingestion_writer') execute function private.ingest_cap_check();

-- 상한 바꾸기 (admin)
create function public.admin_set_extraction_cap(p_cap int)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  old int;
begin
  perform private.require_role('admin');
  if p_cap is null or p_cap < 1 or p_cap > 10000 then
    raise exception 'cap must be 1-10000' using errcode = '22023';
  end if;
  select extraction_cap into old from private.review_settings for update;
  update private.review_settings set extraction_cap = p_cap, updated_at = now();
  perform private.audit('admin_set_extraction_cap', 'review_settings', null, jsonb_build_object('old', old, 'new', p_cap));
end;
$$;
revoke all on function public.admin_set_extraction_cap(int) from public;
grant execute on function public.admin_set_extraction_cap(int) to authenticated;
