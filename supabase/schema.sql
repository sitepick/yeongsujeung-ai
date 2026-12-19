create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.receipts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  image_path text,
  receipt_type text not null default 'paper_or_card',
  ocr_text text,
  ocr_status text not null default 'pending',
  created_at timestamptz not null default now()
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  receipt_id uuid references public.receipts(id) on delete set null,
  expense_type text not null check (expense_type in ('personal','company')),
  used_on date not null,
  amount bigint not null check (amount >= 0),
  merchant_name text,
  -- 품목(선택 입력)이라 비어 있으면 빈 문자열 ''을 저장한다.
  purpose text not null default '',
  place text,
  memo text,
  -- 지출 종류는 고정 8종(food/snack/transport/living/health/housing/supplies/other)만 쓴다.
  category text not null default 'other'
    check (category in ('food','snack','transport','living','health','housing','supplies','other')),
  category_source text not null default 'manual',
  is_confirmed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expense_type = 'company' or (place is null and memo is null))
);

-- 이미 만든 테이블에도 품목 기본값('')을 맞춰 빈 품목을 안전하게 저장할 수 있게 한다.
alter table public.expenses alter column purpose set default '';

create index if not exists expenses_user_date_idx on public.expenses(user_id, used_on desc);
create index if not exists receipts_user_created_idx on public.receipts(user_id, created_at desc);

-- 로그인한 사용자(authenticated)가 앱에서 테이블을 읽고 쓸 수 있도록 권한을 준다.
-- 실제 접근 범위는 아래 행 수준 보안(RLS) 정책으로 사용자 본인 데이터에만 제한된다.
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles, public.receipts, public.expenses to authenticated;

alter table public.profiles enable row level security;
alter table public.receipts enable row level security;
alter table public.expenses enable row level security;

create policy "profile owner access" on public.profiles
for all using (auth.uid() = id) with check (auth.uid() = id);

create policy "receipt owner access" on public.receipts
for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "expense owner access" on public.expenses
for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

insert into storage.buckets (id, name, public)
values ('receipts', 'receipts', false)
on conflict (id) do nothing;

create policy "receipt files owner read" on storage.objects
for select to authenticated
using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "receipt files owner insert" on storage.objects
for insert to authenticated
with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "receipt files owner update" on storage.objects
for update to authenticated
using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "receipt files owner delete" on storage.objects
for delete to authenticated
using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------------------
-- VIP 무료 이용자 목록(지정 이메일) — 광고 제거·AI 정밀 판독 무료
-- 자세한 적용 SQL 은 supabase/migrations/20261219_vip_users.sql 을 쓴다.
-- 이 테이블은 관리자만 쓰고, 로그인한 사용자는 자기 이메일 행 1건만 조회한다.
-- ---------------------------------------------------------------------------
create table if not exists public.vip_users (
  email text primary key,
  note text,
  created_at timestamptz not null default now(),
  check (email <> '' and email = lower(btrim(email)))
);

alter table public.vip_users enable row level security;

-- VIP 조회는 JWT 의 email 클레임이 아니라 auth.uid() → auth.users.email 로 확인한다.
-- (익명 로그인 → 이메일 연결(updateUser) 직후에는 새 JWT 가 발급되지 않아
--  이메일 클레임이 없는 토큰이 남아 있기 때문. 자세한 내용은 20261219_vip_users_auth_uid.sql)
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

drop policy if exists vip_users_select_self on public.vip_users;
create policy vip_users_select_self on public.vip_users
for select to authenticated
using (lower(email) = lower(coalesce(public.current_vip_email(), '')));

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
    join auth.users u on lower(u.email) = lower(v.email)
    where u.id = auth.uid()
      and u.email_confirmed_at is not null
  );
$$;

revoke all on function public.is_vip_user() from public;
grant execute on function public.is_vip_user() to authenticated, service_role;

revoke all on public.vip_users from anon, authenticated;
grant select on public.vip_users to authenticated;
grant all on public.vip_users to service_role;
