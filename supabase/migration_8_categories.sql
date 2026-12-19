-- 지출 종류 고정 8종 확장 마이그레이션 (적용 + 롤백)
-- 실제 적용 파일: supabase/migrations/20261219_8_categories_apply.sql
-- 롤백 파일:      supabase/migrations/20261219_8_categories_rollback.sql
--
-- 이 파일의 아래 [적용] 블록은 그대로 실행할 수 있다.
-- [롤백] 블록은 실행되지 않도록 주석으로 두었으니 되돌릴 때만 migrations 의 롤백 파일을 실행하라.

-- ============================================================
-- [적용]
-- ============================================================
begin;

alter table public.expenses drop constraint if exists expenses_category_check;

update public.expenses set category = 'food' where category = 'meal';
update public.expenses set category = 'transport' where category in ('fuel', 'parking');
update public.expenses
   set category = 'other'
 where category not in ('food', 'snack', 'transport', 'living', 'health', 'housing', 'supplies', 'other');

alter table public.expenses alter column category set default 'other';

alter table public.expenses
  add constraint expenses_category_check
  check (category in ('food', 'snack', 'transport', 'living', 'health', 'housing', 'supplies', 'other'));

commit;

-- ============================================================
-- [롤백] (손실 가능: transport→fuel, living/health/housing/supplies→other)
-- ============================================================
/*
begin;

alter table public.expenses drop constraint if exists expenses_category_check;

update public.expenses set category = 'meal' where category = 'food';
update public.expenses set category = 'fuel' where category = 'transport';
update public.expenses
   set category = 'other'
 where category in ('living', 'health', 'housing', 'supplies');

alter table public.expenses alter column category set default 'other';

alter table public.expenses
  add constraint expenses_category_check
  check (category in ('meal', 'snack', 'fuel', 'parking', 'other'));

commit;
*/
