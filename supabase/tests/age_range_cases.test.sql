-- 자동 생성 파일. 직접 고치지 않는다.
-- 원본: src/domain/time/ageRange.cases.json, 생성: node scripts/gen-age-range-sql.mjs
-- private.compute_age_range가 src/domain/time/ageRange.ts와 같은 결과를 내는지 검사한다 (ADR-005).
begin;
select plan(13);

select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('age', 34.2::numeric, null::numeric, null::date, null, null::date, null, null::date, null) r),
  array[34.2, 34.2]::numeric[],
  '나이 기준, 한 시점'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('age', 20::numeric, 24::numeric, null::date, null, null::date, null, null::date, null) r),
  array[20, 24]::numeric[],
  '나이 기준, 기간'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('age', 30::numeric, 20::numeric, null::date, null, null::date, null, null::date, null) r),
  array[null, null]::numeric[],
  '나이 기준, 끝이 시작보다 앞섬'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '2025-03-15'::date, 'day', null::date, null, '1990-03-15'::date, 'day') r),
  array[35, 35]::numeric[],
  '날짜 기준, 일 정확도'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1914-01-01'::date, 'year', null::date, null, '1879-01-01'::date, 'year') r),
  array[34, 35.99]::numeric[],
  '연도만 아는 출생과 사건 (1879년생, 1914년 사건 → 약 35세)'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1905-06-01'::date, 'month', null::date, null, '1879-03-14'::date, 'day') r),
  array[26.21, 26.29]::numeric[],
  '월 정확도 사건'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1914-01-01'::date, 'year', null::date, null, '1870-01-01'::date, 'decade') r),
  array[34, 44.99]::numeric[],
  '10년 정확도 출생 (1870년대생)'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1896-01-01'::date, 'year', '1900-01-01'::date, 'year', '1879-03-14'::date, 'day') r),
  array[16.8, 21.8]::numeric[],
  '날짜 기준 기간 사건 (1896~1900년)'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1879-01-01'::date, 'year', null::date, null, '1879-01-01'::date, 'year') r),
  array[0, 1]::numeric[],
  '출생 연도와 같은 해 사건은 최소 0'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '2024-02-29'::date, 'day', null::date, null, '2000-02-29'::date, 'day') r),
  array[24, 24]::numeric[],
  '윤일 출생'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1914-01-01'::date, 'year', null::date, null, null::date, null) r),
  array[null, null]::numeric[],
  '날짜 기준인데 생년월일 없음'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1900-01-01'::date, 'year', '1896-01-01'::date, 'year', '1879-03-14'::date, 'day') r),
  array[null, null]::numeric[],
  '끝이 시작보다 앞섬'
);
select is(
  (select array[r.age_min, r.age_max] from private.compute_age_range('date', null::numeric, null::numeric, '1800-01-01'::date, 'year', null::date, null, '1879-03-14'::date, 'day') r),
  array[null, null]::numeric[],
  '출생보다 확실히 앞선 사건'
);

select * from finish();
rollback;
