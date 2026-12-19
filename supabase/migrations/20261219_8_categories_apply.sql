-- 적용: 지출 종류를 고정 8종(food/snack/transport/living/health/housing/supplies/other)으로 확장한다.
--
-- 주의: 기존 expenses_category_check(meal/snack/fuel/parking/other)를 그대로 둔 채
--       UPDATE하면 실패하므로 반드시 한 트랜잭션 안에서
--       ① 기존 체크 제약 DROP → ② 값 이관 UPDATE → ③ 새 8키 체크 제약 ADD 순서로 실행한다.
--
-- 이관 규칙: meal → food, fuel / parking → transport, 그 밖의 알 수 없는 값 → other
begin;

-- ① 기존 체크 제약 제거
alter table public.expenses drop constraint if exists expenses_category_check;

-- ② 기존 값 이관
update public.expenses set category = 'food' where category = 'meal';
update public.expenses set category = 'transport' where category in ('fuel', 'parking');
update public.expenses
   set category = 'other'
 where category not in ('food', 'snack', 'transport', 'living', 'health', 'housing', 'supplies', 'other');

alter table public.expenses alter column category set default 'other';

-- ③ 새 8키 체크 제약 추가
alter table public.expenses
  add constraint expenses_category_check
  check (category in ('food', 'snack', 'transport', 'living', 'health', 'housing', 'supplies', 'other'));

commit;

-- 검증용 조회(필요할 때 수동 실행):
--   select conname, pg_get_constraintdef(oid) from pg_constraint
--    where conrelid = 'public.expenses'::regclass and conname = 'expenses_category_check';
--   select category, count(*) from public.expenses group by category order by category;
