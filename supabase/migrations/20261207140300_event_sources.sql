-- B2-1 (4/4) 공개 사건의 출처. docs/DATABASE.md 4.4·7.3절, ADR-014.
-- 원본 테이블(claims, source_documents, extraction_runs)은 클라이언트가 읽을 수 없고, 출처는 이 함수로만 나간다.
-- - 사건이 공개 조건 6개(private.is_public_event)를 만족할 때만 결과가 있다.
-- - 공개 버전을 승인할 때 고정한 claim(life_event_versions.claim_ids)만 쓴다. 작업본의 새 claim은 다시 승인해야 나온다.
-- - 승인 뒤 틀린 것으로 판정된 claim(status = 'rejected')은 바로 빠진다.
-- - 신뢰도, 모델, 프롬프트, 원문 위치, 추출 방식, 검토 정보는 내보내지 않는다.

create function public.event_sources(p_event uuid)
returns table (
  source_type  text,
  title        text,
  author       text,
  url          text,
  published_on date,
  excerpt      text
)
language sql stable security definer set search_path = '' as $$
  select d.source_type, d.title, d.author, d.url, d.published_on, c.excerpt
  from public.life_events e
  join public.life_event_versions v on v.id = e.published_version_id
  join public.claims c on c.id = any (v.claim_ids)
  join public.source_documents d on d.id = c.source_document_id
  where e.id = p_event
    and private.is_public_event(e.id)
    and c.status <> 'rejected'
  order by array_position(v.claim_ids, c.id);
$$;
revoke all on function public.event_sources(uuid) from public;
grant execute on function public.event_sources(uuid) to anon, authenticated;
