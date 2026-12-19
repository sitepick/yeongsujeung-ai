-- 롤백: 지출 종류를 예전 5종(meal/snack/fuel/parking/other) 제약으로 되돌린다.
--
-- 주의(손실 가능):
--   - food → meal 로 되돌린다.
--   - transport 는 원래 fuel(주유) / parking(주차) 중 어디였는지 구분할 수 없으므로 fuel 로 되돌린다.
--   - 새로 생긴 living / health / housing / supplies 는 대응하는 옛 키가 없어 other 로 되돌린다.
--   - purpose 에 남아 있는 품목은 그대로 두며, 옛 '[직접분류] ... | ...' 접두어는 복원하지 않는다.
begin;

-- ① 현재 8키 체크 제약 제거
alter table public.expenses drop constraint if exists expenses_category_check;

-- ② 값 되돌리기
update public.expenses set category = 'meal' where category = 'food';
update public.expenses set category = 'fuel' where category = 'transport';
update public.expenses
   set category = 'other'
 where category in ('living', 'health', 'housing', 'supplies');

alter table public.expenses alter column category set default 'other';

-- ③ 옛 5키 체크 제약 추가
alter table public.expenses
  add constraint expenses_category_check
  check (category in ('meal', 'snack', 'fuel', 'parking', 'other'));

commit;
