-- 적용: 지정 이메일 기반 VIP 무료 이용자 목록(광고 제로 + 광고 없이 AI 정밀 판독).
--
-- 보안 원칙
--   - VIP 이메일 목록은 앱 코드에 넣지 않고 이 테이블에만 둔다.
--   - 로그인한 사용자는 "자기 이메일과 일치하는 행 1건"만 조회할 수 있다(RLS SELECT).
--   - INSERT/UPDATE/DELETE 정책은 만들지 않는다 → 클라이언트로는 절대 쓸 수 없고
--     대시보드 SQL Editor / Service Role 만 추가·수정할 수 있다.
--   - 익명 로그인 사용자는 JWT 에 email 클레임이 없어 항상 0건이다.
begin;

create table if not exists public.vip_users (
  email text primary key,
  note text,
  created_at timestamptz not null default now(),
  -- 소문자·공백 제거된 값만 저장한다(대소문자·앞뒤 공백 때문에 매칭이 새지 않게).
  check (email <> '' and email = lower(btrim(email)))
);

comment on table public.vip_users is 'VIP 무료 이용자 이메일 목록(광고 제거·AI 정밀 판독 무료). 관리자 전용 쓰기.';
comment on column public.vip_users.note is '누구인지 메모(선택).';

-- 입력 편의: 대문자나 앞뒤 공백이 들어와도 소문자·trim 으로 정규화해 저장한다.
create or replace function public.vip_users_normalize_email()
returns trigger
language plpgsql
as $$
begin
  new.email := lower(btrim(new.email));
  return new;
end;
$$;

drop trigger if exists vip_users_normalize_email on public.vip_users;
create trigger vip_users_normalize_email
  before insert or update of email on public.vip_users
  for each row execute function public.vip_users_normalize_email();

-- RLS: 본인 이메일 행 1건만 SELECT.
alter table public.vip_users enable row level security;

drop policy if exists vip_users_select_self on public.vip_users;
create policy vip_users_select_self on public.vip_users
  for select
  to authenticated
  using (lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));

-- 익명(anon)·로그인 사용자의 쓰기 권한을 모두 회수하고 SELECT 만 준다.
-- 관리자 쓰기는 postgres(대시보드 SQL Editor)·service_role 만 가능하다.
revoke all on public.vip_users from anon, authenticated;
grant select on public.vip_users to authenticated;
grant all on public.vip_users to service_role;

commit;

-- VIP 추가 예시(대시보드 SQL Editor 에서 관리자가 직접 실행):
--   insert into public.vip_users (email, note) values ('someone@example.com', '지인 무료');
-- VIP 해제 예시:
--   delete from public.vip_users where email = 'someone@example.com';
-- 확인 예시:
--   select email, note, created_at from public.vip_users order by created_at desc;
