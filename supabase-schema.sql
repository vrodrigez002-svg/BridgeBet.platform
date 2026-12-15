-- BridgeBet.Platform — Supabase schema + Row Level Security
-- Run this in: Supabase Dashboard > SQL Editor > New query > Run
-- Replaces the old firestore.rules file

-- ========== TABLES ==========

create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'admin',
  created_at timestamptz not null default now()
);

create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  phone text,
  name text,
  country text,
  currency text default 'KES',
  balance numeric not null default 0,
  status text not null default 'active', -- active | suspended
  bonus_used boolean default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  type text not null,          -- deposit | withdraw | bet | win | bonus | crash | etc
  amount numeric not null,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.payments (
  id text primary key,         -- external_reference from PayHero
  user_id uuid references public.users(id),
  phone text,
  amount numeric not null,
  currency text default 'KES',
  status text not null default 'pending', -- pending | success | failed
  raw jsonb,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create table if not exists public.withdrawals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id),
  phone text,
  amount numeric not null,
  currency text default 'KES',
  status text not null default 'pending', -- pending | tax_pending | paid_out | failed
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.bets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id),
  stake numeric not null,
  odds numeric,
  pot numeric,
  status text not null default 'open', -- open | won | lost | void
  legs jsonb,
  created_at timestamptz not null default now(),
  settled_at timestamptz
);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  sport text default 'Football',
  league text,
  home text not null,
  away text not null,
  start_time timestamptz,
  status text not null default 'open', -- open | live | finished
  result text,                         -- 1 | X | 2
  markets jsonb,
  created_by uuid,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);

create table if not exists public.jackpots (
  id text primary key,                 -- use 'current' for the active one
  prize numeric not null default 300000,
  entry_fee numeric not null default 50,
  fixtures jsonb not null default '[]',
  results jsonb,
  status text not null default 'open', -- open | results_published
  published_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.jackpot_entries (
  id uuid primary key default gen_random_uuid(),
  jackpot_id text references public.jackpots(id),
  user_id uuid references public.users(id),
  picks jsonb not null,
  status text not null default 'pending', -- pending | won | lost
  created_at timestamptz not null default now()
);

create table if not exists public.site_config (
  id text primary key,                 -- use 'settings'
  bonus_pct numeric default 50,
  tax_pct numeric default 15,
  min_stake numeric default 10,
  announcement text,
  maintenance boolean default false,
  updated_at timestamptz not null default now()
);

-- ========== HELPERS ==========

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admins a where a.user_id = auth.uid()
  );
$$;

-- ========== ROW LEVEL SECURITY ==========

alter table public.admins enable row level security;
alter table public.users enable row level security;
alter table public.transactions enable row level security;
alter table public.payments enable row level security;
alter table public.withdrawals enable row level security;
alter table public.bets enable row level security;
alter table public.matches enable row level security;
alter table public.jackpots enable row level security;
alter table public.jackpot_entries enable row level security;
alter table public.site_config enable row level security;

-- admins: only the owner can read their row; nobody writes from the client
drop policy if exists admins_read_own on public.admins;
create policy admins_read_own on public.admins
  for select using (user_id = auth.uid());

-- users: owner or admin can read; admin may only change status
drop policy if exists users_read on public.users;
create policy users_read on public.users
  for select using (id = auth.uid() or public.is_admin());

drop policy if exists users_admin_status on public.users;
create policy users_admin_status on public.users
  for update using (public.is_admin())
  with check (public.is_admin());

-- transactions / payments / withdrawals / bets: read for owner or admin; no client writes
drop policy if exists tx_read on public.transactions;
create policy tx_read on public.transactions
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists pay_read on public.payments;
create policy pay_read on public.payments
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists wd_read on public.withdrawals;
create policy wd_read on public.withdrawals
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists bets_read on public.bets;
create policy bets_read on public.bets
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists jpe_read on public.jackpot_entries;
create policy jpe_read on public.jackpot_entries
  for select using (user_id = auth.uid() or public.is_admin());

-- site_config: everyone can read; only admins write
drop policy if exists sc_read on public.site_config;
create policy sc_read on public.site_config for select using (true);
drop policy if exists sc_admin on public.site_config;
create policy sc_admin on public.site_config
  for all using (public.is_admin()) with check (public.is_admin());

-- matches: public read; admin write
drop policy if exists matches_read on public.matches;
create policy matches_read on public.matches for select using (true);
drop policy if exists matches_admin on public.matches;
create policy matches_admin on public.matches
  for all using (public.is_admin()) with check (public.is_admin());

-- jackpots: public read; admin write
drop policy if exists jp_read on public.jackpots;
create policy jp_read on public.jackpots for select using (true);
drop policy if exists jp_admin on public.jackpots;
create policy jp_admin on public.jackpots
  for all using (public.is_admin()) with check (public.is_admin());

-- ========== NOTES ==========
-- Money (balance, payments, bets) must be changed only by your Node.js server
-- using the Supabase service_role key — never from the browser.
-- After creating your admin Auth user, insert into admins:
--   insert into public.admins (user_id, role) values ('YOUR-AUTH-USER-UUID', 'admin');
