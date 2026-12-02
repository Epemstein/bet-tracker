-- Bet Tracker setup: paste into Supabase > SQL Editor > New query > Run.
-- Safe to run more than once.

-- 1) Extra details on each bet
alter table public.bets add column if not exists account     text;         -- book login, e.g. PR1515107
alter table public.bets add column if not exists book_bet_id text;         -- the book's own bet number, e.g. 401089983
alter table public.bets add column if not exists game        text;         -- "Denver Broncos @ Pittsburgh Steelers"
alter table public.bets add column if not exists payout      numeric;      -- total returned when settled (stake + winnings, 0 if lost)
alter table public.bets add column if not exists settled_at  timestamptz;
alter table public.bets add column if not exists source      text;         -- 'extension' or 'book-sync'

-- one row per real bet on a book
create unique index if not exists bets_book_bet_id_uniq on public.bets (book, book_bet_id) where book_bet_id is not null;
create index if not exists bets_status_idx on public.bets (status);
create index if not exists bets_book_idx on public.bets (book);

-- 2) Who can sign in to the tracker, and as what
create table if not exists public.tracker_users (
  email text primary key,
  name  text not null,                       -- must match the partner name used below
  role  text not null check (role in ('owner', 'partner'))
);

-- 3) Who owns what share of each book account
create table if not exists public.account_partners (
  book    text not null,                     -- exactly as in bets.book, e.g. 'Playsports (Malec)'
  partner text not null,                     -- a tracker_users.name, e.g. 'Ezra'
  pct     numeric not null check (pct > 0 and pct <= 100),
  primary key (book, partner)
);

-- 4) Money that changed hands between you and a partner (to settle up)
create table if not exists public.partner_settlements (
  id         bigint generated always as identity primary key,
  partner    text not null,
  amount     numeric not null,               -- + you paid the partner, - the partner paid you
  note       text,
  settled_on date not null default current_date,
  created_at timestamptz not null default now()
);

-- 5) Permissions: nobody without a login sees bets; partners only see their own books; only the owner changes things
create or replace function public.tracker_is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tracker_users where lower(email) = lower(auth.jwt() ->> 'email') and role = 'owner');
$$;
create or replace function public.tracker_my_name() returns text
language sql stable security definer set search_path = public as $$
  select name from tracker_users where lower(email) = lower(auth.jwt() ->> 'email');
$$;
-- (security definer avoids policies looking themselves up in a loop)
create or replace function public.tracker_can_see_book(b text) returns boolean
language sql stable security definer set search_path = public as $$
  select tracker_is_owner() or exists (select 1 from account_partners where book = b and partner = tracker_my_name());
$$;

alter table public.bets                enable row level security;
alter table public.tracker_users       enable row level security;
alter table public.account_partners    enable row level security;
alter table public.partner_settlements enable row level security;

-- remove the old "anyone with the public key" rules on bets (they'd override the lock)
drop policy if exists "Allow anon select" on public.bets;
drop policy if exists "Allow anon insert" on public.bets;
drop policy if exists "Allow anon update" on public.bets;
drop policy if exists "Allow anon delete" on public.bets;
drop policy if exists bets_read  on public.bets;
drop policy if exists bets_write on public.bets;
create policy bets_read on public.bets for select to authenticated using (tracker_can_see_book(book));
create policy bets_write on public.bets for all to authenticated using (tracker_is_owner()) with check (tracker_is_owner());

drop policy if exists tu_read  on public.tracker_users;
drop policy if exists tu_write on public.tracker_users;
create policy tu_read  on public.tracker_users for select to authenticated using (tracker_is_owner() or lower(email) = lower(auth.jwt() ->> 'email'));
create policy tu_write on public.tracker_users for all to authenticated using (tracker_is_owner()) with check (tracker_is_owner());

drop policy if exists ap_read  on public.account_partners;
drop policy if exists ap_write on public.account_partners;
create policy ap_read  on public.account_partners for select to authenticated using (tracker_can_see_book(book));
create policy ap_write on public.account_partners for all to authenticated using (tracker_is_owner()) with check (tracker_is_owner());

drop policy if exists ps_read  on public.partner_settlements;
drop policy if exists ps_write on public.partner_settlements;
create policy ps_read  on public.partner_settlements for select to authenticated using (tracker_is_owner() or partner = tracker_my_name());
create policy ps_write on public.partner_settlements for all to authenticated using (tracker_is_owner()) with check (tracker_is_owner());

-- 6) You, as owner. CHANGE the email to the one you'll sign in with.
insert into public.tracker_users (email, name, role) values ('YOUR_EMAIL_HERE', 'Ezra', 'owner')
on conflict (email) do update set role = 'owner', name = excluded.name;

-- 7) No sign-in (your choice): the extension and dashboard use the public key for everything.
alter table public.bets                disable row level security;
alter table public.account_partners    disable row level security;
alter table public.partner_settlements disable row level security;
alter table public.tracker_users       disable row level security;
