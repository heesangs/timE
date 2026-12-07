-- B0-2 (1/6) 기본 권한 정리. docs/DATABASE.md 7.1절, ADR-010.
-- Supabase는 public 스키마에 anon·authenticated 권한을 넓게 준다. 먼저 모두 회수하고,
-- 이후 필요한 권한만 명시적으로 GRANT한다 (B0-3). 새 테이블·함수가 생겨도 자동으로 열리지 않는다.

revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;

alter default privileges in schema public revoke all     on tables    from anon, authenticated;
alter default privileges in schema public revoke all     on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;
-- 함수 EXECUTE의 PUBLIC 기본 권한은 스키마 단위가 아니라 전역 기본값이라 따로 회수한다.
alter default privileges revoke execute on functions from public;

-- 내부 함수·테이블은 API에 노출되지 않는 스키마에 둔다.
create schema private;
revoke all on schema private from public, anon, authenticated;
