-- VIP 조회를 JWT 의 email 클레임 대신 auth.uid() → auth.users.email 로 확인하도록 보완한다.
--
-- 배경(2026-12-19 장대겸님 계정에서 발생한 버그)
--   - 앱은 익명 로그인으로 시작한 뒤 설정에서 이메일을 연결한다(GoTrue updateUser).
--   - Gotrue 의 updateUser 는 새 JWT(access token)를 발급하지 않고 세션의 user 정보만 바꾼다.
--     세션의 access token 은 토큰이 만료될 때까지 "이메일 클레임이 없는 익명 JWT" 그대로다.
--   - 그래서 `auth.jwt() ->> 'email'` 로 본인 이메일을 비교하던 기존 RLS 정책은
--     이메일 연결 직후 VIP 행을 0건으로 돌려줬다(앱 재시작·새 로그인 전까지 최대 1시간 VIP 미적용).
--   - 서버가 auth.uid() 로 auth.users 의 이메일을 직접 확인하면 토큰의 email 클레임 상태와
--     무관하게, 그리고 이메일을 바꿔도 정확히 매칭된다.
--   - 두 함수 모두 "요청한 본인"의 이메일/여부만 돌려주므로 다른 사용자의 정보는 노출되지 않는다.
begin;

-- 요청한 사용자(auth.uid())의 소문자 이메일. 이메일이 없거나 미확인이면 null.
create or replace function public.current_vip_email()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select lower(u.email)
  from auth.users u
  where u.id = auth.uid()
    and u.email_confirmed_at is not null
  limit 1;
$$;

revoke all on function public.current_vip_email() from public;
grant execute on function public.current_vip_email() to authenticated, service_role;

-- vip_users SELECT 정책: JWT email 클레임 대신 auth.uid() 기반 함수로 본인 행 1건만 허용.
drop policy if exists vip_users_select_self on public.vip_users;
create policy vip_users_select_self on public.vip_users
  for select
  to authenticated
  using (lower(email) = lower(coalesce(public.current_vip_email(), '')));

-- 본인 VIP 여부(boolean) RPC. 앱은 vip_users 행을 직접 읽지 않고 이 불리언만 받는다.
create or replace function public.is_vip_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.vip_users v
    join auth.users u
      on lower(u.email) = lower(v.email)
    where u.id = auth.uid()
      and u.email_confirmed_at is not null
  );
$$;

revoke all on function public.is_vip_user() from public;
grant execute on function public.is_vip_user() to authenticated, service_role;

commit;
