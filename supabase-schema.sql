-- ============================================================
-- BridgeBet Platform - Supabase Schema
-- Run this entire file in: Supabase → SQL Editor → New query → Run
-- ============================================================

-- Extensions
create extension if not exists "pgcrypto";

-- ============================================================
-- 1. TABLES
-- ============================================================

-- Admins (who can access admin dashboard)
create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'admin' check (role in ('admin', 'superadmin')),
  created_at timestamptz not null default now()
);

-- Players
create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  phone text unique,
  full_name text,
  country text default 'KE',
  currency text default 'KES',
  balance numeric(18,2) not null default 0 check (balance >= 0),
  bonus_balance numeric(18,2) not null default 0 check (bonus_balance >= 0),
  status text not null default 'active' check (status in ('active', 'suspended', 'closed')),
  has_received_bonus boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Money movement history
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  type text not null check (type in (
    'deposit', 'withdraw', 'bet', 'win', 'cashout',
    'bonus', 'adjustment', 'jackpot_entry', 'jackpot_win', 'refund'
  )),
  amount numeric(18,2) not null,
  balance_after numeric(18,2),
  note text,
  reference text,
  created_at timestamptz not null default now()
);

-- M-Pesa / PayHero deposits
create table if not exists public.payments (
  id text primary key,                     -- external_reference from PayHero
  user_id uuid not null references public.users(id) on delete cascade,
  phone text,
  amount numeric(18,2) not null check (amount > 0),
  currency text default 'KES',
  status text not null default 'pending'
    check (status in ('pending', 'success', 'failed', 'cancelled')),
  raw jsonb,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

-- Withdrawal requests
create table if not exists public.withdrawals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  phone text not null,
  amount numeric(18,2) not null check (amount > 0),
  currency text default 'KES',
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'paid', 'failed')),
  admin_note text,
  created_at timestamptz not null default now(),
  processed_at timestamptz
);

-- Sports / casino / aviator bets
create table if not exists public.bets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  bet_type text not null default 'sports'
    check (bet_type in ('sports', 'aviator', 'slots', 'virtual', 'jackpot', 'other')),
  stake numeric(18,2) not null check (stake > 0),
  odds numeric(12,4),
  potential_win numeric(18,2),
  status text not null default 'open'
    check (status in ('open', 'won', 'lost', 'cashed_out', 'cancelled', 'void')),
  selections jsonb,                        -- betslip details
  result_note text,
  created_at timestamptz not null default now(),
  settled_at timestamptz
);

-- Matches posted by admin
create table if not exists public.matches (
  id bigserial primary key,
  sport text not null default 'football',
  league text,
  home_team text not null,
  away_team text not null,
  start_time timestamptz,
  status text not null default 'open'
    check (status in ('open', 'live', 'closed', 'settled', 'cancelled')),
  odds jsonb not null default '{}',        -- {"1": 2.10, "X": 3.20, "2": 3.40, ...}
  result text,                             -- "1", "X", "2", etc.
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Current jackpot
create table if not exists public.jackpots (
  id text primary key default 'current',
  prize numeric(18,2) not null default 300000,
  entry_fee numeric(18,2) not null default 50,
  fixtures jsonb not null default '[]',    -- array of matches to predict
  status text not null default 'open'
    check (status in ('open', 'closed', 'settled')),
  results jsonb,                           -- correct scores / outcomes
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Player jackpot tickets
create table if not exists public.jackpot_entries (
  id uuid primary key default gen_random_uuid(),
  jackpot_id text not null references public.jackpots(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  predictions jsonb not null,              -- player's picks
  amount numeric(18,2) not null,
  status text not null default 'pending'
    check (status in ('pending', 'won', 'lost')),
  created_at timestamptz not null default now()
);

-- Site-wide settings
create table if not exists public.site_config (
  id text primary key default 'settings',
  bonus_percent numeric(5,2) default 50,
  bonus_min_deposit numeric(18,2) default 500,
  withdraw_tax_percent numeric(5,2) default 0,
  min_bet numeric(18,2) default 10,
  min_deposit numeric(18,2) default 50,
  maintenance_mode boolean default false,
  announcement text,
  updated_at timestamptz not null default now()
);

-- ============================================================
-- 2. INDEXES
-- ============================================================
create index if not exists idx_users_phone on public.users (phone);
create index if not exists idx_transactions_user on public.transactions (user_id, created_at desc);
create index if not exists idx_payments_user on public.payments (user_id, created_at desc);
create index if not exists idx_payments_status on public.payments (status);
create index if not exists idx_withdrawals_user on public.withdrawals (user_id, created_at desc);
create index if not exists idx_bets_user on public.bets (user_id, created_at desc);
create index if not exists idx_bets_status on public.bets (status);
create index if not exists idx_matches_status on public.matches (status, start_time);
create index if not exists idx_jackpot_entries_user on public.jackpot_entries (user_id);

-- ============================================================
-- 3. UPDATED_AT TRIGGER
-- ============================================================
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_users_updated on public.users;
create trigger trg_users_updated
  before update on public.users
  for each row execute function public.set_updated_at();

drop trigger if exists trg_matches_updated on public.matches;
create trigger trg_matches_updated
  before update on public.matches
  for each row execute function public.set_updated_at();

drop trigger if exists trg_jackpots_updated on public.jackpots;
create trigger trg_jackpots_updated
  before update on public.jackpots
  for each row execute function public.set_updated_at();

-- ============================================================
-- 4. ROW LEVEL SECURITY (RLS)
-- ============================================================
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

-- Helper: is the current user an admin?
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admins where user_id = auth.uid()
  );
$$;

-- -------------------- admins --------------------
drop policy if exists "admins_select_own_or_admin" on public.admins;
create policy "admins_select_own_or_admin" on public.admins
  for select using (user_id = auth.uid() or public.is_admin());

-- -------------------- users --------------------
drop policy if exists "users_select_own_or_admin" on public.users;
create policy "users_select_own_or_admin" on public.users
  for select using (id = auth.uid() or public.is_admin());

drop policy if exists "users_update_own_profile" on public.users;
create policy "users_update_own_profile" on public.users
  for update using (id = auth.uid())
  with check (
    id = auth.uid()
    -- players must NOT change balance / bonus / status themselves
    and balance = (select balance from public.users where id = auth.uid())
    and bonus_balance = (select bonus_balance from public.users where id = auth.uid())
    and status = (select status from public.users where id = auth.uid())
  );

drop policy if exists "users_admin_all" on public.users;
create policy "users_admin_all" on public.users
  for all using (public.is_admin());

-- -------------------- transactions --------------------
drop policy if exists "tx_select_own_or_admin" on public.transactions;
create policy "tx_select_own_or_admin" on public.transactions
  for select using (user_id = auth.uid() or public.is_admin());

-- No direct insert/update/delete from browser (only service_role / server)

-- -------------------- payments --------------------
drop policy if exists "pay_select_own_or_admin" on public.payments;
create policy "pay_select_own_or_admin" on public.payments
  for select using (user_id = auth.uid() or public.is_admin());

-- -------------------- withdrawals --------------------
drop policy if exists "wd_select_own_or_admin" on public.withdrawals;
create policy "wd_select_own_or_admin" on public.withdrawals
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists "wd_insert_own" on public.withdrawals;
create policy "wd_insert_own" on public.withdrawals
  for insert with check (user_id = auth.uid());

drop policy if exists "wd_admin_update" on public.withdrawals;
create policy "wd_admin_update" on public.withdrawals
  for update using (public.is_admin());

-- -------------------- bets --------------------
drop policy if exists "bets_select_own_or_admin" on public.bets;
create policy "bets_select_own_or_admin" on public.bets
  for select using (user_id = auth.uid() or public.is_admin());

-- Inserts/updates of bets should go through server in production.
-- Allowing insert for now so you can test; remove later if you want stricter control.
drop policy if exists "bets_insert_own" on public.bets;
create policy "bets_insert_own" on public.bets
  for insert with check (user_id = auth.uid());

drop policy if exists "bets_admin_all" on public.bets;
create policy "bets_admin_all" on public.bets
  for all using (public.is_admin());

-- -------------------- matches --------------------
drop policy if exists "matches_select_all" on public.matches;
create policy "matches_select_all" on public.matches
  for select using (true);

drop policy if exists "matches_admin_all" on public.matches;
create policy "matches_admin_all" on public.matches
  for all using (public.is_admin());

-- -------------------- jackpots --------------------
drop policy if exists "jackpots_select_all" on public.jackpots;
create policy "jackpots_select_all" on public.jackpots
  for select using (true);

drop policy if exists "jackpots_admin_all" on public.jackpots;
create policy "jackpots_admin_all" on public.jackpots
  for all using (public.is_admin());

-- -------------------- jackpot_entries --------------------
drop policy if exists "je_select_own_or_admin" on public.jackpot_entries;
create policy "je_select_own_or_admin" on public.jackpot_entries
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists "je_insert_own" on public.jackpot_entries;
create policy "je_insert_own" on public.jackpot_entries
  for insert with check (user_id = auth.uid());

drop policy if exists "je_admin_all" on public.jackpot_entries;
create policy "je_admin_all" on public.jackpot_entries
  for all using (public.is_admin());

-- -------------------- site_config --------------------
drop policy if exists "config_select_all" on public.site_config;
create policy "config_select_all" on public.site_config
  for select using (true);

drop policy if exists "config_admin_all" on public.site_config;
create policy "config_admin_all" on public.site_config
  for all using (public.is_admin());

-- ============================================================
-- 5. SEED DATA
-- ============================================================

-- Default site settings
insert into public.site_config (id, bonus_percent, bonus_min_deposit, min_bet, min_deposit, announcement)
values (
  'settings',
  50,
  500,
  10,
  50,
  'Welcome to Bridge Bet Platform'
)
on conflict (id) do nothing;

-- Default jackpot (7 matches, KES 300,000)
insert into public.jackpots (id, prize, entry_fee, fixtures, status)
values (
  'current',
  300000,
  50,
  '[
    {"id":1,"home":"Arsenal","away":"Chelsea"},
    {"id":2,"home":"Liverpool","away":"Man City"},
    {"id":3,"home":"Man United","away":"Tottenham"},
    {"id":4,"home":"Barcelona","away":"Real Madrid"},
    {"id":5,"home":"Bayern","away":"Dortmund"},
    {"id":6,"home":"PSG","away":"Marseille"},
    {"id":7,"home":"Inter","away":"Milan"}
  ]'::jsonb,
  'open'
)
on conflict (id) do update set
  prize = excluded.prize,
  entry_fee = excluded.entry_fee,
  fixtures = excluded.fixtures,
  status = 'open';

-- ============================================================
-- DONE
-- ============================================================
-- Next steps:
-- 1. Authentication → Users → Add user (your admin email + password)
-- 2. Copy that user's UUID
-- 3. Run:
--    insert into public.admins (user_id, role)
--    values ('PASTE-ADMIN-UUID-HERE', 'admin');
-- 4. Put your Project URL + anon key into supabase-config.js
-- ============================================================
