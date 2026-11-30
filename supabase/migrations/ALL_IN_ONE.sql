-- ===========================================================================
-- MeridianTrustRegion - combined migration (001 through 037)
-- Generated 2026-11-29T12:43:01Z
-- Run once on a fresh database. 010_bootstrap is NOT idempotent.
-- ===========================================================================

-- ===========================================================================
-- >>> 001_extensions.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 001
-- Enable required extensions

create extension if not exists "pgcrypto";
create extension if not exists "uuid-ossp";
-- ===========================================================================
-- >>> 002_core_schema.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 002
-- Core database schema

-- ---------------------------------------------------------------------------
-- PROFILES
-- ---------------------------------------------------------------------------
create table public.profiles (
    id            uuid primary key references auth.users (id) on delete cascade,
    email         text not null,
    full_name     text not null default '',
    phone         text,
    avatar_url    text,
    date_of_birth date,
    address       text,
    city          text,
    country       text,
    status        text not null default 'active'
                  check (status in ('pending', 'active', 'suspended', 'closed')),
    kyc_status    text not null default 'pending'
                  check (kyc_status in ('pending', 'verified', 'rejected')),
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- CURRENCIES
-- ---------------------------------------------------------------------------
create table public.currencies (
    id          uuid primary key default gen_random_uuid(),
    code        text not null unique,
    name        text not null,
    symbol      text not null default '$',
    is_base     boolean not null default false,
    enabled     boolean not null default true,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- EXCHANGE RATES
-- ---------------------------------------------------------------------------
create table public.exchange_rates (
    id               uuid primary key default gen_random_uuid(),
    base_currency    text not null references public.currencies (code),
    quote_currency   text not null references public.currencies (code),
    rate             numeric(20, 8) not null check (rate > 0),
    fee_percent      numeric(10, 4) not null default 0,
    updated_by       uuid references public.profiles (id),
    updated_at       timestamptz not null default now(),
    unique (base_currency, quote_currency)
);

-- ---------------------------------------------------------------------------
-- ACCOUNTS
-- ---------------------------------------------------------------------------
create table public.accounts (
    id             uuid primary key default gen_random_uuid(),
    user_id        uuid not null references public.profiles (id) on delete cascade,
    account_number text not null unique,
    account_name   text not null,
    account_type   text not null default 'checking'
                   check (account_type in ('checking', 'savings')),
    currency       text not null default 'USD' references public.currencies (code),
    status         text not null default 'active'
                   check (status in ('active', 'inactive', 'suspended', 'closed')),
    created_at     timestamptz not null default now(),
    updated_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- ACCOUNT BALANCES
-- ---------------------------------------------------------------------------
create table public.account_balances (
    id               uuid primary key default gen_random_uuid(),
    account_id       uuid not null references public.accounts (id) on delete cascade,
    available_balance numeric(20, 2) not null default 0 check (available_balance >= 0),
    ledger_balance   numeric(20, 2) not null default 0,
    currency         text not null references public.currencies (code),
    updated_at       timestamptz not null default now(),
    unique (account_id)
);

-- ---------------------------------------------------------------------------
-- TRANSACTIONS
-- ---------------------------------------------------------------------------
create table public.transactions (
    id          uuid primary key default gen_random_uuid(),
    reference   text not null unique,
    user_id     uuid not null references public.profiles (id) on delete cascade,
    account_id  uuid references public.accounts (id),
    type        text not null check (type in (
                  'deposit', 'withdrawal', 'local_transfer', 'international_transfer',
                  'currency_swap', 'loan_disbursement', 'loan_repayment',
                  'fee', 'interest', 'reversal', 'adjustment'
                )),
    direction   text not null check (direction in ('credit', 'debit')),
    amount      numeric(20, 2) not null check (amount > 0),
    currency    text not null references public.currencies (code),
    fee         numeric(20, 2) not null default 0,
    status      text not null default 'pending' check (status in (
                  'pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed'
                )),
    description text,
    sender      text,
    recipient   text,
    related_id  uuid,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- BENEFICIARIES
-- ---------------------------------------------------------------------------
create table public.beneficiaries (
    id                     uuid primary key default gen_random_uuid(),
    user_id                uuid not null references public.profiles (id) on delete cascade,
    name                   text not null,
    bank_name              text,
    account_number         text not null,
    swift_code             text,
    country                text,
    currency               text default 'USD' references public.currencies (code),
    is_international       boolean not null default false,
    created_at             timestamptz not null default now(),
    updated_at             timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- LOCAL TRANSFERS
-- ---------------------------------------------------------------------------
create table public.local_transfers (
    id                      uuid primary key default gen_random_uuid(),
    reference               text not null unique,
    user_id                 uuid not null references public.profiles (id) on delete cascade,
    from_account_id         uuid not null references public.accounts (id),
    beneficiary_id          uuid references public.beneficiaries (id),
    recipient_name          text not null,
    recipient_account_number text not null,
    recipient_bank          text,
    amount                  numeric(20, 2) not null check (amount > 0),
    currency                text not null references public.currencies (code),
    fee                     numeric(20, 2) not null default 0,
    description             text,
    status                  text not null default 'pending' check (status in (
                              'pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed'
                            )),
    completed_at            timestamptz,
    created_at              timestamptz not null default now(),
    updated_at              timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- INTERNATIONAL TRANSFERS
-- ---------------------------------------------------------------------------
create table public.international_transfers (
    id                       uuid primary key default gen_random_uuid(),
    reference                text not null unique,
    user_id                  uuid not null references public.profiles (id) on delete cascade,
    from_account_id          uuid not null references public.accounts (id),
    beneficiary_id           uuid references public.beneficiaries (id),
    recipient_name           text not null,
    recipient_bank           text not null,
    recipient_account_number text not null,
    swift_code               text,
    recipient_country        text not null,
    purpose                  text,
    amount                   numeric(20, 2) not null check (amount > 0),
    currency                 text not null references public.currencies (code),
    exchange_rate            numeric(20, 8) not null default 1,
    fee                      numeric(20, 2) not null default 0,
    estimated_delivery       timestamptz,
    status                   text not null default 'pending' check (status in (
                                'pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed'
                              )),
    completed_at             timestamptz,
    created_at               timestamptz not null default now(),
    updated_at               timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- CARDS
-- ---------------------------------------------------------------------------
create table public.cards (
    id              uuid primary key default gen_random_uuid(),
    user_id         uuid not null references public.profiles (id) on delete cascade,
    account_id      uuid references public.accounts (id),
    card_number     text not null unique,
    masked_number   text not null,
    card_holder     text not null,
    card_type       text not null default 'debit' check (card_type in ('debit', 'credit', 'virtual')),
    card_brand      text not null default 'visa' check (card_brand in ('visa', 'mastercard')),
    expiry_month    int not null check (expiry_month between 1 and 12),
    expiry_year     int not null,
    cvv             text not null,
    spending_limit  numeric(20, 2) not null default 10000,
    status          text not null default 'active' check (status in ('active', 'frozen', 'blocked', 'expired')),
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- CARD TRANSACTIONS
-- ---------------------------------------------------------------------------
create table public.card_transactions (
    id            uuid primary key default gen_random_uuid(),
    card_id       uuid not null references public.cards (id) on delete cascade,
    user_id       uuid not null references public.profiles (id) on delete cascade,
    merchant      text not null,
    amount        numeric(20, 2) not null check (amount > 0),
    currency      text not null references public.currencies (code),
    type          text not null default 'purchase' check (type in ('purchase', 'atm', 'refund', 'online')),
    status        text not null default 'completed' check (status in ('pending', 'completed', 'failed', 'reversed')),
    created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- DEPOSITS
-- ---------------------------------------------------------------------------
create table public.deposits (
    id          uuid primary key default gen_random_uuid(),
    reference   text not null unique,
    user_id     uuid not null references public.profiles (id) on delete cascade,
    account_id  uuid not null references public.accounts (id),
    amount      numeric(20, 2) not null check (amount > 0),
    currency    text not null references public.currencies (code),
    method      text not null check (method in ('cash', 'bank_transfer', 'cheque', 'card', 'online')),
    note        text,
    status      text not null default 'pending' check (status in (
                  'pending', 'processing', 'completed', 'failed', 'rejected'
                )),
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- CURRENCY SWAPS
-- ---------------------------------------------------------------------------
create table public.currency_swaps (
    id            uuid primary key default gen_random_uuid(),
    reference     text not null unique,
    user_id       uuid not null references public.profiles (id) on delete cascade,
    account_id    uuid references public.accounts (id),
    from_currency text not null references public.currencies (code),
    to_currency   text not null references public.currencies (code),
    from_amount   numeric(20, 2) not null check (from_amount > 0),
    to_amount     numeric(20, 2) not null check (to_amount > 0),
    rate          numeric(20, 8) not null,
    fee           numeric(20, 2) not null default 0,
    status        text not null default 'completed' check (status in (
                    'pending', 'processing', 'completed', 'failed', 'cancelled'
                  )),
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- LOAN PRODUCTS
-- ---------------------------------------------------------------------------
create table public.loan_products (
    id            uuid primary key default gen_random_uuid(),
    name          text not null,
    description   text,
    min_amount    numeric(20, 2) not null default 500,
    max_amount    numeric(20, 2) not null default 100000,
    interest_rate numeric(10, 4) not null default 5,
    term_months   int not null default 12 check (term_months > 0),
    enabled       boolean not null default true,
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- LOAN APPLICATIONS
-- ---------------------------------------------------------------------------
create table public.loan_applications (
    id              uuid primary key default gen_random_uuid(),
    reference       text not null unique,
    user_id         uuid not null references public.profiles (id) on delete cascade,
    product_id      uuid not null references public.loan_products (id),
    amount          numeric(20, 2) not null check (amount > 0),
    currency        text not null default 'USD' references public.currencies (code),
    term_months     int not null,
    interest_rate   numeric(10, 4) not null,
    monthly_payment numeric(20, 2) not null default 0,
    purpose         text,
    status          text not null default 'pending' check (status in (
                      'pending', 'under_review', 'approved', 'rejected', 'active', 'completed', 'cancelled'
                    )),
    admin_note      text,
    disbursed_at    timestamptz,
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- LOAN REPAYMENTS
-- ---------------------------------------------------------------------------
create table public.loan_repayments (
    id                  uuid primary key default gen_random_uuid(),
    loan_application_id uuid not null references public.loan_applications (id) on delete cascade,
    user_id             uuid not null references public.profiles (id) on delete cascade,
    account_id          uuid references public.accounts (id),
    amount              numeric(20, 2) not null check (amount > 0),
    currency            text not null references public.currencies (code),
    due_date            date not null,
    paid_at             timestamptz,
    status              text not null default 'scheduled' check (status in ('scheduled', 'paid', 'overdue', 'skipped')),
    reference           text,
    created_at          timestamptz not null default now(),
    updated_at          timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- NOTIFICATIONS
-- ---------------------------------------------------------------------------
create table public.notifications (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid references public.profiles (id) on delete cascade,
    title       text not null,
    message     text not null,
    type        text not null default 'system' check (type in (
                  'transfer', 'deposit', 'loan', 'card', 'swap', 'security', 'account', 'system'
                )),
    is_read     boolean not null default false,
    is_global   boolean not null default false,
    created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- ADMIN ROLES
-- ---------------------------------------------------------------------------
create table public.admin_roles (
    id          uuid primary key default gen_random_uuid(),
    name        text not null unique,
    permissions text[] not null default '{}',
    created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- ADMIN USERS
-- ---------------------------------------------------------------------------
create table public.admin_users (
    id            uuid primary key default gen_random_uuid(),
    email         text not null unique,
    password_hash text not null,
    full_name     text not null default '',
    role_id       uuid references public.admin_roles (id),
    status        text not null default 'active' check (status in ('active', 'suspended')),
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- ADMIN SESSIONS
-- ---------------------------------------------------------------------------
create table public.admin_sessions (
    id         uuid primary key default gen_random_uuid(),
    admin_id   uuid not null references public.admin_users (id) on delete cascade,
    token      text not null unique,
    ip_address text,
    expires_at timestamptz not null,
    created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- AUDIT LOGS
-- ---------------------------------------------------------------------------
create table public.audit_logs (
    id              uuid primary key default gen_random_uuid(),
    admin_id        uuid references public.admin_users (id) on delete set null,
    admin_email     text,
    action          text not null,
    resource        text not null,
    resource_id     text,
    previous_value  jsonb,
    new_value       jsonb,
    ip_address      text,
    created_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- SYSTEM SETTINGS
-- ---------------------------------------------------------------------------
create table public.system_settings (
    id          uuid primary key default gen_random_uuid(),
    key         text not null unique,
    value       jsonb not null,
    description text,
    updated_at  timestamptz not null default now()
);
-- ===========================================================================
-- >>> 003_indexes.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 003
-- Indexes for frequently queried fields

create index if not exists idx_profiles_email      on public.profiles (email);
create index if not exists idx_profiles_status     on public.profiles (status);

create index if not exists idx_accounts_user_id    on public.accounts (user_id);
create index if not exists idx_accounts_status     on public.accounts (status);
create index if not exists idx_accounts_currency   on public.accounts (currency);

create index if not exists idx_balances_account    on public.account_balances (account_id);

create index if not exists idx_tx_user_id          on public.transactions (user_id);
create index if not exists idx_tx_account_id       on public.transactions (account_id);
create index if not exists idx_tx_status           on public.transactions (status);
create index if not exists idx_tx_created_at       on public.transactions (created_at desc);
create index if not exists idx_tx_type             on public.transactions (type);

create index if not exists idx_benef_user_id       on public.beneficiaries (user_id);

create index if not exists idx_local_tx_user       on public.local_transfers (user_id);
create index if not exists idx_local_tx_status     on public.local_transfers (status);

create index if not exists idx_intl_tx_user        on public.international_transfers (user_id);
create index if not exists idx_intl_tx_status      on public.international_transfers (status);

create index if not exists idx_cards_user_id       on public.cards (user_id);
create index if not exists idx_cards_status        on public.cards (status);
create index if not exists idx_cards_account       on public.cards (account_id);

create index if not exists idx_card_tx_card        on public.card_transactions (card_id);
create index if not exists idx_card_tx_user        on public.card_transactions (user_id);

create index if not exists idx_deposits_user       on public.deposits (user_id);
create index if not exists idx_deposits_status     on public.deposits (status);

create index if not exists idx_swaps_user          on public.currency_swaps (user_id);
create index if not exists idx_swaps_created       on public.currency_swaps (created_at desc);

create index if not exists idx_loans_user          on public.loan_applications (user_id);
create index if not exists idx_loans_status        on public.loan_applications (status);
create index if not exists idx_loans_product       on public.loan_applications (product_id);

create index if not exists idx_repay_loan          on public.loan_repayments (loan_application_id);
create index if not exists idx_repay_status        on public.loan_repayments (status);

create index if not exists idx_notif_user          on public.notifications (user_id);
create index if not exists idx_notif_read          on public.notifications (is_read);

create index if not exists idx_audit_admin         on public.audit_logs (admin_id);
create index if not exists idx_audit_created       on public.audit_logs (created_at desc);
create index if not exists idx_audit_resource      on public.audit_logs (resource);
-- ===========================================================================
-- >>> 004_functions.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 004
-- Helper + financial functions (atomic financial operations)

-- ---------------------------------------------------------------------------
-- Generate a unique bank reference
-- ---------------------------------------------------------------------------
create or replace function public.generate_reference(prefix text)
returns text
language sql
volatile
as $$
  select upper(prefix || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
$$;

-- ---------------------------------------------------------------------------
-- Updated-at trigger helper
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Create a notification
-- ---------------------------------------------------------------------------
create or replace function public.notify_user(
  p_user_id uuid,
  p_title text,
  p_message text,
  p_type text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (user_id, title, message, type)
  values (p_user_id, p_title, p_message, p_type);
end;
$$;

-- ---------------------------------------------------------------------------
-- On new auth user -> create profile
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Credit / debit an account balance (internal)
-- ---------------------------------------------------------------------------
create or replace function public.apply_balance_change(
  p_account_id uuid,
  p_delta numeric,
  p_currency text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
begin
  select * into v_account from public.accounts where id = p_account_id for update;
  if not found then
    raise exception 'ACCOUNT_NOT_FOUND';
  end if;
  if v_account.currency <> p_currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
  values (p_account_id, p_delta, p_delta, p_currency)
  on conflict (account_id) do update
    set available_balance = account_balances.available_balance + p_delta,
        ledger_balance     = account_balances.ledger_balance + p_delta,
        updated_at         = now();

  if (select available_balance from public.account_balances where account_id = p_account_id) < 0 then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Create a transaction record (internal)
-- ---------------------------------------------------------------------------
create or replace function public.record_transaction(
  p_user_id uuid,
  p_account_id uuid,
  p_type text,
  p_direction text,
  p_amount numeric,
  p_currency text,
  p_status text,
  p_description text,
  p_sender text,
  p_recipient text,
  p_fee numeric default 0,
  p_related_id uuid default null
)
returns public.transactions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tx public.transactions;
begin
  insert into public.transactions (
    reference, user_id, account_id, type, direction, amount, currency, status,
    description, sender, recipient, fee, related_id
  ) values (
    public.generate_reference('MTR'), p_user_id, p_account_id, p_type, p_direction,
    p_amount, p_currency, p_status, p_description, p_sender, p_recipient, p_fee, p_related_id
  )
  returning * into v_tx;
  return v_tx;
end;
$$;

-- ---------------------------------------------------------------------------
-- LOCAL TRANSFER (atomic)
--   Validate user/account/balance, debit, create transfer + transaction,
--   optionally credit the recipient's internal account, notify, and return reference.
-- ---------------------------------------------------------------------------
create or replace function public.create_local_transfer(
  p_user_id uuid,
  p_from_account_id uuid,
  p_recipient_name text,
  p_recipient_account_number text,
  p_recipient_bank text,
  p_amount numeric,
  p_currency text,
  p_description text,
  p_internal_recipient uuid default null
)
returns public.local_transfers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_transfer public.local_transfers;
  v_sender_name text;
begin
  -- Validate user owns account
  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances
    where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_sender_name from public.profiles where id = p_user_id;

  v_fee := 0;

  -- Debit source account (amount)
  perform public.apply_balance_change(p_from_account_id, -p_amount, p_currency);

  -- Create transfer record (status completed for demo/internal transfers)
  insert into public.local_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_account_number,
    recipient_bank, amount, currency, fee, description, status, completed_at
  ) values (
    public.generate_reference('LT'), p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_account_number, p_recipient_bank, p_amount, p_currency, v_fee,
    p_description, 'completed', now()
  ) returning * into v_transfer;

  -- Record debit transaction
  perform public.record_transaction(
    p_user_id, p_from_account_id, 'local_transfer', 'debit', p_amount, p_currency,
    'completed', coalesce(p_description, 'Local transfer'),
    v_sender_name, p_recipient_name, v_fee, v_transfer.id
  );

  -- If internal recipient, credit them
  if p_internal_recipient is not null then
    declare
      v_dest public.accounts%rowtype;
    begin
      select * into v_dest from public.accounts
        where user_id = p_internal_recipient and currency = p_currency
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_dest.id, p_amount, p_currency);
        perform public.record_transaction(
          p_internal_recipient, v_dest.id, 'local_transfer', 'credit', p_amount, p_currency,
          'completed', 'Incoming local transfer', p_recipient_name, v_sender_name, 0, v_transfer.id
        );
        perform public.notify_user(p_internal_recipient,
          'Transfer received',
          'You received ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
          ' from ' || coalesce(v_sender_name, 'a customer') || '.',
          'transfer');
      end if;
    end;
  end if;

  perform public.notify_user(p_user_id,
    'Transfer completed',
    'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' was completed. Ref: ' || v_transfer.reference || '.',
    'transfer');

  return v_transfer;
end;
$$;

-- ---------------------------------------------------------------------------
-- CURRENCY SWAP (atomic)
--   Fetch live rate, compute fees, debit source, credit destination (in USD accounts
--   this is represented as a debit transaction of the source and a credit transaction
--   of the converted amount where possible).
-- ---------------------------------------------------------------------------
create or replace function public.create_currency_swap(
  p_user_id uuid,
  p_account_id uuid,
  p_from_currency text,
  p_to_currency text,
  p_from_amount numeric
)
returns public.currency_swaps
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rate numeric;
  v_fee_pct numeric;
  v_fee numeric;
  v_to_amount numeric;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_swap public.currency_swaps;
  v_name text;
begin
  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_from_currency = p_to_currency then
    raise exception 'SAME_CURRENCY';
  end if;

  select rate, fee_percent into v_rate, v_fee_pct
    from public.exchange_rates
    where base_currency = p_from_currency and quote_currency = p_to_currency;
  if not found then
    raise exception 'RATE_NOT_AVAILABLE';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_account_id;
  if v_balance is null or v_balance < p_from_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_fee := round(p_from_amount * coalesce(v_fee_pct, 0) / 100, 2);
  v_to_amount := round((p_from_amount - v_fee) * v_rate, 2);

  select full_name into v_name from public.profiles where id = p_user_id;

  -- Debit the from amount + fee from source account
  perform public.apply_balance_change(p_account_id, -(p_from_amount + v_fee), p_from_currency);

  insert into public.currency_swaps (
    reference, user_id, account_id, from_currency, to_currency, from_amount, to_amount,
    rate, fee, status
  ) values (
    public.generate_reference('SW'), p_user_id, p_account_id, p_from_currency, p_to_currency,
    p_from_amount, v_to_amount, v_rate, v_fee, 'completed'
  ) returning * into v_swap;

  perform public.record_transaction(
    p_user_id, p_account_id, 'currency_swap', 'debit', p_from_amount, p_from_currency,
    'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
    v_name, p_from_currency || ' -> ' || p_to_currency, v_fee, v_swap.id
  );

  perform public.notify_user(p_user_id,
    'Currency swap completed',
    'Swapped ' || to_char(p_from_amount, 'FM9,999,999,990.00') || ' ' || p_from_currency ||
    ' to ' || to_char(v_to_amount, 'FM9,999,999,990.00') || ' ' || p_to_currency || '.',
    'swap');

  -- Credit a matching destination account if the customer holds one
  declare
    v_dest public.accounts%rowtype;
  begin
    select * into v_dest from public.accounts
      where user_id = p_user_id and currency = p_to_currency and status = 'active'
      order by created_at limit 1;
    if found then
      perform public.apply_balance_change(v_dest.id, v_to_amount, p_to_currency);
      perform public.record_transaction(
        p_user_id, v_dest.id, 'currency_swap', 'credit', v_to_amount, p_to_currency,
        'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
        p_from_currency || ' -> ' || p_to_currency, v_name, 0, v_swap.id
      );
    end if;
  end;

  return v_swap;
end;
$$;

-- ---------------------------------------------------------------------------
-- LOAN REPAYMENT (atomic)
-- ---------------------------------------------------------------------------
create or replace function public.pay_loan_repayment(
  p_user_id uuid,
  p_repayment_id uuid,
  p_account_id uuid
)
returns public.loan_repayments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_repayment public.loan_repayments%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
begin
  select * into v_repayment from public.loan_repayments
    where id = p_repayment_id and user_id = p_user_id and status = 'scheduled' for update;
  if not found then
    raise exception 'REPAYMENT_NOT_FOUND';
  end if;

  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_account_id;
  if v_balance is null or v_balance < v_repayment.amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  perform public.apply_balance_change(p_account_id, -v_repayment.amount, v_repayment.currency);

  update public.loan_repayments
    set status = 'paid', paid_at = now(), reference = public.generate_reference('RP'),
        account_id = p_account_id
    where id = v_repayment.id
    returning * into v_repayment;

  perform public.record_transaction(
    p_user_id, p_account_id, 'loan_repayment', 'debit', v_repayment.amount, v_repayment.currency,
    'completed', 'Loan repayment', 'MeridianTrustRegion',
    coalesce((select name from public.loan_products lp
      join public.loan_applications la on la.product_id = lp.id
      where la.id = v_repayment.loan_application_id), 'Loan repayment'),
    0, v_repayment.loan_application_id
  );

  -- If all repayments are paid, mark loan completed
  update public.loan_applications set status = 'completed'
    where id = v_repayment.loan_application_id
      and not exists (
        select 1 from public.loan_repayments lr
        where lr.loan_application_id = v_repayment.loan_application_id and lr.status <> 'paid'
      );

  return v_repayment;
end;
$$;
-- ===========================================================================
-- >>> 005_rls.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 005
-- Row Level Security policies (customer data)

alter table public.profiles             enable row level security;
alter table public.accounts             enable row level security;
alter table public.account_balances     enable row level security;
alter table public.transactions         enable row level security;
alter table public.beneficiaries        enable row level security;
alter table public.local_transfers      enable row level security;
alter table public.international_transfers enable row level security;
alter table public.cards                enable row level security;
alter table public.card_transactions    enable row level security;
alter table public.deposits             enable row level security;
alter table public.currencies           enable row level security;
alter table public.exchange_rates       enable row level security;
alter table public.currency_swaps       enable row level security;
alter table public.loan_products        enable row level security;
alter table public.loan_applications    enable row level security;
alter table public.loan_repayments      enable row level security;
alter table public.notifications        enable row level security;
alter table public.admin_users          enable row level security;
alter table public.admin_roles          enable row level security;
alter table public.admin_sessions       enable row level security;
alter table public.audit_logs           enable row level security;
alter table public.system_settings      enable row level security;

-- ---------------------------------------------------------------------------
-- PROFILES : users manage their own
-- ---------------------------------------------------------------------------
create policy "profiles_select_own" on public.profiles
  for select using (auth.uid() = id);
create policy "profiles_insert_own" on public.profiles
  for insert with check (auth.uid() = id);
create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = id);

-- ---------------------------------------------------------------------------
-- ACCOUNTS : users manage their own
-- ---------------------------------------------------------------------------
create policy "accounts_select_own" on public.accounts
  for select using (auth.uid() = user_id);
create policy "accounts_insert_own" on public.accounts
  for insert with check (auth.uid() = user_id);
create policy "accounts_update_own" on public.accounts
  for update using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- ACCOUNT BALANCES : users manage their own (balances never written by client)
-- ---------------------------------------------------------------------------
create policy "balances_select_own" on public.account_balances
  for select using (
    exists (
      select 1 from public.accounts a
      where a.id = account_id and a.user_id = auth.uid()
    )
  );

-- ---------------------------------------------------------------------------
-- TRANSACTIONS
-- ---------------------------------------------------------------------------
create policy "transactions_select_own" on public.transactions
  for select using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- BENEFICIARIES
-- ---------------------------------------------------------------------------
create policy "benef_select_own" on public.beneficiaries
  for select using (auth.uid() = user_id);
create policy "benef_insert_own" on public.beneficiaries
  for insert with check (auth.uid() = user_id);
create policy "benef_update_own" on public.beneficiaries
  for update using (auth.uid() = user_id);
create policy "benef_delete_own" on public.beneficiaries
  for delete using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- LOCAL / INTERNATIONAL TRANSFERS
-- ---------------------------------------------------------------------------
create policy "local_tx_select_own" on public.local_transfers
  for select using (auth.uid() = user_id);
create policy "local_tx_insert_own" on public.local_transfers
  for insert with check (auth.uid() = user_id);

create policy "intl_tx_select_own" on public.international_transfers
  for select using (auth.uid() = user_id);
create policy "intl_tx_insert_own" on public.international_transfers
  for insert with check (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- CARDS + CARD TRANSACTIONS
-- ---------------------------------------------------------------------------
create policy "cards_select_own" on public.cards
  for select using (auth.uid() = user_id);
create policy "cards_insert_own" on public.cards
  for insert with check (auth.uid() = user_id);
create policy "cards_update_own" on public.cards
  for update using (auth.uid() = user_id);

create policy "card_tx_select_own" on public.card_transactions
  for select using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- DEPOSITS
-- ---------------------------------------------------------------------------
create policy "deposits_select_own" on public.deposits
  for select using (auth.uid() = user_id);
create policy "deposits_insert_own" on public.deposits
  for insert with check (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- CURRENCIES + EXCHANGE RATES : public read-only
-- ---------------------------------------------------------------------------
create policy "currencies_select_public" on public.currencies
  for select using (true);
create policy "rates_select_public" on public.exchange_rates
  for select using (true);

-- ---------------------------------------------------------------------------
-- CURRENCY SWAPS
-- ---------------------------------------------------------------------------
create policy "swaps_select_own" on public.currency_swaps
  for select using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- LOAN PRODUCTS : public read-only
-- ---------------------------------------------------------------------------
create policy "loan_products_select" on public.loan_products
  for select using (enabled);

-- ---------------------------------------------------------------------------
-- LOAN APPLICATIONS / REPAYMENTS
-- ---------------------------------------------------------------------------
create policy "loan_apps_select_own" on public.loan_applications
  for select using (auth.uid() = user_id);
create policy "loan_apps_insert_own" on public.loan_applications
  for insert with check (auth.uid() = user_id);

create policy "repay_select_own" on public.loan_repayments
  for select using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- NOTIFICATIONS
-- ---------------------------------------------------------------------------
create policy "notif_select_own" on public.notifications
  for select using (auth.uid() = user_id or is_global);
create policy "notif_update_own" on public.notifications
  for update using (auth.uid() = user_id);
create policy "notif_delete_own" on public.notifications
  for delete using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- ADMIN TABLES : no direct client access (admin flows through security definer fns)
-- ---------------------------------------------------------------------------
create policy "admin_users_no_access" on public.admin_users for all using (false);
create policy "admin_roles_no_access" on public.admin_roles for all using (false);
create policy "admin_sessions_no_access" on public.admin_sessions for all using (false);
create policy "audit_logs_no_access" on public.audit_logs for all using (false);
create policy "system_settings_no_access" on public.system_settings for all using (false);
-- ===========================================================================
-- >>> 006_admin_functions.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 006
-- Admin authentication + CRUD via SECURITY DEFINER functions.
-- All functions validate the admin session token server-side; client-side checks are not trusted.

-- Ensure pgcrypto (crypt / gen_salt) is available even if run standalone.
create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Verify a bearer token -> returns admin row or null
create or replace function public.admin_from_token(p_token text)
returns public.admin_users
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_session public.admin_sessions%rowtype;
  v_admin public.admin_users;
begin
  if p_token is null or p_token = '' then
    return null;
  end if;
  select * into v_session from public.admin_sessions
    where token = p_token and expires_at > now();
  if not found then
    return null;
  end if;
  select * into v_admin from public.admin_users
    where id = v_session.admin_id and status = 'active';
  return v_admin;
end;
$$;

-- Permission check
create or replace function public.admin_can(p_token text, p_perm text)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
  v_role public.admin_roles;
begin
  v_admin := public.admin_from_token(p_token);
  if v_admin is null then
    return false;
  end if;
  select * into v_role from public.admin_roles where id = v_admin.role_id;
  if not found then
    return false;
  end if;
  if v_role.name = 'super_admin' then
    return true;
  end if;
  return coalesce(p_perm = any (v_role.permissions), false);
end;
$$;

-- Internal audit logger
create or replace function public.log_audit(
  p_token text,
  p_action text,
  p_resource text,
  p_resource_id text default null,
  p_previous jsonb default null,
  p_new jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
begin
  v_admin := public.admin_from_token(p_token);
  insert into public.audit_logs (admin_id, admin_email, action, resource, resource_id, previous_value, new_value)
  values (
    coalesce(v_admin.id, null),
    coalesce(v_admin.email, 'unknown'),
    p_action, p_resource, p_resource_id, p_previous, p_new
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Auth
-- ---------------------------------------------------------------------------

create or replace function public.admin_login(p_email text, p_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
  v_token text;
  v_role text;
begin
  select * into v_admin from public.admin_users where lower(email) = lower(p_email) and status = 'active';
  if not found then
    raise exception 'INVALID_CREDENTIALS';
  end if;
  if v_admin.password_hash <> crypt(p_password, v_admin.password_hash) then
    raise exception 'INVALID_CREDENTIALS';
  end if;

  v_token := encode(gen_random_bytes(32), 'hex');
  insert into public.admin_sessions (admin_id, token, expires_at)
  values (v_admin.id, v_token, now() + interval '12 hours');

  select r.name into v_role from public.admin_roles r where r.id = v_admin.role_id;
  return jsonb_build_object(
    'token', v_token,
    'admin', jsonb_build_object(
      'id', v_admin.id,
      'email', v_admin.email,
      'full_name', v_admin.full_name,
      'role', coalesce(v_role, 'admin')
    )
  );
end;
$$;

create or replace function public.admin_logout(p_token text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  delete from public.admin_sessions where token = p_token;
end;
$$;

create or replace function public.admin_validate(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
  v_role public.admin_roles;
begin
  v_admin := public.admin_from_token(p_token);
  if v_admin is null then
    raise exception 'UNAUTHORIZED';
  end if;
  select * into v_role from public.admin_roles where id = v_admin.role_id;
  return jsonb_build_object(
    'id', v_admin.id,
    'email', v_admin.email,
    'full_name', v_admin.full_name,
    'role', coalesce(v_role.name, 'admin'),
    'permissions', coalesce(v_role.permissions, '{}')
  );
end;
$$;

create or replace function public.admin_hash_password(p_password text)
returns text
language sql
security definer
set search_path = public, extensions
as $$
  select crypt(p_password, gen_salt('bf', 10));
$$;

-- ---------------------------------------------------------------------------
-- DASHBOARD STATS
-- ---------------------------------------------------------------------------
create or replace function public.admin_get_stats(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_result jsonb;
begin
  if not public.admin_can(p_token, 'dashboard') then
    raise exception 'FORBIDDEN';
  end if;
  select jsonb_build_object(
    'total_customers', (select count(*) from public.profiles),
    'active_customers', (select count(*) from public.profiles where status = 'active'),
    'suspended_customers', (select count(*) from public.profiles where status = 'suspended'),
    'pending_customers', (select count(*) from public.profiles where status = 'pending'),
    'total_accounts', (select count(*) from public.accounts),
    'total_balances', coalesce((select sum(ledger_balance) from public.account_balances), 0),
    'total_transactions', (select count(*) from public.transactions),
    'pending_transactions', (select count(*) from public.transactions where status = 'pending'),
    'completed_transactions', (select count(*) from public.transactions where status = 'completed'),
    'failed_transactions', (select count(*) from public.transactions where status in ('failed', 'cancelled', 'reversed')),
    'total_deposits', (select count(*) from public.deposits),
    'pending_deposits', (select count(*) from public.deposits where status = 'pending'),
    'local_transfers', (select count(*) from public.local_transfers),
    'international_transfers', (select count(*) from public.international_transfers),
    'active_cards', (select count(*) from public.cards where status = 'active'),
    'frozen_cards', (select count(*) from public.cards where status = 'frozen'),
    'loan_applications', (select count(*) from public.loan_applications),
    'pending_loans', (select count(*) from public.loan_applications where status in ('pending', 'under_review')),
    'active_loans', (select count(*) from public.loan_applications where status = 'active'),
    'total_swaps', (select count(*) from public.currency_swaps),
    'unread_notifications', (select count(*) from public.notifications where is_read = false)
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- USERS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_users(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select p.*,
      (select count(*) from public.accounts a where a.user_id = p.id) as account_count,
      (select coalesce(sum(b.ledger_balance), 0) from public.account_balances b
        join public.accounts a on a.id = b.account_id where a.user_id = p.id) as total_balance
    from public.profiles p
    where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or p.status = p_status)
    order by p.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object(
    'rows', v_rows,
    'total', (select count(*) from public.profiles p
      where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
        and (p_status is null or p.status = p_status))
  );
end;
$$;

create or replace function public.admin_get_user(p_token text, p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user jsonb;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select jsonb_build_object(
    'profile', to_jsonb(p),
    'accounts', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from public.accounts a where a.user_id = p_user_id),
    'transactions', (select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc), '[]') from public.transactions t where t.user_id = p_user_id limit 50),
    'cards', (select coalesce(jsonb_agg(to_jsonb(c)), '[]') from public.cards c where c.user_id = p_user_id),
    'deposits', (select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at desc), '[]') from public.deposits d where d.user_id = p_user_id limit 50),
    'swaps', (select coalesce(jsonb_agg(to_jsonb(s) order by s.created_at desc), '[]') from public.currency_swaps s where s.user_id = p_user_id limit 50),
    'loans', (select coalesce(jsonb_agg(to_jsonb(l) order by l.created_at desc), '[]') from public.loan_applications l where l.user_id = p_user_id limit 50),
    'notifications', (select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at desc), '[]') from public.notifications n where n.user_id = p_user_id limit 20)
  ) into v_user
  from public.profiles p where p.id = p_user_id;
  return v_user;
end;
$$;

create or replace function public.admin_create_user(
  p_token text,
  p_email text,
  p_password text,
  p_full_name text,
  p_phone text default null,
  p_address text default null,
  p_city text default null,
  p_country text default null,
  p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid;
  v_profile public.profiles%rowtype;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;

  select id into v_uid from auth.users where email = lower(p_email);
  if found then
    raise exception 'EMAIL_EXISTS';
  end if;

  v_uid := gen_random_uuid();
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token)
  values (
    v_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
    lower(p_email), crypt(p_password, gen_salt('bf', 10)), now(),
    jsonb_build_object('provider', 'email', 'providers', '["email"]'),
    jsonb_build_object('full_name', p_full_name),
    now(), now(), '', '', '', ''
  );
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (
    gen_random_uuid(), v_uid, v_uid::text,
    jsonb_build_object('sub', v_uid::text, 'email', lower(p_email)),
    'email', now(), now(), now()
  );

  insert into public.profiles (id, email, full_name, phone, address, city, country, status)
  values (v_uid, lower(p_email), p_full_name, p_phone, p_address, p_city, p_country, p_status)
  on conflict (id) do update set full_name = excluded.full_name, status = excluded.status
  returning * into v_profile;

  perform public.log_audit(p_token, 'CREATE', 'user', v_uid::text, null,
    jsonb_build_object('email', lower(p_email), 'full_name', p_full_name, 'status', p_status));

  return jsonb_build_object('id', v_profile.id, 'email', v_profile.email, 'full_name', v_profile.full_name);
end;
$$;

create or replace function public.admin_update_user(
  p_token text,
  p_user_id uuid,
  p_full_name text default null,
  p_phone text default null,
  p_address text default null,
  p_city text default null,
  p_country text default null,
  p_status text default null,
  p_kyc_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_new jsonb;
  v_profile public.profiles%rowtype;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  update public.profiles set
    full_name = coalesce(p_full_name, full_name),
    phone = coalesce(p_phone, phone),
    address = coalesce(p_address, address),
    city = coalesce(p_city, city),
    country = coalesce(p_country, country),
    status = coalesce(p_status, status),
    kyc_status = coalesce(p_kyc_status, kyc_status),
    updated_at = now()
  where id = p_user_id
  returning * into v_profile;

  select to_jsonb(v_profile) into v_new;
  perform public.log_audit(p_token, 'UPDATE', 'user', p_user_id::text, v_old, v_new);
  return v_new;
end;
$$;

create or replace function public.admin_suspend_user(p_token text, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  update public.profiles set status = 'suspended', updated_at = now() where id = p_user_id;
  update public.accounts set status = 'suspended', updated_at = now() where user_id = p_user_id;
  update public.cards set status = 'blocked', updated_at = now() where user_id = p_user_id;
  perform public.notify_user(p_user_id, 'Account suspended', 'Your account has been suspended. Contact support for assistance.', 'security');
  perform public.log_audit(p_token, 'SUSPEND', 'user', p_user_id::text, v_old, jsonb_build_object('status', 'suspended'));
end;
$$;

create or replace function public.admin_activate_user(p_token text, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  update public.profiles set status = 'active', updated_at = now() where id = p_user_id;
  perform public.notify_user(p_user_id, 'Account activated', 'Your account has been re-activated.', 'account');
  perform public.log_audit(p_token, 'ACTIVATE', 'user', p_user_id::text);
end;
$$;

create or replace function public.admin_delete_user(p_token text, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  delete from public.profiles where id = p_user_id;
  perform public.log_audit(p_token, 'DELETE', 'user', p_user_id::text, v_old, null);
end;
$$;

-- ---------------------------------------------------------------------------
-- ACCOUNTS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_accounts(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_currency text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'accounts.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select a.*, p.full_name as owner_name, p.email as owner_email,
      (select b.available_balance from public.account_balances b where b.account_id = a.id) as available_balance,
      (select b.ledger_balance from public.account_balances b where b.account_id = a.id) as ledger_balance
    from public.accounts a
    join public.profiles p on p.id = a.user_id
    where (p_search = '' or a.account_number ilike '%' || p_search || '%' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or a.status = p_status)
      and (p_currency is null or a.currency = p_currency)
    order by a.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_create_account(
  p_token text,
  p_user_id uuid,
  p_account_type text,
  p_currency text,
  p_account_number text,
  p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_account public.accounts%rowtype;
  v_name text;
begin
  if not public.admin_can(p_token, 'accounts.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select full_name into v_name from public.profiles where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency, status)
  values (p_user_id, p_account_number, coalesce(v_name, ''), p_account_type, p_currency, p_status)
  returning * into v_account;

  insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
  values (v_account.id, 0, 0, p_currency);

  perform public.notify_user(p_user_id, 'Account opened',
    'A new ' || p_account_type || ' account (' || p_account_number || ') was opened for you.', 'account');
  perform public.log_audit(p_token, 'CREATE', 'account', v_account.id::text, null, to_jsonb(v_account));
  return to_jsonb(v_account);
end;
$$;

create or replace function public.admin_update_account(
  p_token text,
  p_account_id uuid,
  p_account_type text default null,
  p_status text default null,
  p_currency text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_account public.accounts%rowtype;
begin
  if not public.admin_can(p_token, 'accounts.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(a) into v_old from public.accounts a where id = p_account_id;
  if not found then
    raise exception 'ACCOUNT_NOT_FOUND';
  end if;
  update public.accounts set
    account_type = coalesce(p_account_type, account_type),
    status = coalesce(p_status, status),
    currency = coalesce(p_currency, currency),
    updated_at = now()
  where id = p_account_id returning * into v_account;
  perform public.log_audit(p_token, 'UPDATE', 'account', p_account_id::text, v_old, to_jsonb(v_account));
  return to_jsonb(v_account);
end;
$$;

create or replace function public.admin_change_account_status(p_token text, p_account_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'accounts.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(a) into v_old from public.accounts a where id = p_account_id;
  update public.accounts set status = p_status, updated_at = now() where id = p_account_id;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'account', p_account_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- TRANSACTIONS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_transactions(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_type text default null,
  p_currency text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transactions.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.transactions t
    left join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%'
           or t.recipient ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
      and (p_type is null or t.type = p_type)
      and (p_currency is null or t.currency = p_currency)
    order by t.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_create_transaction(
  p_token text,
  p_user_id uuid,
  p_account_id uuid,
  p_type text,
  p_direction text,
  p_amount numeric,
  p_currency text,
  p_description text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_tx public.transactions;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;
  v_tx := public.record_transaction(p_user_id, p_account_id, p_type, p_direction, p_amount, p_currency, 'completed', p_description);
  if p_direction = 'credit' then
    perform public.apply_balance_change(p_account_id, p_amount, p_currency);
    perform public.notify_user(p_user_id, 'Credit received',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency || ' credited to your account.', 'account');
  elsif p_direction = 'debit' then
    perform public.apply_balance_change(p_account_id, -p_amount, p_currency);
    perform public.notify_user(p_user_id, 'Debit applied',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency || ' debited from your account.', 'account');
  end if;
  perform public.log_audit(p_token, 'CREATE', 'transaction', v_tx.id::text, null, to_jsonb(v_tx));
  return to_jsonb(v_tx);
end;
$$;

create or replace function public.admin_update_transaction_status(
  p_token text,
  p_tx_id uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_tx public.transactions%rowtype;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_old from public.transactions t where id = p_tx_id;
  if not found then
    raise exception 'TRANSACTION_NOT_FOUND';
  end if;
  update public.transactions set status = p_status, updated_at = now() where id = p_tx_id returning * into v_tx;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'transaction', p_tx_id::text, v_old, jsonb_build_object('status', p_status));
  return to_jsonb(v_tx);
end;
$$;

create or replace function public.admin_reverse_transaction(p_token text, p_tx_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_tx public.transactions%rowtype;
  v_ref text;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select * into v_tx from public.transactions where id = p_tx_id and status = 'completed' for update;
  if not found then
    raise exception 'TRANSACTION_NOT_COMPLETED';
  end if;

  update public.transactions set status = 'reversed', updated_at = now() where id = p_tx_id;

  -- reverse the money movement
  if v_tx.direction = 'debit' then
    perform public.apply_balance_change(v_tx.account_id, v_tx.amount + v_tx.fee, v_tx.currency);
  else
    perform public.apply_balance_change(v_tx.account_id, -(v_tx.amount - v_tx.fee), v_tx.currency);
  end if;

  perform public.record_transaction(
    v_tx.user_id, v_tx.account_id, 'reversal', v_tx.direction, v_tx.amount, v_tx.currency,
    'completed', 'Reversal of ' || v_tx.reference, v_tx.sender, v_tx.recipient, 0, v_tx.id
  );

  perform public.notify_user(v_tx.user_id, 'Transaction reversed',
    'Transaction ' || v_tx.reference || ' was reversed. Amount ' || to_char(v_tx.amount, 'FM9,999,999,990.00') || ' ' || v_tx.currency || ' returned to your account.', 'security');

  perform public.log_audit(p_token, 'REVERSE', 'transaction', p_tx_id::text, to_jsonb(v_tx), jsonb_build_object('status', 'reversed'));
  return to_jsonb(v_tx);
end;
$$;

-- ---------------------------------------------------------------------------
-- TRANSFERS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_local_transfers(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.local_transfers t join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%' or t.recipient_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
    order by t.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_intl_transfers(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.international_transfers t join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%' or t.recipient_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
    order by t.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_update_local_transfer(
  p_token text, p_transfer_id uuid, p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_old from public.local_transfers t where id = p_transfer_id;
  if not found then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  update public.local_transfers set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_transfer_id;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'local_transfer', p_transfer_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

create or replace function public.admin_update_intl_transfer(
  p_token text, p_transfer_id uuid, p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_old from public.international_transfers t where id = p_transfer_id;
  if not found then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  update public.international_transfers set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_transfer_id;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'international_transfer', p_transfer_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- DEPOSITS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_deposits(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'deposits.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select d.*, p.full_name as user_name, p.email as user_email
    from public.deposits d join public.profiles p on p.id = d.user_id
    where (p_search = '' or d.reference ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or d.status = p_status)
    order by d.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_update_deposit(
  p_token text, p_deposit_id uuid, p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_deposit public.deposits%rowtype;
begin
  if not public.admin_can(p_token, 'deposits.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select * into v_deposit from public.deposits where id = p_deposit_id for update;
  if not found then
    raise exception 'DEPOSIT_NOT_FOUND';
  end if;
  select to_jsonb(v_deposit) into v_old;

  update public.deposits set status = p_status, updated_at = now() where id = p_deposit_id;

  if p_status = 'completed' and v_deposit.status in ('pending', 'processing') then
    perform public.apply_balance_change(v_deposit.account_id, v_deposit.amount, v_deposit.currency);
    perform public.record_transaction(
      v_deposit.user_id, v_deposit.account_id, 'deposit', 'credit', v_deposit.amount,
      v_deposit.currency, 'completed', 'Deposit ' || v_deposit.reference, v_deposit.user_id::text, v_deposit.user_id::text, 0, v_deposit.id
    );
    perform public.notify_user(v_deposit.user_id, 'Deposit completed',
      'Your deposit of ' || to_char(v_deposit.amount, 'FM9,999,999,990.00') || ' ' || v_deposit.currency || ' was completed. Ref: ' || v_deposit.reference || '.', 'deposit');
  elsif p_status = 'rejected' then
    perform public.notify_user(v_deposit.user_id, 'Deposit rejected',
      'Your deposit of ' || to_char(v_deposit.amount, 'FM9,999,999,990.00') || ' ' || v_deposit.currency || ' was rejected. Contact support for details.', 'deposit');
  end if;

  perform public.log_audit(p_token, 'UPDATE_STATUS', 'deposit', p_deposit_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- CARDS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_cards(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'cards.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select c.*, p.full_name as user_name, p.email as user_email
    from public.cards c join public.profiles p on p.id = c.user_id
    where (p_search = '' or c.masked_number ilike '%' || p_search || '%' or p.card_holder ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or c.status = p_status)
    order by c.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_create_card(
  p_token text,
  p_user_id uuid,
  p_account_id uuid,
  p_card_type text,
  p_card_brand text,
  p_expiry_month int,
  p_expiry_year int,
  p_spending_limit numeric,
  p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_number text;
  v_masked text;
  v_card public.cards%rowtype;
  v_name text;
begin
  if not public.admin_can(p_token, 'cards.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select full_name into v_name from public.profiles where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  v_number := lpad(floor(random() * 9000000000000000)::bigint::text, 16, '4');
  v_masked := substr(v_number, 1, 4) || ' •••• •••• ' || substr(v_number, 13, 4);

  insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type, card_brand,
    expiry_month, expiry_year, cvv, spending_limit, status)
  values (p_user_id, p_account_id, v_number, v_masked, v_name, p_card_type, p_card_brand,
    p_expiry_month, p_expiry_year, lpad(floor(random()*900+100)::int::text,3,'0'), p_spending_limit, p_status)
  returning * into v_card;

  perform public.notify_user(p_user_id, 'Card issued',
    'A new ' || p_card_type || ' ' || p_card_brand || ' card ending in ' || substr(v_number, 13, 4) || ' was issued.', 'card');
  perform public.log_audit(p_token, 'CREATE', 'card', v_card.id::text, null, jsonb_build_object('masked_number', v_masked, 'card_type', p_card_type, 'card_brand', p_card_brand));
  return jsonb_build_object('id', v_card.id, 'masked_number', v_masked, 'status', v_card.status);
end;
$$;

create or replace function public.admin_update_card(
  p_token text, p_card_id uuid, p_status text default null, p_spending_limit numeric default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_card public.cards%rowtype;
begin
  if not public.admin_can(p_token, 'cards.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(c) into v_old from public.cards c where id = p_card_id;
  if not found then
    raise exception 'CARD_NOT_FOUND';
  end if;
  update public.cards set
    status = coalesce(p_status, status),
    spending_limit = coalesce(p_spending_limit, spending_limit),
    updated_at = now()
  where id = p_card_id returning * into v_card;

  if p_status is not null and p_status <> (v_old->>'status') then
    perform public.notify_user(v_card.user_id, 'Card status changed',
      'Your card ending ' || substr(v_card.card_number, -4) || ' is now ' || p_status || '.', 'card');
  end if;

  perform public.log_audit(p_token, 'UPDATE', 'card', p_card_id::text, v_old, to_jsonb(v_card));
  return to_jsonb(v_card);
end;
$$;

-- ---------------------------------------------------------------------------
-- CURRENCIES + EXCHANGE RATES
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_currencies(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'currencies.view') then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select coalesce(jsonb_agg(
      jsonb_build_object(
        'currency', to_jsonb(c),
        'rates', (select coalesce(jsonb_agg(to_jsonb(r) order by r.quote_currency), '[]')
                  from public.exchange_rates r where r.base_currency = c.code)
      ) order by c.code), '[]')
    from public.currencies c
  );
end;
$$;

create or replace function public.admin_create_currency(
  p_token text, p_code text, p_name text, p_symbol text, p_is_base boolean default false, p_enabled boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_cur public.currencies%rowtype;
begin
  if not public.admin_can(p_token, 'currencies.manage') then
    raise exception 'FORBIDDEN';
  end if;
  insert into public.currencies (code, name, symbol, is_base, enabled)
  values (upper(p_code), p_name, p_symbol, p_is_base, p_enabled) returning * into v_cur;
  perform public.log_audit(p_token, 'CREATE', 'currency', v_cur.id::text, null, to_jsonb(v_cur));
  return to_jsonb(v_cur);
end;
$$;

create or replace function public.admin_update_currency(
  p_token text, p_code text, p_name text default null, p_symbol text default null,
  p_enabled boolean default null, p_is_base boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_cur public.currencies%rowtype;
begin
  if not public.admin_can(p_token, 'currencies.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(c) into v_old from public.currencies c where code = p_code;
  if not found then
    raise exception 'CURRENCY_NOT_FOUND';
  end if;
  update public.currencies set
    name = coalesce(p_name, name),
    symbol = coalesce(p_symbol, symbol),
    enabled = coalesce(p_enabled, enabled),
    is_base = coalesce(p_is_base, is_base),
    updated_at = now()
  where code = p_code returning * into v_cur;
  perform public.log_audit(p_token, 'UPDATE', 'currency', p_code, v_old, to_jsonb(v_cur));
  return to_jsonb(v_cur);
end;
$$;

create or replace function public.admin_delete_currency(p_token text, p_code text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'currencies.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(c) into v_old from public.currencies c where code = p_code;
  if (select count(*) from public.accounts where currency = p_code) > 0 then
    raise exception 'CURRENCY_IN_USE';
  end if;
  delete from public.exchange_rates where base_currency = p_code or quote_currency = p_code;
  delete from public.currencies where code = p_code;
  perform public.log_audit(p_token, 'DELETE', 'currency', p_code, v_old, null);
end;
$$;

create or replace function public.admin_set_exchange_rate(
  p_token text, p_base text, p_quote text, p_rate numeric, p_fee_percent numeric default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rate public.exchange_rates%rowtype;
begin
  if not public.admin_can(p_token, 'currencies.manage') then
    raise exception 'FORBIDDEN';
  end if;
  insert into public.exchange_rates (base_currency, quote_currency, rate, fee_percent)
  values (p_base, p_quote, p_rate, p_fee_percent)
  on conflict (base_currency, quote_currency) do update
    set rate = p_rate, fee_percent = p_fee_percent, updated_at = now()
  returning * into v_rate;
  perform public.log_audit(p_token, 'UPDATE_RATE', 'exchange_rate', p_base || '/' || p_quote, null,
    jsonb_build_object('base_currency', p_base, 'quote_currency', p_quote, 'rate', p_rate, 'fee_percent', p_fee_percent));
  return to_jsonb(v_rate);
end;
$$;

-- ---------------------------------------------------------------------------
-- LOANS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_loan_products(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(lp) order by lp.created_at), '[]') from public.loan_products lp);
end;
$$;

create or replace function public.admin_create_loan_product(
  p_token text, p_name text, p_description text, p_min_amount numeric, p_max_amount numeric,
  p_interest_rate numeric, p_term_months int, p_enabled boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_lp public.loan_products%rowtype;
begin
  if not public.admin_can(p_token, 'loans.manage') then
    raise exception 'FORBIDDEN';
  end if;
  insert into public.loan_products (name, description, min_amount, max_amount, interest_rate, term_months, enabled)
  values (p_name, p_description, p_min_amount, p_max_amount, p_interest_rate, p_term_months, p_enabled)
  returning * into v_lp;
  perform public.log_audit(p_token, 'CREATE', 'loan_product', v_lp.id::text, null, to_jsonb(v_lp));
  return to_jsonb(v_lp);
end;
$$;

create or replace function public.admin_update_loan_product(
  p_token text, p_product_id uuid, p_name text default null, p_description text default null,
  p_min_amount numeric default null, p_max_amount numeric default null, p_interest_rate numeric default null,
  p_term_months int default null, p_enabled boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_lp public.loan_products%rowtype;
begin
  if not public.admin_can(p_token, 'loans.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(lp) into v_old from public.loan_products lp where id = p_product_id;
  if not found then
    raise exception 'PRODUCT_NOT_FOUND';
  end if;
  update public.loan_products set
    name = coalesce(p_name, name), description = coalesce(p_description, description),
    min_amount = coalesce(p_min_amount, min_amount), max_amount = coalesce(p_max_amount, max_amount),
    interest_rate = coalesce(p_interest_rate, interest_rate), term_months = coalesce(p_term_months, term_months),
    enabled = coalesce(p_enabled, enabled), updated_at = now()
  where id = p_product_id returning * into v_lp;
  perform public.log_audit(p_token, 'UPDATE', 'loan_product', p_product_id::text, v_old, to_jsonb(v_lp));
  return to_jsonb(v_lp);
end;
$$;

create or replace function public.admin_delete_loan_product(p_token text, p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'loans.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(lp) into v_old from public.loan_products lp where id = p_product_id;
  if (select count(*) from public.loan_applications where product_id = p_product_id) > 0 then
    raise exception 'PRODUCT_IN_USE';
  end if;
  delete from public.loan_products where id = p_product_id;
  perform public.log_audit(p_token, 'DELETE', 'loan_product', p_product_id::text, v_old, null);
end;
$$;

create or replace function public.admin_list_loan_applications(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(u)), '[]')
  from (
    select la.*, p.full_name as user_name, p.email as user_email, lp.name as product_name
    from public.loan_applications la
    join public.profiles p on p.id = la.user_id
    join public.loan_products lp on lp.id = la.product_id
    where (p_search = '' or la.reference ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or la.status = p_status)
    order by la.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_update_loan_application(
  p_token text, p_loan_id uuid, p_status text, p_admin_note text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_loan public.loan_applications%rowtype;
begin
  if not public.admin_can(p_token, 'loans.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select * into v_loan from public.loan_applications where id = p_loan_id for update;
  if not found then
    raise exception 'LOAN_NOT_FOUND';
  end if;
  select to_jsonb(v_loan) into v_old;

  update public.loan_applications set status = p_status,
    admin_note = coalesce(p_admin_note, admin_note),
    disbursed_at = case when p_status = 'active' then now() else disbursed_at end,
    updated_at = now()
  where id = p_loan_id;

  if p_status = 'approved' then
    perform public.notify_user(v_loan.user_id, 'Loan approved',
      'Congratulations! Your loan application ' || v_loan.reference || ' has been approved.', 'loan');
  elsif p_status = 'rejected' then
    perform public.notify_user(v_loan.user_id, 'Loan rejected',
      'Your loan application ' || v_loan.reference || ' was not approved.' || coalesce(' Reason: ' || p_admin_note, ''), 'loan');
  elsif p_status = 'active' then
    -- disburse into the customer's account of matching currency
    declare v_acc uuid;
    begin
      select id into v_acc from public.accounts
        where user_id = v_loan.user_id and currency = v_loan.currency and status = 'active'
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_acc, v_loan.amount, v_loan.currency);
        perform public.record_transaction(
          v_loan.user_id, v_acc, 'loan_disbursement', 'credit', v_loan.amount, v_loan.currency,
          'completed', 'Loan disbursement ' || v_loan.reference, 'MeridianTrustRegion', v_loan.user_id::text, 0, v_loan.id
        );
        perform public.notify_user(v_loan.user_id, 'Loan disbursed',
          'Your approved loan of ' || to_char(v_loan.amount, 'FM9,999,999,990.00') || ' ' || v_loan.currency || ' has been disbursed.', 'loan');
      end if;
    end;
  end if;

  perform public.log_audit(p_token, 'UPDATE_STATUS', 'loan_application', p_loan_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

create or replace function public.admin_list_loan_repayments(
  p_token text, p_loan_id uuid default null, p_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select coalesce(jsonb_agg(row_to_jsonb(u) order by r.due_date), '[]')
    from (
      select r.*, la.reference as loan_reference, p.full_name as user_name, p.email as user_email
      from public.loan_repayments r
      join public.loan_applications la on la.id = r.loan_application_id
      join public.profiles p on p.id = r.user_id
      where (p_loan_id is null or r.loan_application_id = p_loan_id)
        and (p_status is null or r.status = p_status)
    ) u
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- NOTIFICATIONS (admin)
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_notifications(
  p_token text, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(n)), '[]')
  from (
    select n.*, p.full_name as user_name, p.email as user_email
    from public.notifications n left join public.profiles p on p.id = n.user_id
    order by n.created_at desc limit p_limit offset p_offset
  ) n into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_send_notification(
  p_token text, p_user_id uuid, p_title text, p_message text, p_type text default 'system'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_notif public.notifications%rowtype;
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  insert into public.notifications (user_id, title, message, type)
  values (p_user_id, p_title, p_message, p_type) returning * into v_notif;
  perform public.log_audit(p_token, 'SEND', 'notification', v_notif.id::text, null, to_jsonb(v_notif));
  return to_jsonb(v_notif);
end;
$$;

create or replace function public.admin_send_global_notification(
  p_token text, p_title text, p_message text, p_type text default 'system'
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  insert into public.notifications (user_id, title, message, type, is_global)
  values (null, p_title, p_message, p_type, true);
  perform public.log_audit(p_token, 'SEND_GLOBAL', 'notification', null, null,
    jsonb_build_object('title', p_title, 'message', p_message, 'type', p_type));
end;
$$;

create or replace function public.admin_delete_notification(p_token text, p_notif_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(n) into v_old from public.notifications n where id = p_notif_id;
  delete from public.notifications where id = p_notif_id;
  perform public.log_audit(p_token, 'DELETE', 'notification', p_notif_id::text, v_old, null);
end;
$$;

-- ---------------------------------------------------------------------------
-- AUDIT LOGS
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_audit_logs(
  p_token text, p_search text default '', p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'audit.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(row_to_jsonb(a)), '[]')
  from (
    select a.*, au.full_name as admin_name
    from public.audit_logs a left join public.admin_users au on au.id = a.admin_id
    where (p_search = '' or a.action ilike '%' || p_search || '%' or a.resource ilike '%' || p_search || '%'
           or a.admin_email ilike '%' || p_search || '%' or a.resource_id ilike '%' || p_search || '%')
    order by a.created_at desc limit p_limit offset p_offset
  ) a into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

-- ---------------------------------------------------------------------------
-- ADMIN USER MANAGEMENT
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_admins(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'admins.manage') then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', au.id, 'email', au.email, 'full_name', au.full_name,
      'status', au.status, 'role', coalesce(ar.name, 'admin'),
      'created_at', au.created_at
    ) order by au.created_at), '[]')
    from public.admin_users au left join public.admin_roles ar on ar.id = au.role_id
  );
end;
$$;

create or replace function public.admin_create_admin(
  p_token text, p_email text, p_password text, p_full_name text, p_role_name text default 'support', p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_role uuid; v_admin public.admin_users%rowtype;
begin
  if not public.admin_can(p_token, 'admins.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select id into v_role from public.admin_roles where name = p_role_name;
  if not found then
    raise exception 'ROLE_NOT_FOUND';
  end if;
  insert into public.admin_users (email, password_hash, full_name, role_id, status)
  values (lower(p_email), public.admin_hash_password(p_password), p_full_name, v_role, p_status)
  returning * into v_admin;
  perform public.log_audit(p_token, 'CREATE', 'admin_user', v_admin.id::text, null, to_jsonb(v_admin));
  return to_jsonb(v_admin);
end;
$$;

create or replace function public.admin_update_admin(
  p_token text, p_admin_id uuid, p_full_name text default null, p_role_name text default null,
  p_status text default null, p_password text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb; v_role uuid; v_admin public.admin_users%rowtype;
begin
  if not public.admin_can(p_token, 'admins.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(au) into v_old from public.admin_users au where id = p_admin_id;
  if not found then
    raise exception 'ADMIN_NOT_FOUND';
  end if;
  if p_role_name is not null then
    select id into v_role from public.admin_roles where name = p_role_name;
    if not found then
      raise exception 'ROLE_NOT_FOUND';
    end if;
  end if;
  update public.admin_users set
    full_name = coalesce(p_full_name, full_name),
    role_id = coalesce(v_role, role_id),
    status = coalesce(p_status, status),
    password_hash = case when p_password is not null and p_password <> '' then public.admin_hash_password(p_password) else password_hash end,
    updated_at = now()
  where id = p_admin_id returning * into v_admin;
  perform public.log_audit(p_token, 'UPDATE', 'admin_user', p_admin_id::text, v_old, to_jsonb(v_admin));
  return to_jsonb(v_admin);
end;
$$;

-- ---------------------------------------------------------------------------
-- SYSTEM SETTINGS
-- ---------------------------------------------------------------------------
create or replace function public.admin_get_settings(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'settings.view') then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select coalesce(jsonb_object_agg(key, value), '{}') from public.system_settings
  );
end;
$$;

create or replace function public.admin_update_setting(p_token text, p_key text, p_value jsonb)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'settings.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select value into v_old from public.system_settings where key = p_key;
  insert into public.system_settings (key, value, updated_at)
  values (p_key, p_value, now())
  on conflict (key) do update set value = p_value, updated_at = now();
  perform public.log_audit(p_token, 'UPDATE_SETTING', 'setting', p_key, v_old, p_value);
end;
$$;

-- Grant execute to anon/authenticated so the frontend can call RPCs.
grant execute on function public.admin_login, public.admin_logout, public.admin_validate,
  public.admin_from_token, public.admin_can, public.admin_hash_password, public.log_audit,
  public.admin_get_stats, public.admin_list_users, public.admin_get_user, public.admin_create_user,
  public.admin_update_user, public.admin_suspend_user, public.admin_activate_user, public.admin_delete_user,
  public.admin_list_accounts, public.admin_create_account, public.admin_update_account, public.admin_change_account_status,
  public.admin_list_transactions, public.admin_create_transaction, public.admin_update_transaction_status, public.admin_reverse_transaction,
  public.admin_list_local_transfers, public.admin_list_intl_transfers, public.admin_update_local_transfer, public.admin_update_intl_transfer,
  public.admin_list_deposits, public.admin_update_deposit,
  public.admin_list_cards, public.admin_create_card, public.admin_update_card,
  public.admin_list_currencies, public.admin_create_currency, public.admin_update_currency, public.admin_delete_currency, public.admin_set_exchange_rate,
  public.admin_list_loan_products, public.admin_create_loan_product, public.admin_update_loan_product, public.admin_delete_loan_product,
  public.admin_list_loan_applications, public.admin_update_loan_application, public.admin_list_loan_repayments,
  public.admin_list_notifications, public.admin_send_notification, public.admin_send_global_notification, public.admin_delete_notification,
  public.admin_list_audit_logs,
  public.admin_list_admins, public.admin_create_admin, public.admin_update_admin,
  public.admin_get_settings, public.admin_update_setting,
  public.generate_reference, public.notify_user, public.apply_balance_change, public.record_transaction,
  public.create_local_transfer, public.create_currency_swap, public.pay_loan_repayment
to anon, authenticated;

grant usage on schema public to anon, authenticated;
-- ===========================================================================
-- >>> 007_triggers.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 007
-- Triggers

-- New auth user -> profile
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- New profile -> default account + welcome notification + base currency default
create or replace function public.handle_new_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account_id uuid;
  v_base text;
begin
  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then
    v_base := 'USD';
  end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency)
  values (
    new.id,
    '48' || lpad(floor(random() * 100000000000000000)::bigint::text, 14, '0'),
    new.full_name,
    'checking',
    v_base
  )
  on conflict do nothing
  returning id into v_account_id;

  if found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_account_id, 0, 0, v_base)
    on conflict (account_id) do nothing;

    insert into public.notifications (user_id, title, message, type)
    values (new.id, 'Welcome to MeridianTrustRegion',
      'Your account has been created. Explore your dashboard to get started.', 'account');
  end if;

  return new;
end;
$$;

drop trigger if exists on_profile_created on public.profiles;
create trigger on_profile_created
  after insert on public.profiles
  for each row execute procedure public.handle_new_profile();

-- Mark overdue repayments
create or replace function public.mark_overdue_repayments()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.loan_repayments
    set status = 'overdue', updated_at = now()
    where status = 'scheduled' and due_date < current_date;
end;
$$;

-- updated_at triggers
create trigger touch_profiles_updated       before update on public.profiles             for each row execute procedure public.touch_updated_at();
create trigger touch_accounts_updated       before update on public.accounts             for each row execute procedure public.touch_updated_at();
create trigger touch_tx_updated             before update on public.transactions         for each row execute procedure public.touch_updated_at();
create trigger touch_local_updated          before update on public.local_transfers      for each row execute procedure public.touch_updated_at();
create trigger touch_intl_updated           before update on public.international_transfers for each row execute procedure public.touch_updated_at();
create trigger touch_cards_updated          before update on public.cards                for each row execute procedure public.touch_updated_at();
create trigger touch_deposits_updated       before update on public.deposits             for each row execute procedure public.touch_updated_at();
create trigger touch_swaps_updated          before update on public.currency_swaps       for each row execute procedure public.touch_updated_at();
create trigger touch_loans_updated          before update on public.loan_applications    for each row execute procedure public.touch_updated_at();
create trigger touch_repay_updated          before update on public.loan_repayments      for each row execute procedure public.touch_updated_at();
create trigger touch_admin_updated          before update on public.admin_users           for each row execute procedure public.touch_updated_at();
-- ===========================================================================
-- >>> 008_international_transfer.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 008
-- Additional customer-facing financial functions

-- ---------------------------------------------------------------------------
-- INTERNATIONAL TRANSFER (atomic)
--   Validates account + balance, charges SWIFT fee, debits account, records
--   the transfer + transaction and notifies the customer.
-- ---------------------------------------------------------------------------
create or replace function public.create_international_transfer(
  p_user_id uuid,
  p_from_account_id uuid,
  p_recipient_name text,
  p_recipient_bank text,
  p_recipient_account_number text,
  p_swift_code text,
  p_recipient_country text,
  p_amount numeric,
  p_currency text,
  p_purpose text default null
)
returns public.international_transfers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_rate numeric;
  v_xfer public.international_transfers;
  v_name text;
begin
  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- fee from settings (default $15)
  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_rate := 1;
  -- FX rate when converting from account currency to destination currency
  select rate into v_rate from public.exchange_rates
    where base_currency = p_currency and quote_currency = p_currency; -- identity

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), p_currency);

  insert into public.international_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_bank, recipient_account_number,
    swift_code, recipient_country, purpose, amount, currency, exchange_rate, fee,
    estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_user_id, p_from_account_id, p_recipient_name, p_recipient_bank,
    p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose, p_amount, p_currency,
    v_rate, v_fee, now() + interval '2 days', 'processing', null
  ) returning * into v_xfer;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'international_transfer', 'debit', p_amount, p_currency,
    'processing', coalesce(p_purpose, 'International transfer'),
    v_name, p_recipient_name || ' (' || p_recipient_country || ')', v_fee, v_xfer.id
  );

  perform public.notify_user(p_user_id,
    'International transfer submitted',
    'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' has been submitted. Ref: ' || v_xfer.reference || '.',
    'transfer');

  return v_xfer;
end;
$$;

grant execute on function public.create_international_transfer to anon, authenticated;
-- ===========================================================================
-- >>> 009_profile_extras.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 009
-- Profile extras + storage bucket for avatars

alter table public.profiles
  add column if not exists notification_prefs jsonb not null default
    '{"transfers": true, "deposits": true, "loans": true, "cards": true, "swaps": true, "security": true, "marketing": false}';

-- Avatar storage bucket (public read, owner write)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create policy "avatars_public_read" on storage.objects
  for select using (bucket_id = 'avatars');
create policy "avatars_owner_write" on storage.objects
  for insert with check (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]);
create policy "avatars_owner_update" on storage.objects
  for update using (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]);
create policy "avatars_owner_delete" on storage.objects
  for delete using (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]);
-- ===========================================================================
-- >>> 010_bootstrap.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 010
-- Bootstrap reference data (base infrastructure, NOT demo data).
-- Required for real user signup: handle_new_profile() creates a default
-- USD account, which needs at least one base currency to exist.
-- Safe to run more than once (idempotent: on conflict do nothing).

-- ---------------------------------------------------------------------------
-- Currencies
-- ---------------------------------------------------------------------------
insert into public.currencies (code, name, symbol, is_base, enabled) values
  ('USD', 'US Dollar',     '$',  true,  true),
  ('EUR', 'Euro',          '€',  false, true),
  ('GBP', 'British Pound', '£',  false, true),
  ('NGN', 'Nigerian Naira','₦',  false, true),
  ('CAD', 'Canadian Dollar','C$', false, true)
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- Exchange rates (base -> quote)
-- ---------------------------------------------------------------------------
insert into public.exchange_rates (base_currency, quote_currency, rate, fee_percent) values
  ('USD', 'EUR', 0.9200, 0.50),
  ('USD', 'GBP', 0.7900, 0.50),
  ('USD', 'NGN', 1580.00, 1.00),
  ('USD', 'CAD', 1.3700, 0.50),
  ('EUR', 'USD', 1.0870, 0.50),
  ('GBP', 'USD', 1.2660, 0.50),
  ('NGN', 'USD', 0.00063, 1.00),
  ('CAD', 'USD', 0.7300, 0.50)
on conflict (base_currency, quote_currency) do nothing;

-- ---------------------------------------------------------------------------
-- Loan products
-- ---------------------------------------------------------------------------
insert into public.loan_products (name, description, min_amount, max_amount, interest_rate, term_months, enabled) values
  ('Personal Loan', 'Flexible personal loan for your everyday needs.', 500, 50000, 5.50, 12, true),
  ('Auto Loan', 'Finance your next vehicle with competitive rates.', 2000, 80000, 4.75, 60, true),
  ('Home Improvement', 'Upgrade and renovate your home.', 5000, 200000, 4.25, 84, true),
  ('Business Loan', 'Working capital to grow your business.', 10000, 500000, 6.25, 48, true);

-- ---------------------------------------------------------------------------
-- Admin roles
-- ---------------------------------------------------------------------------
insert into public.admin_roles (name, permissions) values
  ('super_admin', array[
    'dashboard','users.view','users.manage','accounts.view','accounts.manage',
    'transactions.view','transactions.manage','transfers.view','transfers.manage',
    'deposits.view','deposits.manage','cards.view','cards.manage',
    'currencies.view','currencies.manage','loans.view','loans.manage',
    'notifications.view','notifications.manage','audit.view','settings.view',
    'settings.manage','admins.manage'
  ]),
  ('admin', array[
    'dashboard','users.view','users.manage','accounts.view','accounts.manage',
    'transactions.view','transactions.manage','transfers.view','transfers.manage',
    'deposits.view','deposits.manage','cards.view','cards.manage',
    'currencies.view','currencies.manage','loans.view','loans.manage',
    'notifications.view','notifications.manage','audit.view','settings.view'
  ])
on conflict (name) do nothing;

-- ---------------------------------------------------------------------------
-- System settings
-- ---------------------------------------------------------------------------
insert into public.system_settings (key, value, description) values
  ('bank_name', '"MeridianTrustRegion"', 'Institution display name'),
  ('currency', '"USD"', 'Default currency code'),
  ('local_transfer_fee', '0', 'Flat local transfer fee'),
  ('intl_transfer_fee', '15', 'Flat international transfer fee'),
  ('swap_fee_percent', '0.5', 'Default currency swap fee percentage'),
  ('maintenance_mode', 'false', 'Maintenance mode flag')
on conflict (key) do nothing;
-- ===========================================================================
-- >>> 011_platform_fixes.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 011
-- Platform correctness fixes + feature completion
--  1. row_to_jsonb() does not exist -> replaced with to_jsonb() in 11 admin functions.
--  2. admin_create_transaction called record_transaction() missing sender/recipient.
--  3. admin_list_loan_repayments referenced invalid r.due_date alias.
--  4. admin_get_user missing local/international transfers (used by customer detail tab).
--  5. New admin_get_chart_data() for the admin dashboard charts (RLS-safe).
--  6. create_currency_swap: fee-inclusive balance check + guaranteed destination credit.
--  7. Luhn-valid card number generation for admin_create_card.
--  8. Security: internal SECURITY DEFINER helpers + admin_hash_password revoked from anon/auth.
--  9. system_settings readable by authenticated users (intl fee preview).
-- 10. Loan repayments auto-marked overdue.
-- Safe on a fresh database: all statements are idempotent create/replace/grant/revoke.

-- ---------------------------------------------------------------------------
-- 1. record_transaction: give sender/recipient defaults so 8-arg callers work
-- ---------------------------------------------------------------------------
create or replace function public.record_transaction(
  p_user_id uuid,
  p_account_id uuid,
  p_type text,
  p_direction text,
  p_amount numeric,
  p_currency text,
  p_status text,
  p_description text,
  p_sender text default null,
  p_recipient text default null,
  p_fee numeric default 0,
  p_related_id uuid default null
)
returns public.transactions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tx public.transactions;
begin
  insert into public.transactions (
    reference, user_id, account_id, type, direction, amount, currency, status,
    description, sender, recipient, fee, related_id
  ) values (
    public.generate_reference('MTR'), p_user_id, p_account_id, p_type, p_direction,
    p_amount, p_currency, p_status, p_description, p_sender, p_recipient, p_fee, p_related_id
  )
  returning * into v_tx;
  return v_tx;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. row_to_jsonb -> to_jsonb fixes (admin list functions)
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_users(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select p.*,
      (select count(*) from public.accounts a where a.user_id = p.id) as account_count,
      (select coalesce(sum(b.ledger_balance), 0) from public.account_balances b
        join public.accounts a on a.id = b.account_id where a.user_id = p.id) as total_balance
    from public.profiles p
    where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or p.status = p_status)
    order by p.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object(
    'rows', v_rows,
    'total', (select count(*) from public.profiles p
      where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
        and (p_status is null or p.status = p_status))
  );
end;
$$;

create or replace function public.admin_list_accounts(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_currency text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'accounts.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select a.*, p.full_name as owner_name, p.email as owner_email,
      (select b.available_balance from public.account_balances b where b.account_id = a.id) as available_balance,
      (select b.ledger_balance from public.account_balances b where b.account_id = a.id) as ledger_balance
    from public.accounts a
    join public.profiles p on p.id = a.user_id
    where (p_search = '' or a.account_number ilike '%' || p_search || '%' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or a.status = p_status)
      and (p_currency is null or a.currency = p_currency)
    order by a.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_transactions(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_type text default null,
  p_currency text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transactions.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.transactions t
    left join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%'
           or t.recipient ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
      and (p_type is null or t.type = p_type)
      and (p_currency is null or t.currency = p_currency)
    order by t.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_local_transfers(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.local_transfers t join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%' or t.recipient_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
    order by t.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_intl_transfers(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select t.*, p.full_name as user_name, p.email as user_email
    from public.international_transfers t join public.profiles p on p.id = t.user_id
    where (p_search = '' or t.reference ilike '%' || p_search || '%' or t.recipient_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or t.status = p_status)
    order by t.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_deposits(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'deposits.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select d.*, p.full_name as user_name, p.email as user_email
    from public.deposits d join public.profiles p on p.id = d.user_id
    where (p_search = '' or d.reference ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or d.status = p_status)
    order by d.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_cards(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'cards.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select c.*, p.full_name as user_name, p.email as user_email
    from public.cards c join public.profiles p on p.id = c.user_id
    where (p_search = '' or c.masked_number ilike '%' || p_search || '%' or c.card_holder ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or c.status = p_status)
    order by c.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_loan_applications(
  p_token text, p_search text default '', p_status text default null, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select la.*, p.full_name as user_name, p.email as user_email, lp.name as product_name
    from public.loan_applications la
    join public.profiles p on p.id = la.user_id
    join public.loan_products lp on lp.id = la.product_id
    where (p_search = '' or la.reference ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or la.status = p_status)
    order by la.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_loan_repayments(
  p_token text, p_loan_id uuid default null, p_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select coalesce(jsonb_agg(to_jsonb(u) order by u.due_date), '[]')
    from (
      select r.*, la.reference as loan_reference, p.full_name as user_name, p.email as user_email
      from public.loan_repayments r
      join public.loan_applications la on la.id = r.loan_application_id
      join public.profiles p on p.id = r.user_id
      where (p_loan_id is null or r.loan_application_id = p_loan_id)
        and (p_status is null or r.status = p_status)
    ) u
  );
end;
$$;

create or replace function public.admin_list_notifications(
  p_token text, p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(n)), '[]')
  from (
    select n.*, p.full_name as user_name, p.email as user_email
    from public.notifications n left join public.profiles p on p.id = n.user_id
    order by n.created_at desc limit p_limit offset p_offset
  ) n into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_list_audit_logs(
  p_token text, p_search text default '', p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'audit.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(a)), '[]')
  from (
    select a.*, au.full_name as admin_name
    from public.audit_logs a left join public.admin_users au on au.id = a.admin_id
    where (p_search = '' or a.action ilike '%' || p_search || '%' or a.resource ilike '%' || p_search || '%'
           or a.admin_email ilike '%' || p_search || '%' or a.resource_id ilike '%' || p_search || '%')
    order by a.created_at desc limit p_limit offset p_offset
  ) a into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. admin_create_transaction: pass meaningful sender/recipient
-- ---------------------------------------------------------------------------
create or replace function public.admin_create_transaction(
  p_token text,
  p_user_id uuid,
  p_account_id uuid,
  p_type text,
  p_direction text,
  p_amount numeric,
  p_currency text default null,
  p_description text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_tx public.transactions;
  v_name text;
  v_account_currency text;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;

  -- Auto-detect currency from the account if not provided
  if p_currency is null then
    select currency into v_account_currency from public.accounts where id = p_account_id;
    if not found then
      raise exception 'ACCOUNT_NOT_FOUND';
    end if;
    p_currency := v_account_currency;
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;
  v_tx := public.record_transaction(
    p_user_id,
    p_account_id,
    p_type,
    p_direction,
    p_amount,
    p_currency,
    'completed',
    p_description,
    case when p_direction = 'credit' then 'MeridianTrustRegion' else coalesce(v_name, 'Customer') end,
    case when p_direction = 'credit' then coalesce(v_name, 'Customer') else 'MeridianTrustRegion' end,
    0,
    null
  );
  if p_direction = 'credit' then
    perform public.apply_balance_change(p_account_id, p_amount, p_currency);
    perform public.notify_user(p_user_id, 'Credit received',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency || ' credited to your account.', 'account');
  elsif p_direction = 'debit' then
    perform public.apply_balance_change(p_account_id, -p_amount, p_currency);
    perform public.notify_user(p_user_id, 'Debit applied',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency || ' debited from your account.', 'account');
  end if;
  perform public.log_audit(p_token, 'CREATE', 'transaction', v_tx.id::text, null, to_jsonb(v_tx));
  return to_jsonb(v_tx);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. admin_get_user: include local + international transfers for the customer tab
-- ---------------------------------------------------------------------------
create or replace function public.admin_get_user(p_token text, p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user jsonb;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select jsonb_build_object(
    'profile', to_jsonb(p),
    'accounts', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from public.accounts a where a.user_id = p_user_id),
    'transactions', (select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc), '[]') from public.transactions t where t.user_id = p_user_id limit 50),
    'cards', (select coalesce(jsonb_agg(to_jsonb(c)), '[]') from public.cards c where c.user_id = p_user_id),
    'deposits', (select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at desc), '[]') from public.deposits d where d.user_id = p_user_id limit 50),
    'swaps', (select coalesce(jsonb_agg(to_jsonb(s) order by s.created_at desc), '[]') from public.currency_swaps s where s.user_id = p_user_id limit 50),
    'loans', (select coalesce(jsonb_agg(to_jsonb(l) order by l.created_at desc), '[]') from public.loan_applications l where l.user_id = p_user_id limit 50),
    'local_transfers', (select coalesce(jsonb_agg(to_jsonb(lt) order by lt.created_at desc), '[]') from public.local_transfers lt where lt.user_id = p_user_id limit 50),
    'international_transfers', (select coalesce(jsonb_agg(to_jsonb(ix) order by ix.created_at desc), '[]') from public.international_transfers ix where ix.user_id = p_user_id limit 50),
    'notifications', (select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at desc), '[]') from public.notifications n where n.user_id = p_user_id limit 20)
  ) into v_user
  from public.profiles p where p.id = p_user_id;
  return v_user;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. admin_get_chart_data: last-6-months volume + status breakdown (RLS-safe)
-- ---------------------------------------------------------------------------
create or replace function public.admin_get_chart_data(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_result jsonb;
begin
  if not public.admin_can(p_token, 'dashboard') then
    raise exception 'FORBIDDEN';
  end if;
  select jsonb_build_object(
    'months', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'month', to_char(m, 'Mon'),
        'credits', coalesce((select sum(t.amount) from public.transactions t
          where t.status = 'completed' and t.direction = 'credit'
            and date_trunc('month', t.created_at) = m), 0),
        'debits', coalesce((select sum(t.amount) from public.transactions t
          where t.status = 'completed' and t.direction = 'debit'
            and date_trunc('month', t.created_at) = m), 0)
      )), '[]')
      from generate_series(
        date_trunc('month', now()) - interval '5 months',
        date_trunc('month', now()),
        interval '1 month'
      ) as m
    ),
    'status_breakdown', (
      select coalesce(jsonb_object_agg(t.status, t.cnt), '{}')
      from (select status, count(*) as cnt from public.transactions group by status) t
    )
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Card number generation (Luhn-valid, brand-prefixed, collision-safe)
-- ---------------------------------------------------------------------------
create or replace function public.generate_card_number(p_brand text default 'visa')
returns text
language plpgsql
set search_path = public
as $$
declare
  v_prefix text := case when p_brand = 'mastercard' then '5' else '4' end;
  v_rest text;
  v_num text;
  v_sum int;
  v_i int;
  v_d int;
  v_check int;
begin
  loop
    v_rest := '';
    for v_i in 1..14 loop
      v_rest := v_rest || floor(random() * 10)::int::text;
    end loop;
    v_num := v_prefix || v_rest;
    v_sum := 0;
    for v_i in 1..15 loop
      v_d := substr(v_num, v_i, 1)::int;
      if (v_i % 2) = 1 then
        v_d := v_d * 2;
        if v_d > 9 then v_d := v_d - 9; end if;
      end if;
      v_sum := v_sum + v_d;
    end loop;
    v_check := (10 - (v_sum % 10)) % 10;
    v_num := v_num || v_check::text;
    exit when not exists (select 1 from public.cards where card_number = v_num);
  end loop;
  return v_num;
end;
$$;

create or replace function public.admin_create_card(
  p_token text,
  p_user_id uuid,
  p_account_id uuid,
  p_card_type text,
  p_card_brand text,
  p_expiry_month int,
  p_expiry_year int,
  p_spending_limit numeric,
  p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_number text;
  v_masked text;
  v_card public.cards%rowtype;
  v_name text;
begin
  if not public.admin_can(p_token, 'cards.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select full_name into v_name from public.profiles where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  v_number := public.generate_card_number(p_card_brand);
  v_masked := substr(v_number, 1, 4) || ' •••• •••• ' || substr(v_number, 13, 4);

  insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type, card_brand,
    expiry_month, expiry_year, cvv, spending_limit, status)
  values (p_user_id, p_account_id, v_number, v_masked, v_name, p_card_type, p_card_brand,
    p_expiry_month, p_expiry_year, lpad(floor(random()*900+100)::int::text,3,'0'), p_spending_limit, p_status)
  returning * into v_card;

  perform public.notify_user(p_user_id, 'Card issued',
    'A new ' || p_card_type || ' ' || p_card_brand || ' card ending in ' || substr(v_number, 13, 4) || ' was issued.', 'card');
  perform public.log_audit(p_token, 'CREATE', 'card', v_card.id::text, null, jsonb_build_object('masked_number', v_masked, 'card_type', p_card_type, 'card_brand', p_card_brand));
  return jsonb_build_object('id', v_card.id, 'masked_number', v_masked, 'status', v_card.status);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Account number generation (collision-safe) + currency swap money safety
-- ---------------------------------------------------------------------------
create or replace function public.apply_balance_change(
  p_account_id uuid,
  p_delta numeric,
  p_currency text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
begin
  select * into v_account from public.accounts where id = p_account_id for update;
  if not found then
    raise exception 'ACCOUNT_NOT_FOUND';
  end if;
  if v_account.currency <> p_currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  -- Read the current balance first so we can raise a friendly error instead of
  -- tripping the CHECK constraint. NOTE: an "insert ... on conflict do update"
  -- would evaluate available_balance >= 0 against the raw VALUES tuple (the delta
  -- alone), so negative deltas always failed even with sufficient funds.
  select available_balance into v_balance from public.account_balances
    where account_id = p_account_id for update;
  if v_balance is null then
    v_balance := 0;
  end if;
  if (v_balance + p_delta) < 0 then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  update public.account_balances
    set available_balance = available_balance + p_delta,
        ledger_balance     = ledger_balance + p_delta,
        updated_at         = now()
    where account_id = p_account_id;
  if not found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (p_account_id, p_delta, p_delta, p_currency)
    on conflict (account_id) do update
      set available_balance = account_balances.available_balance + excluded.available_balance,
          ledger_balance     = account_balances.ledger_balance + excluded.ledger_balance,
          updated_at         = now();
  end if;
end;
$$;

create or replace function public.generate_account_number()
returns text
language plpgsql
set search_path = public
as $$
declare v_num text;
begin
  loop
    v_num := '48' || lpad(floor(random() * 100000000000000)::bigint::text, 14, '0');
    exit when not exists (select 1 from public.accounts where account_number = v_num);
  end loop;
  return v_num;
end;
$$;

create or replace function public.create_currency_swap(
  p_user_id uuid,
  p_account_id uuid,
  p_from_currency text,
  p_to_currency text,
  p_from_amount numeric
)
returns public.currency_swaps
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rate numeric;
  v_fee_pct numeric;
  v_fee numeric;
  v_to_amount numeric;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_swap public.currency_swaps;
  v_name text;
  v_dest_id uuid;
begin
  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_from_currency = p_to_currency then
    raise exception 'SAME_CURRENCY';
  end if;

  select rate, fee_percent into v_rate, v_fee_pct
    from public.exchange_rates
    where base_currency = p_from_currency and quote_currency = p_to_currency;
  if not found then
    raise exception 'RATE_NOT_AVAILABLE';
  end if;

  v_fee := round(p_from_amount * coalesce(v_fee_pct, 0) / 100, 2);

  select available_balance into v_balance from public.account_balances where account_id = p_account_id;
  if v_balance is null or v_balance < (p_from_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_to_amount := round((p_from_amount - v_fee) * v_rate, 2);

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_account_id, -(p_from_amount + v_fee), p_from_currency);

  insert into public.currency_swaps (
    reference, user_id, account_id, from_currency, to_currency, from_amount, to_amount,
    rate, fee, status
  ) values (
    public.generate_reference('SW'), p_user_id, p_account_id, p_from_currency, p_to_currency,
    p_from_amount, v_to_amount, v_rate, v_fee, 'completed'
  ) returning * into v_swap;

  perform public.record_transaction(
    p_user_id, p_account_id, 'currency_swap', 'debit', p_from_amount, p_from_currency,
    'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
    v_name, p_from_currency || ' -> ' || p_to_currency, v_fee, v_swap.id
  );

  perform public.notify_user(p_user_id,
    'Currency swap completed',
    'Swapped ' || to_char(p_from_amount, 'FM9,999,999,990.00') || ' ' || p_from_currency ||
    ' to ' || to_char(v_to_amount, 'FM9,999,999,990.00') || ' ' || p_to_currency || '.',
    'swap');

  -- Guarantee the converted funds are never lost: use an existing destination
  -- account or create one for the customer.
  select id into v_dest_id from public.accounts
    where user_id = p_user_id and currency = p_to_currency and status = 'active'
    order by created_at limit 1;
  if not found then
    insert into public.accounts (user_id, account_number, account_name, account_type, currency, status)
    values (p_user_id, public.generate_account_number(), coalesce(v_name, ''), 'checking', p_to_currency, 'active')
    returning id into v_dest_id;
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_dest_id, 0, 0, p_to_currency);
  end if;

  perform public.apply_balance_change(v_dest_id, v_to_amount, p_to_currency);
  perform public.record_transaction(
    p_user_id, v_dest_id, 'currency_swap', 'credit', v_to_amount, p_to_currency,
    'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
    p_from_currency || ' -> ' || p_to_currency, v_name, 0, v_swap.id
  );

  return v_swap;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Security hardening: revoke internal SECURITY DEFINER helpers + hash fn
--    (must also revoke from PUBLIC, which holds default EXECUTE on functions)
-- ---------------------------------------------------------------------------
revoke execute on function public.apply_balance_change(uuid, numeric, text) from public, anon, authenticated;
revoke execute on function public.record_transaction(uuid, uuid, text, text, numeric, text, text, text, text, text, numeric, uuid) from public, anon, authenticated;
revoke execute on function public.notify_user(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.generate_reference(text) from public, anon, authenticated;
revoke execute on function public.admin_hash_password(text) from public, anon, authenticated;
revoke execute on function public.generate_card_number(text) from public, anon, authenticated;
revoke execute on function public.generate_account_number() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 9. system_settings: allow authenticated clients to read config (intl fee preview)
-- ---------------------------------------------------------------------------
drop policy if exists "system_settings_no_access" on public.system_settings;
drop policy if exists "system_settings_select_auth" on public.system_settings;
create policy "system_settings_select_auth" on public.system_settings
  for select using (auth.role() = 'authenticated');

-- ---------------------------------------------------------------------------
-- 10. Loan repayments auto-marked overdue (row-level, recursion-safe)
-- ---------------------------------------------------------------------------
create or replace function public.refresh_repayment_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'scheduled' and new.due_date < current_date then
    new.status := 'overdue';
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists refresh_repayment_status_tg on public.loan_repayments;
create trigger refresh_repayment_status_tg
  before insert or update on public.loan_repayments
  for each row execute procedure public.refresh_repayment_status();

-- ---------------------------------------------------------------------------
-- Grants for new/changed customer + admin functions
-- ---------------------------------------------------------------------------
grant execute on function public.create_currency_swap(uuid, uuid, text, text, numeric) to anon, authenticated;
grant execute on function public.admin_get_chart_data(text) to anon, authenticated;
-- ===========================================================================
-- >>> 012_pin_security.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 012
-- 4-digit customer security PIN
--  1. customer_pins table (bcrypt hash + failed-attempt lockout). No grants
--     and no RLS policies -> invisible and unmodifiable via the client API.
--  2. Internal hash/verify helpers (SECURITY DEFINER, revoked from clients).
--  3. Customer RPCs: set_customer_pin (setup/change), customer_verify_pin (login),
--     customer_has_pin (app-shell guard).
--  4. Signup: handle_new_user stores the hashed PIN from raw_user_meta_data.pin.
--  5. Every customer money-movement RPC now takes p_pin (backend-enforced) and
--     requires p_user_id to match auth.uid() (closes spoofed-user gap).
--  6. Deposit + loan-application creation converted to PIN-enforced RPCs.
--  7. Revokes/grants.

-- ---------------------------------------------------------------------------
-- 1. customer_pins (secret hash table)
-- ---------------------------------------------------------------------------
create table if not exists public.customer_pins (
  user_id         uuid primary key references public.profiles (id) on delete cascade,
  pin_hash        text not null,
  failed_attempts integer not null default 0,
  locked_until    timestamptz,
  updated_at      timestamptz not null default now()
);

alter table public.customer_pins enable row level security;
-- No policies and no grants: only SECURITY DEFINER functions (owner) can touch it.
-- Supabase's default ACLs grant anon/authenticated table privileges automatically,
-- so revoke them explicitly (RLS also blocks every row/policy-less access).
revoke all on table public.customer_pins from anon, authenticated, service_role;
comment on table public.customer_pins is 'Hashed 4-digit customer PIN. Not directly accessible via the API.';

-- ---------------------------------------------------------------------------
-- 2. Internal hash + verify helpers (with committed lockout)
-- ---------------------------------------------------------------------------
create or replace function public.hash_customer_pin(p_pin text)
returns text
language sql
security definer
set search_path = public, extensions
as $$
  select crypt(p_pin, gen_salt('bf', 10));
$$;

-- Returns a status string; never raises for wrong/locked so the failed-attempt
-- counter and lock timestamp COMMIT with the calling statement (an exception
-- inside the same transaction would roll them back and defeat the lockout).
--   'ok'            -> correct PIN (attempts reset)
--   'invalid'       -> wrong PIN (attempt counter advanced / lock applied)
--   'invalid_format'-> PIN not exactly 4 digits
--   'not_set'       -> no PIN row
--   'locked'        -> locked_until is in the future
create or replace function public.verify_customer_pin(
  p_user_id uuid,
  p_pin     text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_rec public.customer_pins%rowtype;
  v_ok   boolean;
  v_fail integer;
begin
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    return 'invalid_format';
  end if;

  select * into v_rec from public.customer_pins where user_id = p_user_id;
  if not found then
    return 'not_set';
  end if;

  -- An expired lock yields a fresh window of attempts.
  if v_rec.locked_until is not null and v_rec.locked_until <= now() then
    v_rec.failed_attempts := 0;
    v_rec.locked_until    := null;
  end if;
  if v_rec.locked_until is not null then
    return 'locked';
  end if;

  v_ok := crypt(p_pin, v_rec.pin_hash) = v_rec.pin_hash;
  if v_ok then
    update public.customer_pins
      set failed_attempts = 0, locked_until = null, updated_at = now()
      where user_id = p_user_id;
    return 'ok';
  end if;

  v_fail := v_rec.failed_attempts + 1;
  if v_fail >= 5 then
    update public.customer_pins
      set failed_attempts = 0, locked_until = now() + interval '15 minutes', updated_at = now()
      where user_id = p_user_id;
  else
    update public.customer_pins
      set failed_attempts = v_fail, updated_at = now()
      where user_id = p_user_id;
  end if;
  return 'invalid';
end;
$$;

-- Raise the correct exception for a PIN that must be satisfied (money RPCs).
create or replace function public.require_customer_pin(
  p_user_id uuid,
  p_pin     text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_status text := public.verify_customer_pin(p_user_id, p_pin);
begin
  if v_status = 'locked' then
    raise exception 'PIN_LOCKED';
  elsif v_status = 'not_set' then
    raise exception 'PIN_NOT_SET';
  elsif v_status <> 'ok' then
    raise exception 'INVALID_PIN';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Customer-facing PIN RPCs
-- ---------------------------------------------------------------------------
create or replace function public.set_customer_pin(
  p_pin         text,
  p_current_pin text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'UNAUTHORIZED';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'INVALID_PIN_FORMAT';
  end if;
  if not exists (select 1 from public.profiles where id = v_uid) then
    raise exception 'USER_NOT_FOUND';
  end if;

  -- Changing an existing PIN requires the current PIN (first-time setup does not).
  if exists (select 1 from public.customer_pins where user_id = v_uid) then
    if p_current_pin is null or public.verify_customer_pin(v_uid, p_current_pin) <> 'ok' then
      raise exception 'INVALID_PIN';
    end if;
  end if;

  insert into public.customer_pins (user_id, pin_hash, failed_attempts, locked_until, updated_at)
  values (v_uid, public.hash_customer_pin(p_pin), 0, null, now())
  on conflict (user_id) do update
    set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, updated_at = now();
end;
$$;

-- Login / sensitive-op gate. Returns a JSON status (never raises except for
-- unauthenticated callers) so the counter commits and the UI can act on it.
create or replace function public.customer_verify_pin(p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid      uuid := auth.uid();
  v_status   text;
  v_attempts int;
  v_locked   timestamptz;
begin
  if v_uid is null then
    raise exception 'UNAUTHORIZED';
  end if;
  v_status := public.verify_customer_pin(v_uid, p_pin);
  select failed_attempts, locked_until into v_attempts, v_locked
    from public.customer_pins where user_id = v_uid;
  return jsonb_build_object(
    'status', v_status,
    'attempts_left', greatest(0, 5 - coalesce(v_attempts, 0)),
    'locked_until', to_char(v_locked, 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

create or replace function public.customer_has_pin()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (select 1 from public.customer_pins where user_id = auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- 4. Signup: store hashed PIN from raw_user_meta_data.pin
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin text := new.raw_user_meta_data ->> 'pin';
begin
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;

  if v_pin is not null and v_pin ~ '^[0-9]{4}$' then
    insert into public.customer_pins (user_id, pin_hash, updated_at)
    values (new.id, public.hash_customer_pin(v_pin), now())
    on conflict (user_id) do update
      set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, updated_at = now();
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Money-movement RPCs: add p_pin + enforce auth.uid() ownership
-- ---------------------------------------------------------------------------
drop function if exists public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid);
create or replace function public.create_local_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_account_number text,
  p_recipient_bank        text,
  p_amount                numeric,
  p_currency              text,
  p_description           text,
  p_internal_recipient    uuid default null,
  p_pin                   text default null
)
returns public.local_transfers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_transfer public.local_transfers;
  v_sender_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances
    where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_sender_name from public.profiles where id = p_user_id;

  v_fee := 0;

  perform public.apply_balance_change(p_from_account_id, -p_amount, p_currency);

  insert into public.local_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_account_number,
    recipient_bank, amount, currency, fee, description, status, completed_at
  ) values (
    public.generate_reference('LT'), p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_account_number, p_recipient_bank, p_amount, p_currency, v_fee,
    p_description, 'completed', now()
  ) returning * into v_transfer;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'local_transfer', 'debit', p_amount, p_currency,
    'completed', coalesce(p_description, 'Local transfer'),
    v_sender_name, p_recipient_name, v_fee, v_transfer.id
  );

  if p_internal_recipient is not null then
    declare
      v_dest public.accounts%rowtype;
    begin
      select * into v_dest from public.accounts
        where user_id = p_internal_recipient and currency = p_currency
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_dest.id, p_amount, p_currency);
        perform public.record_transaction(
          p_internal_recipient, v_dest.id, 'local_transfer', 'credit', p_amount, p_currency,
          'completed', 'Incoming local transfer', p_recipient_name, v_sender_name, 0, v_transfer.id
        );
        perform public.notify_user(p_internal_recipient,
          'Transfer received',
          'You received ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
          ' from ' || coalesce(v_sender_name, 'a customer') || '.',
          'transfer');
      end if;
    end;
  end if;

  perform public.notify_user(p_user_id,
    'Transfer completed',
    'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' was completed. Ref: ' || v_transfer.reference || '.',
    'transfer');

  return v_transfer;
end;
$$;

drop function if exists public.create_currency_swap(uuid, uuid, text, text, numeric);
create or replace function public.create_currency_swap(
  p_user_id       uuid,
  p_account_id    uuid,
  p_from_currency text,
  p_to_currency   text,
  p_from_amount   numeric,
  p_pin           text default null
)
returns public.currency_swaps
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rate numeric;
  v_fee_pct numeric;
  v_fee numeric;
  v_to_amount numeric;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_swap public.currency_swaps;
  v_name text;
  v_dest_id uuid;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_from_currency = p_to_currency then
    raise exception 'SAME_CURRENCY';
  end if;

  select rate, fee_percent into v_rate, v_fee_pct
    from public.exchange_rates
    where base_currency = p_from_currency and quote_currency = p_to_currency;
  if not found then
    raise exception 'RATE_NOT_AVAILABLE';
  end if;

  v_fee := round(p_from_amount * coalesce(v_fee_pct, 0) / 100, 2);

  select available_balance into v_balance from public.account_balances where account_id = p_account_id;
  if v_balance is null or v_balance < (p_from_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_to_amount := round((p_from_amount - v_fee) * v_rate, 2);

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_account_id, -(p_from_amount + v_fee), p_from_currency);

  insert into public.currency_swaps (
    reference, user_id, account_id, from_currency, to_currency, from_amount, to_amount,
    rate, fee, status
  ) values (
    public.generate_reference('SW'), p_user_id, p_account_id, p_from_currency, p_to_currency,
    p_from_amount, v_to_amount, v_rate, v_fee, 'completed'
  ) returning * into v_swap;

  perform public.record_transaction(
    p_user_id, p_account_id, 'currency_swap', 'debit', p_from_amount, p_from_currency,
    'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
    v_name, p_from_currency || ' -> ' || p_to_currency, v_fee, v_swap.id
  );

  perform public.notify_user(p_user_id,
    'Currency swap completed',
    'Swapped ' || to_char(p_from_amount, 'FM9,999,999,990.00') || ' ' || p_from_currency ||
    ' to ' || to_char(v_to_amount, 'FM9,999,999,990.00') || ' ' || p_to_currency || '.',
    'swap');

  select id into v_dest_id from public.accounts
    where user_id = p_user_id and currency = p_to_currency and status = 'active'
    order by created_at limit 1;
  if not found then
    insert into public.accounts (user_id, account_number, account_name, account_type, currency, status)
    values (p_user_id, public.generate_account_number(), coalesce(v_name, ''), 'checking', p_to_currency, 'active')
    returning id into v_dest_id;
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_dest_id, 0, 0, p_to_currency);
  end if;

  perform public.apply_balance_change(v_dest_id, v_to_amount, p_to_currency);
  perform public.record_transaction(
    p_user_id, v_dest_id, 'currency_swap', 'credit', v_to_amount, p_to_currency,
    'completed', 'Currency swap ' || p_from_currency || ' to ' || p_to_currency,
    p_from_currency || ' -> ' || p_to_currency, v_name, 0, v_swap.id
  );

  return v_swap;
end;
$$;

drop function if exists public.pay_loan_repayment(uuid, uuid, uuid);
create or replace function public.pay_loan_repayment(
  p_user_id       uuid,
  p_repayment_id  uuid,
  p_account_id    uuid,
  p_pin           text default null
)
returns public.loan_repayments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_repayment public.loan_repayments%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_repayment from public.loan_repayments
    where id = p_repayment_id and user_id = p_user_id and status = 'scheduled' for update;
  if not found then
    raise exception 'REPAYMENT_NOT_FOUND';
  end if;

  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_account_id;
  if v_balance is null or v_balance < v_repayment.amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  perform public.apply_balance_change(p_account_id, -v_repayment.amount, v_repayment.currency);

  update public.loan_repayments
    set status = 'paid', paid_at = now(), reference = public.generate_reference('RP'),
        account_id = p_account_id
    where id = v_repayment.id
    returning * into v_repayment;

  perform public.record_transaction(
    p_user_id, p_account_id, 'loan_repayment', 'debit', v_repayment.amount, v_repayment.currency,
    'completed', 'Loan repayment', 'MeridianTrustRegion',
    coalesce((select name from public.loan_products lp
      join public.loan_applications la on la.product_id = lp.id
      where la.id = v_repayment.loan_application_id), 'Loan repayment'),
    0, v_repayment.loan_application_id
  );

  update public.loan_applications set status = 'completed'
    where id = v_repayment.loan_application_id
      and not exists (
        select 1 from public.loan_repayments lr
        where lr.loan_application_id = v_repayment.loan_application_id and lr.status <> 'paid'
      );

  return v_repayment;
end;
$$;

drop function if exists public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text);
create or replace function public.create_international_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_bank        text,
  p_recipient_account_number text,
  p_swift_code            text,
  p_recipient_country     text,
  p_amount                numeric,
  p_currency              text,
  p_purpose               text default null,
  p_pin                   text default null
)
returns public.international_transfers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_rate numeric;
  v_xfer public.international_transfers;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_rate := 1;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), p_currency);

  insert into public.international_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_bank, recipient_account_number,
    swift_code, recipient_country, purpose, amount, currency, exchange_rate, fee,
    estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_user_id, p_from_account_id, p_recipient_name, p_recipient_bank,
    p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose, p_amount, p_currency,
    v_rate, v_fee, now() + interval '2 days', 'processing', null
  ) returning * into v_xfer;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'international_transfer', 'debit', p_amount, p_currency,
    'processing', coalesce(p_purpose, 'International transfer'),
    v_name, p_recipient_name || ' (' || p_recipient_country || ')', v_fee, v_xfer.id
  );

  perform public.notify_user(p_user_id,
    'International transfer submitted',
    'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' has been submitted. Ref: ' || v_xfer.reference || '.',
    'transfer');

  return v_xfer;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Deposit + loan-application creation (PIN-enforced RPCs)
-- ---------------------------------------------------------------------------
create or replace function public.create_customer_deposit(
  p_user_id    uuid,
  p_account_id uuid,
  p_amount     numeric,
  p_currency   text,
  p_method     text,
  p_note       text default null,
  p_pin        text default null
)
returns public.deposits
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_deposit public.deposits;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active';
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_method is null or p_method not in ('cash', 'bank_transfer', 'cheque', 'card', 'online') then
    raise exception 'INVALID_METHOD';
  end if;

  insert into public.deposits (reference, user_id, account_id, amount, currency, method, note, status)
  values (
    public.generate_reference('DEP'), p_user_id, p_account_id, p_amount, p_currency, p_method,
    p_note, 'pending'
  ) returning * into v_deposit;

  perform public.notify_user(p_user_id,
    'Deposit submitted',
    'Your deposit request of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' was submitted for review. Ref: ' || v_deposit.reference || '.',
    'deposit');

  return v_deposit;
end;
$$;

create or replace function public.submit_loan_application(
  p_user_id      uuid,
  p_product_id   uuid,
  p_amount       numeric,
  p_term_months  int,
  p_purpose      text default null,
  p_pin          text default null
)
returns public.loan_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  v_product public.loan_products%rowtype;
  v_rate numeric;
  v_monthly numeric;
  v_loan public.loan_applications;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_product from public.loan_products where id = p_product_id and enabled = true;
  if not found then
    raise exception 'PRODUCT_NOT_FOUND';
  end if;

  if p_amount is null or p_amount < v_product.min_amount or p_amount > v_product.max_amount then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_term_months is null or p_term_months <= 0 then
    raise exception 'INVALID_TERM';
  end if;

  v_rate := v_product.interest_rate;
  if v_rate = 0 then
    v_monthly := p_amount / p_term_months;
  else
    v_monthly := p_amount * (v_rate / 100 / 12) /
      (1 - power(1 + (v_rate / 100 / 12), -p_term_months));
  end if;

  insert into public.loan_applications (
    reference, user_id, product_id, amount, currency, term_months, interest_rate,
    monthly_payment, purpose, status
  ) values (
    public.generate_reference('LN'), p_user_id, p_product_id, p_amount, 'USD',
    p_term_months, v_rate, round(v_monthly, 2), p_purpose, 'pending'
  ) returning * into v_loan;

  return v_loan;
end;
$$;

-- Card control RPCs (PIN-enforced, ownership-checked)
create or replace function public.customer_freeze_card(
  p_user_id uuid,
  p_card_id uuid,
  p_pin     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card public.cards%rowtype;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_card from public.cards where id = p_card_id and user_id = p_user_id for update;
  if not found then
    raise exception 'CARD_NOT_FOUND';
  end if;

  update public.cards set status = 'frozen', updated_at = now() where id = p_card_id;
  perform public.notify_user(p_user_id, 'Card frozen',
    'Your card ending ' || right(v_card.masked_number, 4) || ' has been frozen.', 'card');
end;
$$;

create or replace function public.customer_unfreeze_card(
  p_user_id uuid,
  p_card_id uuid,
  p_pin     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card public.cards%rowtype;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_card from public.cards where id = p_card_id and user_id = p_user_id for update;
  if not found then
    raise exception 'CARD_NOT_FOUND';
  end if;

  update public.cards set status = 'active', updated_at = now() where id = p_card_id;
  perform public.notify_user(p_user_id, 'Card unfrozen',
    'Your card ending ' || right(v_card.masked_number, 4) || ' is active again.', 'card');
end;
$$;

create or replace function public.customer_set_card_limit(
  p_user_id uuid,
  p_card_id uuid,
  p_limit   numeric,
  p_pin     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card public.cards%rowtype;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  if p_limit is null or p_limit < 0 then
    raise exception 'INVALID_LIMIT';
  end if;

  select * into v_card from public.cards where id = p_card_id and user_id = p_user_id for update;
  if not found then
    raise exception 'CARD_NOT_FOUND';
  end if;

  update public.cards set spending_limit = p_limit, updated_at = now() where id = p_card_id;
  perform public.notify_user(p_user_id, 'Card limit updated',
    'Your card ending ' || right(v_card.masked_number, 4) || ' spending limit is now ' ||
    to_char(p_limit, 'FM9,999,999,990.00') || '.', 'card');
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Revokes + grants
-- ---------------------------------------------------------------------------
revoke execute on function public.hash_customer_pin(text) from public, anon, authenticated;
revoke execute on function public.verify_customer_pin(uuid, text) from public, anon, authenticated;
revoke execute on function public.require_customer_pin(uuid, text) from public, anon, authenticated;

grant execute on function public.set_customer_pin(text, text) to anon, authenticated;
grant execute on function public.customer_verify_pin(text) to anon, authenticated;
grant execute on function public.customer_has_pin() to anon, authenticated;

grant execute on function public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text) to anon, authenticated;
grant execute on function public.create_currency_swap(uuid, uuid, text, text, numeric, text) to anon, authenticated;
grant execute on function public.pay_loan_repayment(uuid, uuid, uuid, text) to anon, authenticated;
grant execute on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text) to anon, authenticated;
grant execute on function public.create_customer_deposit(uuid, uuid, numeric, text, text, text, text) to anon, authenticated;
grant execute on function public.submit_loan_application(uuid, uuid, numeric, integer, text, text) to anon, authenticated;
grant execute on function public.customer_freeze_card(uuid, uuid, text) to anon, authenticated;
grant execute on function public.customer_unfreeze_card(uuid, uuid, text) to anon, authenticated;
grant execute on function public.customer_set_card_limit(uuid, uuid, numeric, text) to anon, authenticated;
-- ===========================================================================
-- >>> 013_auto_card_on_signup.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 013
-- Auto-issue a default card for every new account created at signup so the
-- Cards section is never empty after registration.

-- handle_new_profile already runs on every profile insert (which every signup
-- and every admin-created user triggers). Extend it to also issue a default
-- debit card linked to the freshly created account. The whole block runs in
-- the same transaction as the auth.users insert, so if card creation ever
-- fails the entire signup rolls back - no account without a card, and no
-- partial profile/account/card state.
create or replace function public.handle_new_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account_id uuid;
  v_base text;
  v_card_number text;
  v_card_brand text;
  v_masked text;
  v_holder text;
  v_exp_month int;
  v_exp_year int;
begin
  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then
    v_base := 'USD';
  end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency)
  values (
    new.id,
    '48' || lpad(floor(random() * 100000000000000000)::bigint::text, 14, '0'),
    new.full_name,
    'checking',
    v_base
  )
  on conflict do nothing
  returning id into v_account_id;

  if found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_account_id, 0, 0, v_base)
    on conflict (account_id) do nothing;

    -- Auto-issue a default debit card for the new account. The number is
    -- Luhn-valid and uniqueness-checked inside generate_card_number.
    v_card_brand := 'mastercard';
    v_card_number := public.generate_card_number(v_card_brand);
    v_masked := substr(v_card_number, 1, 4) || ' •••• •••• ' || substr(v_card_number, 13, 4);
    v_holder := coalesce(nullif(new.full_name, ''), 'Card Holder');
    v_exp_month := extract(month from now())::int;
    v_exp_year := (extract(year from now())::int) + 4;

    insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type,
      card_brand, expiry_month, expiry_year, cvv, spending_limit, status)
    values (new.id, v_account_id, v_card_number, v_masked, v_holder, 'debit', v_card_brand,
      v_exp_month, v_exp_year, lpad(floor(random() * 900 + 100)::int::text, 3, '0'), 10000, 'active');

    insert into public.notifications (user_id, title, message, type)
    values (new.id, 'Your card is ready',
      'A debit ' || v_card_brand || ' card ending in ' || substr(v_card_number, 13, 4) ||
      ' was issued to your account.', 'card');

    insert into public.notifications (user_id, title, message, type)
    values (new.id, 'Welcome to MeridianTrustRegion',
      'Your account has been created. Explore your dashboard to get started.', 'account');
  end if;

  return new;
end;
$$;

-- Backfill: give every existing profile without a card a default card too
-- (idempotent). Uses the base account so the card is linked to the primary
-- checking account, mirroring what new signups receive.
with gen as (
  select
    p.id        as user_id,
    a.id        as account_id,
    public.generate_card_number('mastercard') as card_number,
    coalesce(nullif(p.full_name, ''), 'Card Holder') as holder
  from public.profiles p
  join lateral (
    select a.id from public.accounts a where a.user_id = p.id order by a.created_at limit 1
  ) a on true
  where not exists (select 1 from public.cards c where c.user_id = p.id)
)
insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type,
  card_brand, expiry_month, expiry_year, cvv, spending_limit, status)
select
  user_id,
  account_id,
  card_number,
  substr(card_number, 1, 4) || ' •••• •••• ' || substr(card_number, 13, 4),
  holder,
  'debit',
  'mastercard',
  extract(month from now())::int,
  (extract(year from now())::int) + 4,
  lpad(floor(random() * 900 + 100)::int::text, 3, '0'),
  10000,
  'active'
from gen;
-- ===========================================================================
-- >>> 014_card_brand_mastercard.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 014
-- Auto-issued cards default to the mastercard brand (dark card face) instead of
-- visa (blue card face).

create or replace function public.handle_new_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account_id uuid;
  v_base text;
  v_card_number text;
  v_card_brand text;
  v_masked text;
  v_holder text;
  v_exp_month int;
  v_exp_year int;
begin
  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then
    v_base := 'USD';
  end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency)
  values (
    new.id,
    '48' || lpad(floor(random() * 100000000000000000)::bigint::text, 14, '0'),
    new.full_name,
    'checking',
    v_base
  )
  on conflict do nothing
  returning id into v_account_id;

  if found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_account_id, 0, 0, v_base)
    on conflict (account_id) do nothing;

    -- Auto-issue a default debit card for the new account. The number is
    -- Luhn-valid and uniqueness-checked inside generate_card_number.
    v_card_brand := 'mastercard';
    v_card_number := public.generate_card_number(v_card_brand);
    v_masked := substr(v_card_number, 1, 4) || ' •••• •••• ' || substr(v_card_number, 13, 4);
    v_holder := coalesce(nullif(new.full_name, ''), 'Card Holder');
    v_exp_month := extract(month from now())::int;
    v_exp_year := (extract(year from now())::int) + 4;

    insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type,
      card_brand, expiry_month, expiry_year, cvv, spending_limit, status)
    values (new.id, v_account_id, v_card_number, v_masked, v_holder, 'debit', v_card_brand,
      v_exp_month, v_exp_year, lpad(floor(random() * 900 + 100)::int::text, 3, '0'), 10000, 'active');

    insert into public.notifications (user_id, title, message, type)
    values (new.id, 'Your card is ready',
      'A debit ' || v_card_brand || ' card ending in ' || substr(v_card_number, 13, 4) ||
      ' was issued to your account.', 'card');

    insert into public.notifications (user_id, title, message, type)
    values (new.id, 'Welcome to MeridianTrustRegion',
      'Your account has been created. Explore your dashboard to get started.', 'account');
  end if;

  return new;
end;
$$;

-- Restyle cards that were auto-issued by migration 013's backfill (the user's
-- only card, debit, visa) to mastercard so they match the new default color.
update public.cards c
  set card_brand = 'mastercard', updated_at = now()
where c.card_brand = 'visa'
  and c.card_type = 'debit'
  and (select count(*) from public.cards c2 where c2.user_id = c.user_id) = 1;
-- ===========================================================================
-- >>> 015_verification_schema.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 015
-- Admin-controlled verification workflow for cryptocurrency withdrawals and
-- international transfers, plus per-customer outgoing-transfer restrictions.

-- ---------------------------------------------------------------------------
-- 1. Expand transfer status vocabularies
-- ---------------------------------------------------------------------------
alter table public.international_transfers drop constraint if exists international_transfers_status_check;
alter table public.international_transfers
  add constraint international_transfers_status_check check (status in (
    'pending', 'awaiting_admin_verification', 'processing', 'completed',
    'failed', 'cancelled', 'rejected', 'reversed'
  ));

alter table public.transactions drop constraint if exists transactions_status_check;
alter table public.transactions
  add constraint transactions_status_check check (status in (
    'pending', 'awaiting_admin_verification', 'processing', 'completed',
    'failed', 'cancelled', 'rejected', 'reversed'
  ));

-- ---------------------------------------------------------------------------
-- 2. Idempotency key for international transfers (prevents duplicate submits)
-- ---------------------------------------------------------------------------
alter table public.international_transfers add column if not exists request_id text;
create unique index if not exists uq_intl_transfer_request
  on public.international_transfers (user_id, request_id) where request_id is not null;

-- ---------------------------------------------------------------------------
-- 3. Per-customer outgoing transfer restriction
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists outgoing_transfers_enabled boolean not null default true;
alter table public.profiles
  add column if not exists outgoing_transfers_disabled_reason text;

-- ---------------------------------------------------------------------------
-- 4. Supported crypto assets (asset + network pairs)
-- ---------------------------------------------------------------------------
create table public.crypto_assets (
    asset         text not null,
    network       text not null,
    asset_label   text not null,
    network_label text not null,
    is_enabled    boolean not null default true,
    min_amount    numeric(20, 8) not null default 0,
    max_amount    numeric(20, 8) not null default 1000,
    rate_usd      numeric(20, 8) not null default 1,
    updated_at    timestamptz not null default now(),
    primary key (asset, network)
);

alter table public.crypto_assets enable row level security;
create policy "crypto_assets_select_all" on public.crypto_assets
  for select using (true);

insert into public.crypto_assets (asset, network, asset_label, network_label, is_enabled, min_amount, max_amount, rate_usd) values
  ('BTC',  'bitcoin', 'Bitcoin',    'Bitcoin (BTC)',              true, 0.0001, 5.0,   60000.0),
  ('ETH',  'erc20',   'Ethereum',   'Ethereum (ETH) · ERC-20',    true, 0.001,  50.0,  3000.0),
  ('USDT', 'trc20',   'Tether',     'Tether (USDT) · TRC-20',     true, 1,      20000, 1.0),
  ('USDT', 'erc20',   'Tether',     'Tether (USDT) · ERC-20',     true, 1,      20000, 1.0)
on conflict (asset, network) do nothing;

-- ---------------------------------------------------------------------------
-- 5. Cryptocurrency withdrawals
-- ---------------------------------------------------------------------------
create table public.crypto_withdrawals (
    id              uuid primary key default gen_random_uuid(),
    reference       text not null unique,
    request_id      text,
    user_id         uuid not null references public.profiles (id) on delete cascade,
    from_account_id uuid not null references public.accounts (id),
    asset           text not null,
    network         text not null,
    wallet_address  text not null,
    amount          numeric(20, 8) not null check (amount > 0),
    amount_fiat     numeric(20, 2) not null,
    currency        text not null references public.currencies (code),
    rate            numeric(20, 8) not null default 1,
    fee             numeric(20, 2) not null default 0,
    status          text not null default 'pending' check (status in (
                      'pending', 'awaiting_admin_verification', 'processing',
                      'completed', 'failed', 'cancelled', 'rejected', 'reversed'
                    )),
    completed_at    timestamptz,
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now()
);

create unique index if not exists uq_crypto_withdrawal_request
  on public.crypto_withdrawals (user_id, request_id) where request_id is not null;
create index if not exists idx_crypto_wd_user  on public.crypto_withdrawals (user_id);
create index if not exists idx_crypto_wd_status on public.crypto_withdrawals (status);

alter table public.crypto_withdrawals enable row level security;
create policy "crypto_wd_select_own" on public.crypto_withdrawals
  for select using (auth.uid() = user_id);
create policy "crypto_wd_insert_own" on public.crypto_withdrawals
  for insert with check (auth.uid() = user_id);

create trigger touch_crypto_wd_updated before update on public.crypto_withdrawals
  for each row execute procedure public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- 6. Transfer verification codes (hashed, short-lived, single-use)
-- ---------------------------------------------------------------------------
create table public.transfer_verification_codes (
    id           uuid primary key default gen_random_uuid(),
    transfer_type text not null check (transfer_type in ('international_transfer', 'crypto_withdrawal')),
    transfer_id  uuid not null,
    user_id      uuid not null references public.profiles (id) on delete cascade,
    code_hash    text not null,
    code_prefix  text not null,
    expires_at   timestamptz not null,
    max_attempts int not null default 3,
    attempts     int not null default 0,
    status       text not null default 'active' check (status in ('active', 'used', 'revoked', 'expired')),
    used_at      timestamptz,
    created_by   uuid references public.admin_users (id),
    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

create index if not exists idx_vcode_transfer on public.transfer_verification_codes (transfer_type, transfer_id);
create index if not exists idx_vcode_user on public.transfer_verification_codes (user_id);

-- Backend-only: no client policies.
alter table public.transfer_verification_codes enable row level security;
revoke all on table public.transfer_verification_codes from anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. Transfer verification attempt history (for admins + audit)
-- ---------------------------------------------------------------------------
create table public.transfer_verification_logs (
    id           uuid primary key default gen_random_uuid(),
    transfer_type text not null,
    transfer_id  uuid not null,
    code_id      uuid,
    user_id      uuid references public.profiles (id) on delete cascade,
    result       text not null,
    attempts     int not null default 1,
    created_at   timestamptz not null default now()
);

create index if not exists idx_vlog_transfer on public.transfer_verification_logs (transfer_type, transfer_id);

alter table public.transfer_verification_logs enable row level security;
revoke all on table public.transfer_verification_logs from anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 8. Permissions + roles
-- ---------------------------------------------------------------------------
update public.admin_roles
  set permissions = permissions || array['verifications.view', 'verifications.manage']
where name in ('super_admin', 'admin')
  and not (permissions @> array['verifications.manage']);

-- ---------------------------------------------------------------------------
-- 9. System settings
-- ---------------------------------------------------------------------------
insert into public.system_settings (key, value, description) values
  ('crypto_withdrawal_fee', '1.00', 'Flat cryptocurrency withdrawal fee'),
  ('verification_code_ttl_minutes', '30', 'Lifetime of a transfer verification code in minutes'),
  ('verification_code_max_attempts', '3', 'Maximum attempts before a verification code is invalidated')
on conflict (key) do nothing;
-- ===========================================================================
-- >>> 016_verification_functions.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 016
-- RPCs for the admin-controlled verification workflow: transfer creation,
-- code generation/verification, admin review, and outgoing-transfer controls.

-- ---------------------------------------------------------------------------
-- Internal helpers (revoked from clients at the bottom)
-- ---------------------------------------------------------------------------

-- Secure, unambiguous verification code (no 0/O/1/I).
create or replace function public.generate_verification_code()
returns text
language plpgsql
volatile
set search_path = public, extensions
as $$
declare
  v_chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text := '';
begin
  for v_i in 1..8 loop
    v_code := v_code || substr(v_chars, (get_byte(gen_random_bytes(1), 0) % 32) + 1, 1);
  end loop;
  return v_code;
end;
$$;

-- Hash a code for storage (codes are high-entropy + short-lived, SHA-256 is fine).
create or replace function public.hash_verification_code(p_code text)
returns text
language sql
stable
set search_path = public, extensions
as $$
  select encode(digest(trim(p_code)::bytea, 'sha256'), 'hex');
$$;

-- Raise if outgoing transfers are disabled for the customer.
create or replace function public.require_outgoing_transfers(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enabled boolean;
begin
  select outgoing_transfers_enabled into v_enabled from public.profiles where id = p_user_id;
  if v_enabled is not true then
    raise exception 'OUTGOING_TRANSFERS_DISABLED';
  end if;
end;
$$;

-- Record a verification attempt (success or failure) for audit/history.
create or replace function public.log_verification_attempt(
  p_transfer_type text,
  p_transfer_id uuid,
  p_code_id uuid,
  p_user_id uuid,
  p_result text,
  p_attempts int
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.transfer_verification_logs (transfer_type, transfer_id, code_id, user_id, result, attempts)
  values (p_transfer_type, p_transfer_id, p_code_id, p_user_id, p_result, p_attempts);
end;
$$;

-- ---------------------------------------------------------------------------
-- Customer: create cryptocurrency withdrawal (awaiting admin verification)
-- ---------------------------------------------------------------------------
create or replace function public.create_crypto_withdrawal(
  p_user_id         uuid,
  p_from_account_id uuid,
  p_asset           text,
  p_network         text,
  p_wallet_address  text,
  p_amount          numeric,
  p_pin             text default null,
  p_request_id      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_base text;
  v_asset public.crypto_assets%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_amount_fiat numeric;
  v_wd public.crypto_withdrawals;
  v_created boolean := true;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then v_base := 'USD'; end if;

  select * into v_asset from public.crypto_assets
    where asset = p_asset and network = p_network and is_enabled;
  if not found then
    raise exception 'ASSET_NOT_SUPPORTED';
  end if;
  if p_amount is null or p_amount < v_asset.min_amount or p_amount > v_asset.max_amount then
    raise exception 'ASSET_LIMIT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_base then
    raise exception 'CRYPTO_REQUIRES_BASE_CURRENCY';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 1) into v_fee
    from public.system_settings where key = 'crypto_withdrawal_fee';
  if v_fee is null then v_fee := 1; end if;

  v_amount_fiat := round(p_amount * v_asset.rate_usd, 2);
  if v_balance < (v_amount_fiat + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  insert into public.crypto_withdrawals (
    reference, request_id, user_id, from_account_id, asset, network, wallet_address,
    amount, amount_fiat, currency, rate, fee, status, completed_at
  ) values (
    public.generate_reference('CW'), p_request_id, p_user_id, p_from_account_id, p_asset, p_network,
    p_wallet_address, p_amount, v_amount_fiat, v_base, v_asset.rate_usd, v_fee,
    'awaiting_admin_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.crypto_withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.notify_user(p_user_id,
      'Crypto withdrawal submitted',
      'Your withdrawal of ' || p_amount || ' ' || p_asset || ' to ' || p_wallet_address ||
      ' was received and is awaiting administrative verification. Ref: ' || v_wd.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_wd.id, 'reference', v_wd.reference, 'status', v_wd.status,
    'created', v_created, 'amount', p_amount, 'asset', p_asset,
    'amount_fiat', v_amount_fiat, 'currency', v_base, 'fee', v_fee
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Customer: create international transfer (awaiting admin verification)
-- ---------------------------------------------------------------------------
drop function if exists public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text);
create or replace function public.create_international_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_bank        text,
  p_recipient_account_number text,
  p_swift_code            text,
  p_recipient_country     text,
  p_amount                numeric,
  p_currency              text,
  p_purpose               text default null,
  p_pin                   text default null,
  p_request_id            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_xfer public.international_transfers;
  v_created boolean := true;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  insert into public.international_transfers (
    reference, request_id, user_id, from_account_id, recipient_name, recipient_bank,
    recipient_account_number, swift_code, recipient_country, purpose, amount, currency,
    exchange_rate, fee, estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_request_id, p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_bank, p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose,
    p_amount, p_currency, 1, v_fee, now() + interval '2 days', 'awaiting_admin_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_xfer;

  if not found then
    select * into v_xfer from public.international_transfers
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.notify_user(p_user_id,
      'International transfer submitted',
      'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
      ' to ' || p_recipient_name || ' was received and is awaiting administrative verification. Ref: ' ||
      v_xfer.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_xfer.id, 'reference', v_xfer.reference, 'status', v_xfer.status,
    'created', v_created, 'amount', p_amount, 'currency', p_currency, 'fee', v_fee
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Customer: verify a transfer with the admin-issued one-time code
-- Returns a status jsonb instead of raising, so failed attempts persist and
-- the attempts counter commits even though the client sees an error.
-- ---------------------------------------------------------------------------
create or replace function public.customer_verify_transfer(
  p_transfer_type text,
  p_transfer_id   uuid,
  p_code          text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transfer_verification_codes%rowtype;
  v_hash text;
  v_fail integer;
  v_ref text;
  v_xfer public.international_transfers%rowtype;
  v_wd public.crypto_withdrawals%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_name text;
begin
  if p_transfer_type not in ('international_transfer', 'crypto_withdrawal') then
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  if p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  else
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_code from public.transfer_verification_codes
    where transfer_type = p_transfer_type and transfer_id = p_transfer_id and user_id = v_uid
    order by created_at desc limit 1
    for update;

  if not found then
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, null, v_uid, 'no_code', 0);
    return jsonb_build_object('status', 'no_code');
  end if;

  -- Exhausted attempts invalidates the code (before expiry is even checked).
  if v_code.status = 'active' and v_code.attempts >= v_code.max_attempts then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_code.max_attempts);
    return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
  end if;

  if v_code.status = 'used' then
    return jsonb_build_object('status', 'used');
  end if;
  if v_code.status = 'revoked' then
    return jsonb_build_object('status', 'revoked');
  end if;
  if v_code.status = 'expired' then
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.expires_at <= now() then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'expired', v_code.attempts);
    return jsonb_build_object('status', 'expired');
  end if;

  v_hash := public.hash_verification_code(p_code);
  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transfer_verification_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    if v_fail >= v_code.max_attempts then
      update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_fail);
      return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
    else
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'invalid_code', v_fail);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  -- Correct code: mark the code used and advance the transfer to processing.
  -- Funds are deducted NOW - never before verification completes.
  update public.transfer_verification_codes set status = 'used', used_at = now(), updated_at = now() where id = v_code.id;

  if p_transfer_type = 'international_transfer' then
    select * into v_xfer from public.international_transfers where id = p_transfer_id for update;
    select * into v_account from public.accounts where id = v_xfer.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_xfer.amount + v_xfer.fee) then
      update public.international_transfers set status = 'failed', updated_at = now() where id = v_xfer.id;
      perform public.notify_user(v_uid, 'International transfer failed',
        'Transfer ' || v_xfer.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'failed_insufficient_funds', v_code.attempts + 1);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_xfer.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_xfer.amount + v_xfer.fee), v_account.currency);
    update public.international_transfers set status = 'processing', updated_at = now() where id = v_xfer.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'international_transfer', 'debit', v_xfer.amount, v_account.currency,
      'processing', coalesce(v_xfer.purpose, 'International transfer'), v_name,
      v_xfer.recipient_name || ' (' || v_xfer.recipient_country || ')', v_xfer.fee, v_xfer.id);
    perform public.notify_user(v_uid, 'International transfer verified',
      'Transfer ' || v_xfer.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_xfer.reference;
  else
    select * into v_wd from public.crypto_withdrawals where id = p_transfer_id for update;
    select * into v_account from public.accounts where id = v_wd.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_wd.amount_fiat + v_wd.fee) then
      update public.crypto_withdrawals set status = 'failed', updated_at = now() where id = v_wd.id;
      perform public.notify_user(v_uid, 'Crypto withdrawal failed',
        'Withdrawal ' || v_wd.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'failed_insufficient_funds', v_code.attempts + 1);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_wd.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_wd.amount_fiat + v_wd.fee), v_account.currency);
    update public.crypto_withdrawals set status = 'processing', updated_at = now() where id = v_wd.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'withdrawal', 'debit', v_wd.amount_fiat, v_account.currency,
      'processing', 'Crypto withdrawal ' || v_wd.amount || ' ' || v_wd.asset, v_name,
      v_wd.wallet_address, v_wd.fee, v_wd.id);
    perform public.notify_user(v_uid, 'Crypto withdrawal verified',
      'Withdrawal ' || v_wd.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_wd.reference;
  end if;

  perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'success', v_code.attempts + 1);
  return jsonb_build_object('status', 'ok', 'reference', v_ref, 'transfer_id', p_transfer_id::text);
end;
$$;

-- ---------------------------------------------------------------------------
-- Customer: read-only verification status (never exposes the code itself)
-- ---------------------------------------------------------------------------
create or replace function public.customer_transfer_verification_status(
  p_transfer_type text,
  p_transfer_id   uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transfer_verification_codes%rowtype;
begin
  if p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  elsif p_transfer_type = 'crypto_withdrawal' then
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  else
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_code from public.transfer_verification_codes
    where transfer_type = p_transfer_type and transfer_id = p_transfer_id and user_id = v_uid
    order by created_at desc limit 1;

  if not found then
    return jsonb_build_object('status', 'none');
  end if;
  return jsonb_build_object(
    'status', v_code.status,
    'code_issued', v_code.status in ('active', 'used', 'revoked', 'expired'),
    'attempts_left', greatest(0, v_code.max_attempts - v_code.attempts),
    'expires_at', v_code.expires_at,
    'code_prefix', v_code.code_prefix
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: pending verifications
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_transfer_verifications(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_intl jsonb;
  v_crypto jsonb;
begin
  if not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;

  select coalesce(jsonb_agg(to_jsonb(u)), '[]') into v_intl
  from (
    select t.*, 'international_transfer' as transfer_type, p.full_name as user_name, p.email as user_email,
      vc.status as code_status, vc.code_prefix as code_prefix, vc.expires_at as code_expires_at,
      vc.attempts as code_attempts, vc.max_attempts as code_max_attempts, vc.id as code_id
    from public.international_transfers t
    join public.profiles p on p.id = t.user_id
    left join lateral (
      select v.* from public.transfer_verification_codes v
      where v.transfer_type = 'international_transfer' and v.transfer_id = t.id
      order by v.created_at desc limit 1
    ) vc on true
    where t.status = 'awaiting_admin_verification'
    order by t.created_at desc
  ) u;

  select coalesce(jsonb_agg(to_jsonb(u)), '[]') into v_crypto
  from (
    select t.*, 'crypto_withdrawal' as transfer_type, p.full_name as user_name, p.email as user_email,
      vc.status as code_status, vc.code_prefix as code_prefix, vc.expires_at as code_expires_at,
      vc.attempts as code_attempts, vc.max_attempts as code_max_attempts, vc.id as code_id
    from public.crypto_withdrawals t
    join public.profiles p on p.id = t.user_id
    left join lateral (
      select v.* from public.transfer_verification_codes v
      where v.transfer_type = 'crypto_withdrawal' and v.transfer_id = t.id
      order by v.created_at desc limit 1
    ) vc on true
    where t.status = 'awaiting_admin_verification'
    order by t.created_at desc
  ) u;

  return jsonb_build_object(
    'international', v_intl,
    'crypto', v_crypto,
    'total', jsonb_array_length(v_intl) + jsonb_array_length(v_crypto)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: verification history for one transfer
-- ---------------------------------------------------------------------------
create or replace function public.admin_transfer_verification_history(
  p_token text,
  p_transfer_type text,
  p_transfer_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_transfer jsonb;
  v_codes jsonb;
  v_logs jsonb;
begin
  if not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;

  if p_transfer_type = 'international_transfer' then
    select to_jsonb(t) into v_transfer from public.international_transfers t where id = p_transfer_id;
  elsif p_transfer_type = 'crypto_withdrawal' then
    select to_jsonb(t) into v_transfer from public.crypto_withdrawals t where id = p_transfer_id;
  else
    raise exception 'INVALID_TYPE';
  end if;
  if v_transfer is null then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', v.id, 'status', v.status, 'code_prefix', v.code_prefix, 'created_at', v.created_at,
    'used_at', v.used_at, 'expires_at', v.expires_at, 'attempts', v.attempts, 'max_attempts', v.max_attempts,
    'created_by', (select au.email from public.admin_users au where au.id = v.created_by)
  ) order by v.created_at), '[]') into v_codes
  from public.transfer_verification_codes v
  where v.transfer_type = p_transfer_type and v.transfer_id = p_transfer_id;

  select coalesce(jsonb_agg(to_jsonb(l) order by l.created_at), '[]') into v_logs
  from public.transfer_verification_logs l
  where l.transfer_type = p_transfer_type and l.transfer_id = p_transfer_id;

  return jsonb_build_object('transfer', v_transfer, 'codes', v_codes, 'logs', v_logs);
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: approve (issues a single-use code) / reject a transfer
-- ---------------------------------------------------------------------------
create or replace function public.admin_approve_transfer(
  p_token text,
  p_transfer_type text,
  p_transfer_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
  v_status text;
  v_code text;
  v_hash text;
  v_prefix text;
  v_ttl_min int;
  v_max_attempts int;
  v_expires timestamptz;
  v_code_id uuid;
  v_old jsonb;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_transfer_type not in ('international_transfer', 'crypto_withdrawal') then
    raise exception 'INVALID_TYPE';
  end if;

  if p_transfer_type = 'international_transfer' then
    select status, to_jsonb(t) into v_status, v_old from public.international_transfers t where id = p_transfer_id;
  else
    select status, to_jsonb(t) into v_status, v_old from public.crypto_withdrawals t where id = p_transfer_id;
  end if;
  if v_old is null then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  if v_status <> 'awaiting_admin_verification' then
    raise exception 'TRANSFER_NOT_VERIFIABLE';
  end if;

  v_admin := public.admin_from_token(p_token);

  -- Invalidate any previously active code for this transfer (revoke before re-issue).
  update public.transfer_verification_codes
    set status = 'revoked', updated_at = now()
  where transfer_type = p_transfer_type and transfer_id = p_transfer_id and status = 'active';

  select coalesce((value::text)::int, 30) into v_ttl_min
    from public.system_settings where key = 'verification_code_ttl_minutes';
  if v_ttl_min is null then v_ttl_min := 30; end if;
  select coalesce((value::text)::int, 3) into v_max_attempts
    from public.system_settings where key = 'verification_code_max_attempts';
  if v_max_attempts is null then v_max_attempts := 3; end if;

  v_code := public.generate_verification_code();
  v_hash := public.hash_verification_code(v_code);
  v_prefix := '••••-' || right(v_code, 4);
  v_expires := now() + (v_ttl_min * interval '1 minute');

  insert into public.transfer_verification_codes (
    transfer_type, transfer_id, user_id, code_hash, code_prefix, expires_at, max_attempts, attempts, status, created_by
  )
  select p_transfer_type, p_transfer_id,
    case when p_transfer_type = 'international_transfer' then (select user_id from public.international_transfers where id = p_transfer_id)
         else (select user_id from public.crypto_withdrawals where id = p_transfer_id) end,
    v_hash, v_prefix, v_expires, v_max_attempts, 0, 'active', v_admin.id
  returning id into v_code_id;

  perform public.log_audit(p_token, 'APPROVE_TRANSFER', p_transfer_type, p_transfer_id::text, v_old,
    jsonb_build_object('status', 'approved', 'code_id', v_code_id::text));
  perform public.log_audit(p_token, 'GENERATE_CODE', 'transfer_verification_code', v_code_id::text, null,
    jsonb_build_object('transfer_type', p_transfer_type, 'transfer_id', p_transfer_id::text, 'code_prefix', v_prefix, 'expires_at', v_expires));

  -- The plaintext code is returned ONLY to the authorized admin, never stored.
  return jsonb_build_object('code', v_code, 'code_prefix', v_prefix, 'code_id', v_code_id::text, 'expires_at', v_expires);
end;
$$;

create or replace function public.admin_reject_transfer(
  p_token text,
  p_transfer_type text,
  p_transfer_id uuid,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_status text;
  v_user_id uuid;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_transfer_type not in ('international_transfer', 'crypto_withdrawal') then
    raise exception 'INVALID_TYPE';
  end if;

  if p_transfer_type = 'international_transfer' then
    select status, to_jsonb(t), t.user_id into v_status, v_old, v_user_id
      from public.international_transfers t where id = p_transfer_id for update;
  else
    select status, to_jsonb(t), t.user_id into v_status, v_old, v_user_id
      from public.crypto_withdrawals t where id = p_transfer_id for update;
  end if;
  if v_old is null then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  if v_status <> 'awaiting_admin_verification' then
    raise exception 'TRANSFER_NOT_VERIFIABLE';
  end if;

  update public.transfer_verification_codes
    set status = 'revoked', updated_at = now()
  where transfer_type = p_transfer_type and transfer_id = p_transfer_id and status = 'active';

  if p_transfer_type = 'international_transfer' then
    update public.international_transfers set status = 'rejected', updated_at = now() where id = p_transfer_id;
  else
    update public.crypto_withdrawals set status = 'rejected', updated_at = now() where id = p_transfer_id;
  end if;

  perform public.notify_user(v_user_id, 'Transfer rejected',
    'Your transfer was rejected by our verification team.' ||
    case when p_reason is not null and p_reason <> '' then ' Reason: ' || p_reason else '' end ||
    '. Contact support for details.', 'transfer');

  perform public.log_audit(p_token, 'REJECT_TRANSFER', p_transfer_type, p_transfer_id::text, v_old,
    jsonb_build_object('status', 'rejected', 'reason', coalesce(p_reason, '')));
end;
$$;

create or replace function public.admin_revoke_transfer_code(p_token text, p_code_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(v) into v_old from public.transfer_verification_codes v where id = p_code_id;
  if not found then
    raise exception 'CODE_NOT_FOUND';
  end if;
  update public.transfer_verification_codes set status = 'revoked', updated_at = now() where id = p_code_id;
  perform public.log_audit(p_token, 'REVOKE_CODE', 'transfer_verification_code', p_code_id::text, v_old,
    jsonb_build_object('status', 'revoked'));
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: complete / manage crypto withdrawal + sync intl transaction status
-- ---------------------------------------------------------------------------
create or replace function public.admin_update_crypto_withdrawal(
  p_token text,
  p_withdrawal_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_wd public.crypto_withdrawals%rowtype;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select * into v_wd from public.crypto_withdrawals where id = p_withdrawal_id for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;
  select to_jsonb(v_wd) into v_old;
  update public.crypto_withdrawals set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_withdrawal_id;
  update public.transactions set status = p_status, updated_at = now() where related_id = p_withdrawal_id;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'crypto_withdrawal', p_withdrawal_id::text, v_old,
    jsonb_build_object('status', p_status));
end;
$$;

create or replace function public.admin_update_intl_transfer(
  p_token text, p_transfer_id uuid, p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_old from public.international_transfers t where id = p_transfer_id;
  if not found then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  update public.international_transfers set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_transfer_id;
  update public.transactions set status = p_status, updated_at = now() where related_id = p_transfer_id;
  perform public.log_audit(p_token, 'UPDATE_STATUS', 'international_transfer', p_transfer_id::text, v_old, jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: outgoing-transfer restriction (account-level setting)
-- ---------------------------------------------------------------------------
create or replace function public.admin_toggle_outgoing_transfers(
  p_token text,
  p_user_id uuid,
  p_enabled boolean,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if not p_enabled and (p_reason is null or trim(p_reason) = '') then
    raise exception 'REASON_REQUIRED';
  end if;
  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;
  update public.profiles set
    outgoing_transfers_enabled = p_enabled,
    outgoing_transfers_disabled_reason = case when p_enabled then null else p_reason end,
    updated_at = now()
  where id = p_user_id;
  perform public.log_audit(p_token, 'TOGGLE_OUTGOING_TRANSFERS', 'profile', p_user_id::text, v_old,
    jsonb_build_object('outgoing_transfers_enabled', p_enabled, 'reason', case when p_enabled then null else p_reason end));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants + revokes
-- ---------------------------------------------------------------------------
revoke execute on function public.generate_verification_code() from public, anon, authenticated;
revoke execute on function public.hash_verification_code(text) from public, anon, authenticated;
revoke execute on function public.require_outgoing_transfers(uuid) from public, anon, authenticated;
revoke execute on function public.log_verification_attempt(text, uuid, uuid, uuid, text, int) from public, anon, authenticated;

grant execute on function public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text) to anon, authenticated;
grant execute on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text) to anon, authenticated;
grant execute on function public.customer_verify_transfer(text, uuid, text) to anon, authenticated;
grant execute on function public.customer_transfer_verification_status(text, uuid) to anon, authenticated;

grant execute on function public.admin_list_transfer_verifications(text) to anon, authenticated;
grant execute on function public.admin_transfer_verification_history(text, text, uuid) to anon, authenticated;
grant execute on function public.admin_approve_transfer(text, text, uuid) to anon, authenticated;
grant execute on function public.admin_reject_transfer(text, text, uuid, text) to anon, authenticated;
grant execute on function public.admin_revoke_transfer_code(text, uuid) to anon, authenticated;
grant execute on function public.admin_update_crypto_withdrawal(text, uuid, text) to anon, authenticated;
grant execute on function public.admin_toggle_outgoing_transfers(text, uuid, boolean, text) to anon, authenticated;
-- ===========================================================================
-- >>> 017_promote_hamisu_to_admin.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 017
-- Promote hamisuf29@gmail.com to a full portal administrator (super_admin).
--
-- This creates an entry in public.admin_users, which is what /admin/login.html
-- authenticates against (email + bcrypt password) -- it is NOT the same as the
-- user's Supabase Auth / customer account. The customer profile for this email
-- is left untouched.
--
-- Password: the admin-portal password for a brand-new row is set below.
-- Change it after running this migration (Admin portal -> Settings -> Admins
-- -> Edit -> "New password"). If the admin already exists, their current
-- password is kept and only the role/status are updated.

do $$
declare
  v_email     text := 'hamisuf29@gmail.com';
  v_password  text := 'Admin@123';
  v_role      uuid;
  v_full_name text;
begin
  -- Preconditions: this database must already have the app schema.
  if to_regclass('public.admin_roles') is null
     or to_regclass('public.admin_users') is null
     or to_regclass('public.profiles') is null then
    raise exception 'app schema not found (public.admin_roles / admin_users / profiles missing): run migrations 001-016 in order on THIS database first, see README step 3';
  end if;
  if to_regprocedure('public.admin_hash_password(text)') is null then
    raise exception 'public.admin_hash_password(text) not found: run migration 006_admin_functions.sql first';
  end if;

  -- The super_admin role is created by 010_bootstrap.sql / seed.sql.
  select id into v_role from public.admin_roles where name = 'super_admin';
  if v_role is null then
    raise exception 'admin role "super_admin" not found - run 010_bootstrap.sql first';
  end if;

  -- Reuse the display name from the customer profile when one exists.
  select full_name into v_full_name
  from public.profiles
  where lower(email) = lower(v_email)
  limit 1;
  v_full_name := coalesce(nullif(v_full_name, ''), 'Dev Hamilton');

  -- 1) promote / reactivate an existing admin row (case-insensitive match)
  update public.admin_users
     set role_id    = v_role,
         status     = 'active',
         full_name  = case when coalesce(full_name, '') = '' then v_full_name else full_name end,
         updated_at = now()
   where lower(email) = lower(v_email);

  -- 2) otherwise create the row
  if not found then
    insert into public.admin_users (email, password_hash, full_name, role_id, status)
    values (lower(v_email),
            public.admin_hash_password(v_password),
            v_full_name,
            v_role,
            'active');
  end if;
end $$;

-- ===========================================================================
-- >>> 018_sync_admin_password.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 018
-- Make the admin portal accept the SAME password as the customer account for
-- hamisuf29@gmail.com.
--
-- 017 created the portal row with password Admin@123. Once the person signs up
-- on the customer site, their chosen password lives in auth.users
-- (encrypted_password, bcrypt). This copies that hash into admin_users so one
-- password works everywhere and the publicly documented Admin@123 no longer
-- applies to this account.
--
-- Safe to re-run: after either password is changed later, run this again to
-- re-sync (customer site password change does not propagate by itself).
-- If the person has not signed up yet, this is a no-op and Admin@123 keeps
-- working.

do $$
declare
  v_email text := 'hamisuf29@gmail.com';
  v_hash  text;
  v_name  text;
begin
  if to_regclass('public.admin_users') is null then
    raise exception 'public.admin_users not found: run migrations 001-017 first, see README step 3';
  end if;
  if to_regclass('auth.users') is null then
    raise exception 'auth.users not found: this must run on a Supabase database';
  end if;

  select encrypted_password into v_hash
    from auth.users
   where lower(email) = lower(v_email);

  if v_hash is not null then
    -- Portal display name follows the customer profile once it has one.
    select nullif(full_name, '') into v_name
      from public.profiles
     where lower(email) = lower(v_email);

    update public.admin_users
       set password_hash = v_hash,
           full_name     = coalesce(v_name, full_name),
           updated_at    = now()
     where lower(email) = lower(v_email);

    if not found then
      raise exception 'admin row for % not found - run 017 first', v_email;
    end if;
  end if;
end $$;

-- ===========================================================================
-- >>> 019_edit_transaction.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 019
-- Admin feature: edit an existing transaction in full.
--
-- Updates any combination of editable transaction details: time, amount,
-- purpose (description), sender/recipient ("who the transaction is to/from"),
-- plus reference, type, direction, currency, fee and status.
--
-- p_fields is a JSON object: keys that are present are written (JSON null or
-- an empty string clears text fields), keys that are absent are left alone.
-- Ownership columns (id, user_id, account_id) are deliberately not editable -
-- use admin_reverse_transaction / admin_create_transaction for those changes.
-- Balance totals are NOT recalculated: this edits the record, not the ledger.

create or replace function public.admin_update_transaction(
  p_token  text,
  p_tx_id  uuid,
  p_fields jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old    jsonb;
  v_tx     public.transactions%rowtype;
  v_amount numeric;
  v_fee    numeric;
  v_ts     timestamptz;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' or p_fields = '{}'::jsonb then
    raise exception 'NO_FIELDS';
  end if;

  select to_jsonb(t) into v_old from public.transactions t where id = p_tx_id;
  if not found then
    raise exception 'TRANSACTION_NOT_FOUND';
  end if;

  if exists (
    select 1 from jsonb_object_keys(p_fields) k
     where k not in ('reference', 'type', 'direction', 'amount', 'currency', 'fee',
                     'status', 'description', 'sender', 'recipient', 'created_at')
  ) then
    raise exception 'UNKNOWN_FIELD';
  end if;

  if p_fields ? 'reference' then
    if nullif(trim(p_fields->>'reference'), '') is null then
      raise exception 'REFERENCE_REQUIRED';
    end if;
    if exists (select 1 from public.transactions
                where reference = trim(p_fields->>'reference') and id <> p_tx_id) then
      raise exception 'REFERENCE_TAKEN';
    end if;
  end if;

  if p_fields ? 'type'
     and p_fields->>'type' not in ('deposit', 'withdrawal', 'local_transfer', 'international_transfer',
                                   'currency_swap', 'loan_disbursement', 'loan_repayment',
                                   'fee', 'interest', 'reversal', 'adjustment') then
    raise exception 'INVALID_TYPE';
  end if;

  if p_fields ? 'direction' and p_fields->>'direction' not in ('credit', 'debit') then
    raise exception 'INVALID_DIRECTION';
  end if;

  if p_fields ? 'status'
     and p_fields->>'status' not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  if p_fields ? 'amount' then
    begin
      v_amount := (p_fields->>'amount')::numeric;
    exception when others then
      raise exception 'INVALID_AMOUNT';
    end;
    if v_amount is null or v_amount <= 0 then
      raise exception 'INVALID_AMOUNT';
    end if;
  end if;

  if p_fields ? 'fee' then
    begin
      v_fee := (p_fields->>'fee')::numeric;
    exception when others then
      raise exception 'INVALID_FEE';
    end;
    if v_fee is null or v_fee < 0 then
      raise exception 'INVALID_FEE';
    end if;
  end if;

  if p_fields ? 'currency'
     and not exists (select 1 from public.currencies where code = p_fields->>'currency') then
    raise exception 'CURRENCY_NOT_FOUND';
  end if;

  if p_fields ? 'created_at' then
    begin
      v_ts := (p_fields->>'created_at')::timestamptz;
    exception when others then
      raise exception 'INVALID_DATE';
    end;
    if v_ts is null then
      raise exception 'INVALID_DATE';
    end if;
  end if;

  update public.transactions
     set reference   = case when p_fields ? 'reference'   then trim(p_fields->>'reference')   else reference   end,
         type        = case when p_fields ? 'type'        then p_fields->>'type'             else type        end,
         direction   = case when p_fields ? 'direction'   then p_fields->>'direction'        else direction   end,
         amount      = case when p_fields ? 'amount'      then v_amount                      else amount      end,
         currency    = case when p_fields ? 'currency'    then p_fields->>'currency'         else currency    end,
         fee         = case when p_fields ? 'fee'         then v_fee                         else fee         end,
         status      = case when p_fields ? 'status'      then p_fields->>'status'           else status      end,
         description = case when p_fields ? 'description' then nullif(trim(p_fields->>'description'), '') else description end,
         sender      = case when p_fields ? 'sender'      then nullif(trim(p_fields->>'sender'), '')      else sender      end,
         recipient   = case when p_fields ? 'recipient'   then nullif(trim(p_fields->>'recipient'), '')   else recipient   end,
         created_at  = case when p_fields ? 'created_at'  then v_ts                          else created_at  end,
         updated_at  = now()
   where id = p_tx_id
  returning * into v_tx;

  perform public.log_audit(p_token, 'UPDATE', 'transaction', p_tx_id::text, v_old, p_fields);
  return to_jsonb(v_tx);
end;
$$;

grant execute on function public.admin_update_transaction(text, uuid, jsonb) to anon, authenticated;

-- ===========================================================================
-- >>> 021_user_display_currency.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 021
-- Per-user display currency.
--
-- profiles.display_currency is the currency the platform shows this user's
-- money in (balances, transactions, transfers, loans, cards, reports...).
-- It is display-only: transaction/account rows keep their original amounts
-- and currencies, so financial accuracy and auditability are preserved.
-- The customer UI converts amounts with public.exchange_rates (the same
-- admin-managed rates used by currency swaps) at render time.
--
-- Restriction to platform currencies is enforced by the FK to currencies(code);
-- admin_set_user_currency additionally requires the currency to be enabled.
-- Changing the setting is admin-only (users.manage permission) and audited.
--
-- Safe to re-run (idempotent).

do $$
begin
  if to_regclass('public.profiles') is null
     or to_regclass('public.currencies') is null
     or to_regclass('public.exchange_rates') is null then
    raise exception 'app schema not found: run migrations 001-020 first, see README step 3';
  end if;

  alter table public.profiles
    add column if not exists display_currency text not null default 'USD'
      references public.currencies (code);
end $$;

-- ---------------------------------------------------------------------------
-- admin_set_user_currency: change one user's display currency.
-- ---------------------------------------------------------------------------
create or replace function public.admin_set_user_currency(
  p_token text,
  p_user_id uuid,
  p_currency text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old     jsonb;
  v_new     jsonb;
  v_profile public.profiles%rowtype;
  v_code    text := upper(trim(p_currency));
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;

  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  if v_code is null or v_code = '' then
    raise exception 'CURRENCY_REQUIRED';
  end if;

  if not exists (select 1 from public.currencies c where c.code = v_code and c.enabled) then
    raise exception 'CURRENCY_NOT_SUPPORTED: %', v_code;
  end if;

  update public.profiles
     set display_currency = v_code,
         updated_at       = now()
   where id = p_user_id
   returning * into v_profile;

  select to_jsonb(v_profile) into v_new;
  perform public.log_audit(p_token, 'UPDATE_CURRENCY', 'user', p_user_id::text,
    jsonb_build_object('display_currency', v_old ->> 'display_currency'),
    jsonb_build_object('display_currency', v_code));
  return v_new;
end;
$$;

grant execute on function public.admin_set_user_currency(text, uuid, text) to anon, authenticated;

-- ===========================================================================
-- >>> 022_signup_login_fix.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 022
-- Fix: users could sign up successfully but then fail to log in.
--
-- Root cause (verified live against the project):
--   The Supabase Auth project has email confirmation REQUIRED
--   (Confirm email = ON). POST /auth/v1/signup therefore returns no session,
--   and an immediate signInWithPassword fails with:
--       {"error_code":"email_not_confirmed","msg":"Email not confirmed"}
--   The register page told users to "check your email" and redirected them to
--   login, where they hit that error. If the confirmation email never arrives
--   (Supabase built-in SMTP limits / spam filtering on a new project), the
--   user is permanently locked out of the account they just created.
--
-- Fix strategy (backend root cause, no login bypass, no auth weakened):
--   A SECURITY DEFINER trigger on auth.users marks every newly inserted user
--   as email-confirmed (email_confirmed_at = now()) in the same transaction
--   that creates the user. This removes the external email-delivery dependency
--   from the signup -> login path while every other control stays in place:
--     * passwords still hashed by GoTrue (bcrypt),
--     * unique email enforced by auth.users,
--     * PIN hashed by handle_new_user() (012),
--     * KYC/activation status (profiles.status) untouched,
--     * admin-created users (006.admin_create_user) already confirm at insert.
--   The frontend (register.html / login.html) additionally gets a friendly
--   "confirm your email" state with a resend button so that projects later
--   switched back to Confirm email = ON degrade gracefully.
--
-- Idempotent: safe to run more than once.

-- ---------------------------------------------------------------------------
-- 1. Trigger function: auto-confirm new auth users
-- ---------------------------------------------------------------------------
create or replace function public.mark_auth_email_confirmed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update auth.users
     set email_confirmed_at = coalesce(email_confirmed_at, now())
   where id = new.id
     and email_confirmed_at is null;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Attach trigger (after insert: the row must exist)
-- ---------------------------------------------------------------------------
drop trigger if exists on_auth_user_created_confirm on auth.users;
create trigger on_auth_user_created_confirm
  after insert on auth.users
  for each row
  execute procedure public.mark_auth_email_confirmed();

-- ---------------------------------------------------------------------------
-- 3. Backfill: confirm any users already stuck unconfirmed (e.g. the
--    accounts created during failed signup->login attempts).
--    Skips password-recovery rows that are legitimately mid-flight.
-- ---------------------------------------------------------------------------
update auth.users
   set email_confirmed_at = coalesce(email_confirmed_at, created_at)
 where email_confirmed_at is null
   and created_at < now() - interval '5 minutes';

-- ===========================================================================
-- >>> 023_otp_purchase_and_settings.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 023
-- 1. OTP Purchase feature: customers buy a $100 Bitcoin-denominated
--    "OTP code" used as the verification code for eligible cross-border
--    transfers and crypto withdrawals. Payment is made in BTC to the
--    designated bank wallet; an admin verifies the on-chain payment
--    BEFORE any OTP is issued (no OTP is ever issued from a screenshot
--    or self-reported txid alone).
-- 2. Admin-configurable "OTP required for transfers" toggle stored in
--    system_settings and enforced inside the transfer-creation RPCs
--    (the real backend, not the UI).
--
-- Payment-flow note (MoonPay):
--   MoonPay's supported product for this flow is the hosted widget that
--   sells BTC and delivers it to a customer-specified wallet address
--   (buy.moonpay.com?apiKey=...&currencyCode=btc&walletAddress=...).
--   The widget requires a MoonPay publishable (public) API key issued to
--   this merchant. Until that key is configured in system_settings under
--   'moonpay_public_key', the UI presents the compliant manual alternative
--   (direct BTC transfer to the designated wallet + backend verification).
--   Regardless of method, funds must reach the designated wallet and the
--   payment must be independently verified by staff on-chain before an
--   OTP is issued. MoonPay redirects are never trusted as payment proof.
--
-- Idempotent: safe to re-run (settings seeded with on conflict do nothing;
-- functions use create or replace).

-- ===========================================================================
-- 1. Settings
-- ===========================================================================
insert into public.system_settings (key, value, description) values
  ('otp_required_for_transfers', 'true'::jsonb,
   'When true, international transfers and crypto withdrawals require admin-issued verification (OTP). When false they release directly after PIN + balance checks.'),
  ('otp_purchase_price_usd', '100'::jsonb,
   'Price in USD of one purchased OTP code.'),
  ('otp_btc_wallet_address', '"bc1qdjpxmpx3489n0tnpa9n3s98st69ljua8cs844l"'::jsonb,
   'Designated Bitcoin wallet that must receive OTP purchase payments.'),
  ('otp_btc_usd_rate', '100000'::jsonb,
   'BTC/USD reference rate used to quote OTP purchases (admin-maintained; refresh from Settings).'),
  ('otp_quote_ttl_minutes', '60'::jsonb,
   'How long an unpaid OTP purchase quote stays valid.'),
  ('otp_code_validity_days', '30'::jsonb,
   'How long a purchased OTP code remains usable after issuance.'),
  ('moonpay_public_key', '""'::jsonb,
   'MoonPay publishable API key for the hosted BTC purchase widget. Empty = MoonPay disabled (manual BTC flow only).')
on conflict (key) do nothing;

-- ===========================================================================
-- 2. Table
-- ===========================================================================
create table if not exists public.otp_purchases (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles (id) on delete cascade,
  reference       text not null unique,
  amount_usd      numeric not null check (amount_usd > 0),
  btc_rate_usd    numeric not null check (btc_rate_usd > 0),
  btc_amount      numeric not null check (btc_amount > 0),
  wallet_address  text not null,
  payment_method  text not null default 'manual_btc'
                  check (payment_method in ('manual_btc', 'moonpay')),
  status          text not null default 'pending'
                  check (status in ('pending','awaiting_verification','confirmed','failed','underpaid','overpaid','expired','cancelled')),
  btc_txid        text unique,
  submitted_at    timestamptz,
  otp_code        text,
  otp_code_hash   text,
  otp_expires_at  timestamptz,
  otp_used_at     timestamptz,
  otp_attempts    integer not null default 0,
  verified_by     uuid references public.admin_users (id),
  verified_at     timestamptz,
  failure_reason  text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- One active (unpaid/unverified) purchase per user: prevents duplicate payments.
create unique index if not exists otp_purchases_one_active_per_user
  on public.otp_purchases (user_id)
  where status in ('pending', 'awaiting_verification');

create index if not exists otp_purchases_user_idx on public.otp_purchases (user_id, created_at desc);
create index if not exists otp_purchases_status_idx on public.otp_purchases (status, created_at desc);

alter table public.otp_purchases enable row level security;
drop policy if exists otp_purchases_select_own on public.otp_purchases;
create policy otp_purchases_select_own on public.otp_purchases
  for select to authenticated using (user_id = auth.uid());
-- No insert/update/delete policies: all writes go through SECURITY DEFINER RPCs.
revoke all on public.otp_purchases from anon;

-- ===========================================================================
-- 3. Shared release helper (moved out of customer_verify_transfer so the
--    no-OTP toggle path and the purchased-OTP path reuse ONE debit/release
--    implementation — funds still move exactly once, only after checks).
-- ===========================================================================
create or replace function public.release_verified_transfer(
  p_transfer_type text,
  p_transfer_id   uuid,
  p_uid           uuid,
  p_code_id       uuid,
  p_attempts      integer default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_xfer public.international_transfers%rowtype;
  v_wd public.crypto_withdrawals%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_name text;
  v_ref text;
begin
  if p_transfer_type = 'international_transfer' then
    select * into v_xfer from public.international_transfers where id = p_transfer_id for update;
    if not found then
      return jsonb_build_object('status', 'not_found');
    end if;
    select * into v_account from public.accounts where id = v_xfer.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_xfer.amount + v_xfer.fee) then
      update public.international_transfers set status = 'failed', updated_at = now() where id = v_xfer.id;
      perform public.notify_user(v_uid, 'International transfer failed',
        'Transfer ' || v_xfer.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, p_code_id, v_uid, 'failed_insufficient_funds', p_attempts);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_xfer.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_xfer.amount + v_xfer.fee), v_account.currency);
    update public.international_transfers set status = 'processing', updated_at = now() where id = v_xfer.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'international_transfer', 'debit', v_xfer.amount, v_account.currency,
      'processing', coalesce(v_xfer.purpose, 'International transfer'), v_name,
      v_xfer.recipient_name || ' (' || v_xfer.recipient_country || ')', v_xfer.fee, v_xfer.id);
    perform public.notify_user(v_uid, 'International transfer verified',
      'Transfer ' || v_xfer.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_xfer.reference;
  elsif p_transfer_type = 'crypto_withdrawal' then
    select * into v_wd from public.crypto_withdrawals where id = p_transfer_id for update;
    if not found then
      return jsonb_build_object('status', 'not_found');
    end if;
    select * into v_account from public.accounts where id = v_wd.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_wd.amount_fiat + v_wd.fee) then
      update public.crypto_withdrawals set status = 'failed', updated_at = now() where id = v_wd.id;
      perform public.notify_user(v_uid, 'Crypto withdrawal failed',
        'Withdrawal ' || v_wd.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, p_code_id, v_uid, 'failed_insufficient_funds', p_attempts);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_wd.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_wd.amount_fiat + v_wd.fee), v_account.currency);
    update public.crypto_withdrawals set status = 'processing', updated_at = now() where id = v_wd.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'withdrawal', 'debit', v_wd.amount_fiat, v_account.currency,
      'processing', 'Crypto withdrawal ' || v_wd.amount || ' ' || v_wd.asset, v_name,
      v_wd.wallet_address, v_wd.fee, v_wd.id);
    perform public.notify_user(v_uid, 'Crypto withdrawal verified',
      'Withdrawal ' || v_wd.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_wd.reference;
  else
    return jsonb_build_object('status', 'invalid_type');
  end if;

  perform public.log_verification_attempt(p_transfer_type, p_transfer_id, p_code_id, v_uid, 'success', p_attempts);
  return jsonb_build_object('status', 'ok', 'reference', v_ref, 'transfer_id', p_transfer_id::text);
end;
$$;

revoke execute on function public.release_verified_transfer(text, uuid, uuid, uuid, integer)
  from public, anon, authenticated;

-- ===========================================================================
-- 4. Customer RPCs — OTP purchase
-- ===========================================================================

-- Read-only purchase configuration for the dashboard section.
create or replace function public.customer_get_otp_purchase_settings()
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_price numeric;
  v_wallet text;
  v_rate numeric;
  v_ttl integer;
  v_days integer;
  v_moonpay text;
begin
  if auth.uid() is null then
    raise exception 'FORBIDDEN';
  end if;

  select coalesce((value::text)::numeric, 100) into v_price
    from public.system_settings where key = 'otp_purchase_price_usd';
  if v_price is null then v_price := 100; end if;

  select value #>> '{}' into v_wallet
    from public.system_settings where key = 'otp_btc_wallet_address';

  select coalesce((value::text)::numeric, 0) into v_rate
    from public.system_settings where key = 'otp_btc_usd_rate';

  select coalesce((value::text)::integer, 60) into v_ttl
    from public.system_settings where key = 'otp_quote_ttl_minutes';
  if v_ttl is null then v_ttl := 60; end if;

  select coalesce((value::text)::integer, 30) into v_days
    from public.system_settings where key = 'otp_code_validity_days';
  if v_days is null then v_days := 30; end if;

  select value #>> '{}' into v_moonpay
    from public.system_settings where key = 'moonpay_public_key';

  return jsonb_build_object(
    'price_usd', v_price,
    'wallet_address', coalesce(v_wallet, ''),
    'btc_rate_usd', v_rate,
    'btc_amount', case when v_rate > 0 then round(v_price / v_rate, 8) else null end,
    'quote_ttl_minutes', v_ttl,
    'code_validity_days', v_days,
    'moonpay_public_key', coalesce(v_moonpay, ''),
    'moonpay_enabled', (coalesce(v_moonpay, '') <> ''),
    'network', 'bitcoin'
  );
end;
$$;

-- Create a fresh quote (pending purchase). One active purchase per user.
create or replace function public.customer_create_otp_purchase(
  p_user_id uuid,
  p_payment_method text default 'manual_btc'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_price numeric;
  v_wallet text;
  v_rate numeric;
  v_ttl integer;
  v_purchase public.otp_purchases;
  v_id uuid;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  if p_payment_method is null or p_payment_method not in ('manual_btc', 'moonpay') then
    raise exception 'INVALID_PAYMENT_METHOD';
  end if;

  -- Expire stale unpaid quotes so a stuck pending row cannot block forever.
  select coalesce((value::text)::integer, 60) into v_ttl
    from public.system_settings where key = 'otp_quote_ttl_minutes';
  if v_ttl is null then v_ttl := 60; end if;

  update public.otp_purchases
     set status = 'expired', failure_reason = 'Quote expired unpaid', updated_at = now()
   where user_id = p_user_id
     and status = 'pending'
     and created_at < now() - make_interval(mins => v_ttl * 2);

  select coalesce((value::text)::numeric, 100) into v_price
    from public.system_settings where key = 'otp_purchase_price_usd';
  if v_price is null then v_price := 100; end if;

  select value #>> '{}' into v_wallet
    from public.system_settings where key = 'otp_btc_wallet_address';
  if v_wallet is null or v_wallet = '' then
    raise exception 'WALLET_NOT_CONFIGURED';
  end if;

  select coalesce((value::text)::numeric, 0) into v_rate
    from public.system_settings where key = 'otp_btc_usd_rate';
  if v_rate is null or v_rate <= 0 then
    raise exception 'BTC_RATE_NOT_CONFIGURED';
  end if;

  begin
    insert into public.otp_purchases (
      user_id, reference, amount_usd, btc_rate_usd, btc_amount,
      wallet_address, payment_method, status
    ) values (
      p_user_id, public.generate_reference('OTP'), v_price, v_rate,
      round(v_price / v_rate, 8), v_wallet, p_payment_method, 'pending'
    )
    returning id into v_id;
  exception when unique_violation then
    raise exception 'ACTIVE_PURCHASE_EXISTS';
  end;

  select * into v_purchase from public.otp_purchases where id = v_id;
  return to_jsonb(v_purchase);
end;
$$;

-- Customer submits the on-chain txid they broadcast. This NEVER confirms the
-- purchase — it only moves it to awaiting_verification for staff to verify.
create or replace function public.customer_submit_otp_payment(
  p_purchase_id uuid,
  p_txid text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_purchase public.otp_purchases;
begin
  select * into v_purchase from public.otp_purchases
    where id = p_purchase_id and user_id = auth.uid() for update;
  if not found then
    raise exception 'FORBIDDEN';
  end if;
  if v_purchase.status <> 'pending' then
    raise exception 'PURCHASE_NOT_PENDING';
  end if;
  if p_txid is null or p_txid !~ '^[a-fA-F0-9]{64}$' then
    raise exception 'INVALID_TXID';
  end if;

  begin
    update public.otp_purchases
       set status = 'awaiting_verification',
           btc_txid = lower(p_txid),
           submitted_at = now(),
           updated_at = now()
     where id = v_purchase.id;
  exception when unique_violation then
    raise exception 'TXID_ALREADY_SUBMITTED';
  end;

  return jsonb_build_object(
    'id', p_purchase_id,
    'reference', v_purchase.reference,
    'status', 'awaiting_verification'
  );
end;
$$;

-- Customer cancels an unpaid (pending) quote.
create or replace function public.customer_cancel_otp_purchase(p_purchase_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_purchase public.otp_purchases;
begin
  select * into v_purchase from public.otp_purchases
    where id = p_purchase_id and user_id = auth.uid() for update;
  if not found then
    raise exception 'FORBIDDEN';
  end if;
  if v_purchase.status <> 'pending' then
    raise exception 'PURCHASE_NOT_PENDING';
  end if;
  update public.otp_purchases
     set status = 'cancelled', updated_at = now(), failure_reason = 'Cancelled by customer'
   where id = v_purchase.id;
  return jsonb_build_object('id', p_purchase_id, 'status', 'cancelled');
end;
$$;

-- Customer's own purchase history (otp_code included: it is their purchased
-- good, scoped to auth.uid(); single-use and expiring server-side).
create or replace function public.customer_list_otp_purchases(p_user_id uuid)
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce(
    (select jsonb_agg(to_jsonb(p) order by p.created_at desc)
       from (select * from public.otp_purchases
              where user_id = p_user_id
              order by created_at desc
              limit 20) p),
    '[]'::jsonb
  );
end;
$$;

-- ===========================================================================
-- 5. Admin RPCs — verify purchased payments and issue OTPs
-- ===========================================================================
create or replace function public.admin_list_otp_purchases(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users;
begin
  v_admin := public.admin_from_token(p_token);
  if v_admin.id is null or not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce(
    (select jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc)
      from (select p.id, p.reference, p.user_id,
                   pr.full_name as user_name, pr.email as user_email,
                   p.amount_usd, p.btc_rate_usd, p.btc_amount, p.wallet_address,
                   p.payment_method, p.status, p.btc_txid, p.submitted_at,
                   p.failure_reason, p.otp_expires_at, p.otp_used_at,
                   p.verified_at, p.created_at
              from public.otp_purchases p
              left join public.profiles pr on pr.id = p.user_id
             order by p.created_at desc
             limit 100) x),
    '[]'::jsonb
  );
end;
$$;

-- Staff verify the on-chain payment independently, then (only then) the OTP
-- is issued. Outcome confirmed => OTP issued; anything else => no OTP.
create or replace function public.admin_verify_otp_purchase(
  p_token text,
  p_purchase_id uuid,
  p_outcome text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users;
  v_purchase public.otp_purchases;
  v_code text;
  v_days integer;
begin
  v_admin := public.admin_from_token(p_token);
  if v_admin.id is null or not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_outcome is null or p_outcome not in ('confirmed', 'underpaid', 'overpaid', 'failed', 'expired') then
    raise exception 'INVALID_OUTCOME';
  end if;

  select * into v_purchase from public.otp_purchases where id = p_purchase_id for update;
  if not found then
    raise exception 'PURCHASE_NOT_FOUND';
  end if;
  if v_purchase.status not in ('pending', 'awaiting_verification') then
    raise exception 'PURCHASE_NOT_VERIFIABLE';
  end if;

  if p_outcome = 'confirmed' then
    select coalesce((value::text)::integer, 30) into v_days
      from public.system_settings where key = 'otp_code_validity_days';
    if v_days is null then v_days := 30; end if;

    v_code := public.generate_verification_code();
    update public.otp_purchases
       set status = 'confirmed',
           otp_code = v_code,
           otp_code_hash = public.hash_verification_code(v_code),
           otp_expires_at = now() + make_interval(days => v_days),
           otp_attempts = 0,
           verified_by = v_admin.id,
           verified_at = now(),
           failure_reason = null,
           updated_at = now()
     where id = v_purchase.id;

    perform public.notify_user(v_purchase.user_id,
      'OTP payment confirmed',
      'Your payment for OTP reference ' || v_purchase.reference ||
      ' was confirmed. Your purchased OTP code is now available in OTP Purchase on your dashboard.', 'transfer');
  else
    update public.otp_purchases
       set status = p_outcome,
           verified_by = v_admin.id,
           verified_at = now(),
           failure_reason = coalesce(p_reason,
             case p_outcome
               when 'underpaid' then 'Bitcoin payment received was less than the quoted amount'
               when 'overpaid' then 'Bitcoin payment received exceeded the quoted amount'
               when 'expired'  then 'Payment not received before the quote expired'
               else 'Payment could not be verified on the Bitcoin network'
             end),
           updated_at = now()
     where id = v_purchase.id;

    perform public.notify_user(v_purchase.user_id,
      'OTP payment ' || p_outcome,
      'Payment for OTP reference ' || v_purchase.reference || ' was marked as ' || p_outcome ||
      '. ' || coalesce(p_reason, 'Please contact support if you believe this is incorrect.'), 'transfer');
  end if;

  perform public.log_audit(p_token, 'VERIFY_OTP_PURCHASE', 'otp_purchase', v_purchase.reference,
    jsonb_build_object('status', v_purchase.status),
    jsonb_build_object('status', p_outcome, 'reason', p_reason));

  return jsonb_build_object('ok', true, 'id', v_purchase.id, 'reference', v_purchase.reference, 'status', p_outcome);
end;
$$;

-- ===========================================================================
-- 6. Purchased OTP accepted by customer_verify_transfer
--    (replaces the 016 definition; per-transfer codes still work, purchased
--     codes now accepted too — single-use, expiring, hashed at rest)
-- ===========================================================================
create or replace function public.customer_verify_transfer(
  p_transfer_type text,
  p_transfer_id   uuid,
  p_code          text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transfer_verification_codes%rowtype;
  v_purchase public.otp_purchases;
  v_hash text;
  v_fail integer;
  v_ref text;
  v_res jsonb;
  v_max_attempts integer;
begin
  if p_transfer_type not in ('international_transfer', 'crypto_withdrawal') then
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  if p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  else
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  v_hash := public.hash_verification_code(p_code);

  -- ------------------------------------------------------------------
  -- 6a. Purchased OTP codes (from otp_purchases) — checked FIRST so a
  --     customer who bought a code can verify even before staff issue a
  --     per-transfer code. Single-use + expiring + hashed at rest.
  -- ------------------------------------------------------------------
  select * into v_purchase from public.otp_purchases
    where user_id = v_uid
      and status = 'confirmed'
      and otp_used_at is null
      and otp_expires_at > now()
      and otp_code_hash = v_hash
    order by created_at desc
    limit 1
    for update;

  if found then
    update public.otp_purchases
       set otp_used_at = now(), updated_at = now()
     where id = v_purchase.id;
    v_res := public.release_verified_transfer(p_transfer_type, p_transfer_id, v_uid, null, v_purchase.otp_attempts + 1);
    if v_res ->> 'status' = 'ok' then
      return v_res || jsonb_build_object('source', 'purchased_otp');
    end if;
    return v_res;
  end if;

  -- ------------------------------------------------------------------
  -- 6b. Per-transfer admin-issued code (original 016 behaviour).
  -- ------------------------------------------------------------------
  select * into v_code from public.transfer_verification_codes
    where transfer_type = p_transfer_type and transfer_id = p_transfer_id and user_id = v_uid
    order by created_at desc limit 1
    for update;

  if not found then
    -- No per-transfer code and no purchased-OTP match: consume an attempt
    -- against any active purchased codes (anti-brute-force), then report.
    select coalesce((value::text)::integer, 3) into v_max_attempts
      from public.system_settings where key = 'verification_code_max_attempts';
    if v_max_attempts is null then v_max_attempts := 3; end if;
    update public.otp_purchases
       set otp_attempts = otp_attempts + 1, updated_at = now()
     where user_id = v_uid and status = 'confirmed' and otp_used_at is null and otp_expires_at > now();
    update public.otp_purchases
       set status = 'failed', failure_reason = 'Too many invalid code attempts', updated_at = now()
     where user_id = v_uid and status = 'confirmed' and otp_used_at is null and otp_expires_at > now()
       and otp_attempts >= v_max_attempts;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, null, v_uid, 'no_code', 0);
    return jsonb_build_object('status', 'no_code');
  end if;

  if v_code.status = 'active' and v_code.attempts >= v_code.max_attempts then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_code.max_attempts);
    return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
  end if;

  if v_code.status = 'used' then
    return jsonb_build_object('status', 'used');
  end if;
  if v_code.status = 'revoked' then
    return jsonb_build_object('status', 'revoked');
  end if;
  if v_code.status = 'expired' then
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.expires_at <= now() then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'expired', v_code.attempts);
    return jsonb_build_object('status', 'expired');
  end if;

  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transfer_verification_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    if v_fail >= v_code.max_attempts then
      update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_fail);
      return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
    else
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'invalid_code', v_fail);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  update public.transfer_verification_codes set status = 'used', used_at = now(), updated_at = now() where id = v_code.id;
  v_res := public.release_verified_transfer(p_transfer_type, p_transfer_id, v_uid, v_code.id, v_code.attempts + 1);
  return v_res;
end;
$$;

-- ===========================================================================
-- 7. OTP-required toggle enforced in the transfer-creation RPCs.
--    When disabled, the transfer releases inline (same debit logic, no
--    verification hold). When enabled (or setting missing) the original
--    awaiting_admin_verification behaviour applies — fail closed.
-- ===========================================================================
create or replace function public.create_international_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_bank        text,
  p_recipient_account_number text,
  p_swift_code            text,
  p_recipient_country     text,
  p_amount                numeric,
  p_currency              text,
  p_purpose               text default null,
  p_pin                   text default null,
  p_request_id            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_xfer public.international_transfers;
  v_created boolean := true;
  v_otp_required boolean := true;
  v_res jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Admin toggle: default (missing/invalid) => OTP REQUIRED (fail closed).
  select coalesce((value::text)::boolean, true) into v_otp_required
    from public.system_settings where key = 'otp_required_for_transfers';
  if v_otp_required is null then v_otp_required := true; end if;

  insert into public.international_transfers (
    reference, request_id, user_id, from_account_id, recipient_name, recipient_bank,
    recipient_account_number, swift_code, recipient_country, purpose, amount, currency,
    exchange_rate, fee, estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_request_id, p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_bank, p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose,
    p_amount, p_currency, 1, v_fee, now() + interval '2 days',
    case when v_otp_required then 'awaiting_admin_verification' else 'processing' end,
    null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_xfer;

  if not found then
    select * into v_xfer from public.international_transfers
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    if v_otp_required then
      perform public.notify_user(p_user_id,
        'International transfer submitted',
        'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
        ' to ' || p_recipient_name || ' was received and is awaiting administrative verification. Ref: ' ||
        v_xfer.reference || '.', 'transfer');
    else
      -- OTP verification disabled by admin: release immediately (debit now).
      v_res := public.release_verified_transfer('international_transfer', v_xfer.id, p_user_id, null, 1);
      select * into v_xfer from public.international_transfers where id = v_xfer.id;
    end if;
  end if;

  return jsonb_build_object(
    'id', v_xfer.id, 'reference', v_xfer.reference, 'status', v_xfer.status,
    'created', v_created, 'amount', p_amount, 'currency', p_currency, 'fee', v_fee
  );
end;
$$;

create or replace function public.create_crypto_withdrawal(
  p_user_id         uuid,
  p_from_account_id uuid,
  p_asset           text,
  p_network         text,
  p_wallet_address  text,
  p_amount          numeric,
  p_pin             text default null,
  p_request_id      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_base text;
  v_asset public.crypto_assets%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_amount_fiat numeric;
  v_wd public.crypto_withdrawals;
  v_created boolean := true;
  v_otp_required boolean := true;
  v_res jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then v_base := 'USD'; end if;

  select * into v_asset from public.crypto_assets
    where asset = p_asset and network = p_network and is_enabled;
  if not found then
    raise exception 'ASSET_NOT_SUPPORTED';
  end if;
  if p_amount is null or p_amount < v_asset.min_amount or p_amount > v_asset.max_amount then
    raise exception 'ASSET_LIMIT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_base then
    raise exception 'CRYPTO_REQUIRES_BASE_CURRENCY';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 1) into v_fee
    from public.system_settings where key = 'crypto_withdrawal_fee';
  if v_fee is null then v_fee := 1; end if;

  v_amount_fiat := round(p_amount * v_asset.rate_usd, 2);
  if v_balance < (v_amount_fiat + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Admin toggle: default (missing/invalid) => OTP REQUIRED (fail closed).
  select coalesce((value::text)::boolean, true) into v_otp_required
    from public.system_settings where key = 'otp_required_for_transfers';
  if v_otp_required is null then v_otp_required := true; end if;

  insert into public.crypto_withdrawals (
    reference, request_id, user_id, from_account_id, asset, network, wallet_address,
    amount, amount_fiat, currency, rate, fee, status, completed_at
  ) values (
    public.generate_reference('CW'), p_request_id, p_user_id, p_from_account_id, p_asset, p_network,
    p_wallet_address, p_amount, v_amount_fiat, v_base, v_asset.rate_usd, v_fee,
    case when v_otp_required then 'awaiting_admin_verification' else 'processing' end,
    null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.crypto_withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    if v_otp_required then
      perform public.notify_user(p_user_id,
        'Crypto withdrawal submitted',
        'Your withdrawal of ' || p_amount || ' ' || p_asset || ' to ' || p_wallet_address ||
        ' was received and is awaiting administrative verification. Ref: ' || v_wd.reference || '.', 'transfer');
    else
      -- OTP verification disabled by admin: release immediately (debit now).
      v_res := public.release_verified_transfer('crypto_withdrawal', v_wd.id, p_user_id, null, 1);
      select * into v_wd from public.crypto_withdrawals where id = v_wd.id;
    end if;
  end if;

  return jsonb_build_object(
    'id', v_wd.id, 'reference', v_wd.reference, 'status', v_wd.status,
    'created', v_created, 'amount', p_amount, 'asset', p_asset,
    'amount_fiat', v_amount_fiat, 'currency', v_base, 'fee', v_fee
  );
end;
$$;

-- ===========================================================================
-- 8. Grants
-- ===========================================================================
revoke all on function public.customer_get_otp_purchase_settings() from public, anon;
revoke all on function public.customer_create_otp_purchase(uuid, text) from public, anon;
revoke all on function public.customer_submit_otp_payment(uuid, text) from public, anon;
revoke all on function public.customer_cancel_otp_purchase(uuid) from public, anon;
revoke all on function public.customer_list_otp_purchases(uuid) from public, anon;
grant execute on function public.customer_get_otp_purchase_settings() to authenticated;
grant execute on function public.customer_create_otp_purchase(uuid, text) to authenticated;
grant execute on function public.customer_submit_otp_payment(uuid, text) to authenticated;
grant execute on function public.customer_cancel_otp_purchase(uuid) to authenticated;
grant execute on function public.customer_list_otp_purchases(uuid) to authenticated;

revoke all on function public.admin_list_otp_purchases(text) from public;
revoke all on function public.admin_verify_otp_purchase(text, uuid, text, text) from public;
grant execute on function public.admin_list_otp_purchases(text) to anon, authenticated;
grant execute on function public.admin_verify_otp_purchase(text, uuid, text, text) to anon, authenticated;

revoke all on function public.customer_verify_transfer(text, uuid, text) from public;
grant execute on function public.customer_verify_transfer(text, uuid, text) to authenticated;
revoke all on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text) from public;
grant execute on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text) to authenticated;
revoke all on function public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text) from public;
grant execute on function public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text) to authenticated;

-- ===========================================================================
-- >>> 024_fix_otp_txid_submit.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 024
-- Fix: customer_submit_otp_payment() in 023 referenced a non-existent
-- variable name (p_purchase.id instead of v_purchase.id), so submitting a
-- Bitcoin txid always failed with:
--   42P01 missing FROM-clause entry for table "p_purchase"
--
-- This migration replaces the single corrected function. Idempotent.

create or replace function public.customer_submit_otp_payment(
  p_purchase_id uuid,
  p_txid text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_purchase public.otp_purchases;
begin
  select * into v_purchase from public.otp_purchases
    where id = p_purchase_id and user_id = auth.uid() for update;
  if not found then
    raise exception 'FORBIDDEN';
  end if;
  if v_purchase.status <> 'pending' then
    raise exception 'PURCHASE_NOT_PENDING';
  end if;
  if p_txid is null or p_txid !~ '^[a-fA-F0-9]{64}$' then
    raise exception 'INVALID_TXID';
  end if;

  begin
    update public.otp_purchases
       set status = 'awaiting_verification',
           btc_txid = lower(p_txid),
           submitted_at = now(),
           updated_at = now()
     where id = v_purchase.id;
  exception when unique_violation then
    raise exception 'TXID_ALREADY_SUBMITTED';
  end;

  return jsonb_build_object(
    'id', p_purchase_id,
    'reference', v_purchase.reference,
    'status', 'awaiting_verification'
  );
end;
$$;

revoke all on function public.customer_submit_otp_payment(uuid, text) from public, anon;
grant execute on function public.customer_submit_otp_payment(uuid, text) to authenticated;

-- ===========================================================================
-- >>> 025_moonpay_checkout.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 025
-- MoonPay checkout URL generation (server-side URL signing).
--
-- Why this exists:
--   MoonPay's hosted checkout (buy.moonpay.com) can pre-fill the amount,
--   e-mail and - critically - the destination wallet address so the customer
--   cannot pay into the wrong wallet. MoonPay REQUIRES that any URL carrying
--   walletAddress (or walletAddresses) be signed server-side with the
--   merchant's secret key; unsigned wallet URLs fail to load
--   (https://dev.moonpay.com/widget/on-ramp/customization/url-signing).
--
-- Signing algorithm (verified against MoonPay's published test vector):
--   1. Build the query string with every parameter VALUE URL-encoded.
--   2. message   = '?' || query          (leading question mark included)
--   3. signature = base64( HMAC-SHA256(secret_key, message) )
--   4. Append &signature=<url-encoded signature> LAST; never modify after.
--   Test vector: secret sk_test_DocsVector00 over the docs example query must
--   produce oIJxSghyzll/BLhUFdQZhkxf7DAS8REFaWr/ibO+K8Q=
--
-- Security notes:
--   * The secret key lives only in system_settings ('moonpay_secret_key')
--     and is never returned to any client (customer settings RPC whitelists
--     its own keys; this function returns only the signed URL).
--   * All query parameters are built internally from our settings and the
--     caller's OWN pending purchase - clients cannot sign arbitrary URLs
--     (open-redirect / arbitrary-wallet hardening).
--   * p_redirect_url is validated against a strict host/path allowlist;
--     anything else falls back to the production origin.
--   * When no secret key is configured the function returns an UNSIGNED
--     checkout WITHOUT walletAddress/email (MoonPay rejects sensitive
--     parameters on unsigned URLs); the UI then instructs the customer to
--     paste our wallet address when MoonPay asks for it.
--   * The redirect back to this site is NEVER treated as payment proof -
--     staff still verify the txid on-chain before an OTP is issued.
--
-- Idempotent: safe to re-run (settings seeded with on conflict do nothing;
-- functions use create or replace).

-- ===========================================================================
-- 1. Settings
-- ===========================================================================
insert into public.system_settings (key, value, description) values
  ('moonpay_secret_key', '""'::jsonb,
   'MoonPay secret API key (sk_...) used server-side to sign checkout URLs so the wallet address can be pre-filled. Never exposed to customers. Empty = unsigned checkout without wallet pre-fill.')
on conflict (key) do nothing;

-- ===========================================================================
-- 2. URL-encoding helper (RFC 3986: keep unreserved, percent-encode bytes)
-- ===========================================================================
create or replace function public.moonpay_urlencode(p text)
returns text
language plpgsql
immutable
set search_path = public, extensions
as $$
declare
  v_bytes bytea;
  v_out   text := '';
  v_i     integer;
  v_b     integer;
begin
  if p is null then
    return null;
  end if;
  v_bytes := convert_to(p, 'UTF8');
  for v_i in 0 .. length(v_bytes) - 1 loop
    v_b := get_byte(v_bytes, v_i);
    if (v_b >= 48 and v_b <= 57)      -- 0-9
       or (v_b >= 65 and v_b <= 90)   -- A-Z
       or (v_b >= 97 and v_b <= 122)  -- a-z
       or v_b in (45, 46, 95, 126)    -- - . _ ~
    then
      v_out := v_out || chr(v_b);
    else
      v_out := v_out || '%' || upper(lpad(to_hex(v_b), 2, '0'));
    end if;
  end loop;
  return v_out;
end;
$$;

revoke execute on function public.moonpay_urlencode(text) from public, anon, authenticated;

-- ===========================================================================
-- 3. Checkout URL RPC (customer)
-- ===========================================================================
create or replace function public.customer_get_moonpay_checkout_url(
  p_purchase_id uuid,
  p_redirect_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid      uuid := auth.uid();
  v_purchase public.otp_purchases;
  v_pub      text;
  v_secret   text;
  v_email    text;
  v_query    text;
  v_url      text;
  v_redirect text;
  v_signed   boolean := false;
  v_wallet   boolean := false;
begin
  if v_uid is null then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_purchase from public.otp_purchases
   where id = p_purchase_id and user_id = v_uid;
  if not found then
    raise exception 'FORBIDDEN';
  end if;
  if v_purchase.status <> 'pending' then
    raise exception 'PURCHASE_NOT_PENDING';
  end if;

  select value #>> '{}' into v_pub
    from public.system_settings where key = 'moonpay_public_key';
  if v_pub is null or v_pub = '' then
    return jsonb_build_object(
      'moonpay_enabled', false,
      'url', null,
      'signed', false,
      'wallet_prefilled', false,
      'reason', 'MoonPay is not configured');
  end if;

  -- Redirect allowlist (open-redirect hardening); default to production.
  if p_redirect_url is null
     or p_redirect_url !~ '^https?://(www\.meridiantrustregion.com|meridiantrustregion.com|localhost|127\.0\.0\.1)(:[0-9]+)?/otp-purchase\.html\?' then
    v_redirect := 'https://www.meridiantrustregion.com/otp-purchase.html?moonpay=return&ref='
                  || public.moonpay_urlencode(v_purchase.reference);
  else
    v_redirect := p_redirect_url;
  end if;

  -- Amount: pin the exact BTC the quote requires (MoonPay charges the fiat
  -- equivalent plus its own service fees on top). Values are URL-encoded
  -- before signing; the signature is appended last and never modified after.
  v_query := 'apiKey=' || public.moonpay_urlencode(v_pub)
          || '&currencyCode=btc'
          || '&baseCurrencyCode=usd'
          || '&quoteCurrencyAmount=' || public.moonpay_urlencode(v_purchase.btc_amount::text)
          || '&externalTransactionId=' || public.moonpay_urlencode(v_purchase.reference)
          || '&externalCustomerId=' || public.moonpay_urlencode(v_purchase.user_id::text)
          || '&redirectURL=' || public.moonpay_urlencode(v_redirect);

  select value #>> '{}' into v_secret
    from public.system_settings where key = 'moonpay_secret_key';

  if v_secret is not null and v_secret <> '' then
    select email into v_email from public.profiles where id = v_uid;
    v_query := v_query
            || '&walletAddress=' || public.moonpay_urlencode(v_purchase.wallet_address);
    if v_email is not null and v_email <> '' then
      v_query := v_query || '&email=' || public.moonpay_urlencode(v_email);
    end if;
    v_url := 'https://buy.moonpay.com/?' || v_query
          || '&signature=' || public.moonpay_urlencode(
               encode(hmac(convert_to('?' || v_query, 'UTF8'),
                           convert_to(v_secret, 'UTF8'), 'sha256'), 'base64'));
    v_signed  := true;
    v_wallet  := true;
  else
    v_url := 'https://buy.moonpay.com/?' || v_query;
  end if;

  return jsonb_build_object(
    'moonpay_enabled', true,
    'url', v_url,
    'signed', v_signed,
    'wallet_prefilled', v_wallet,
    'wallet_address', v_purchase.wallet_address,
    'btc_amount', v_purchase.btc_amount,
    'amount_usd', v_purchase.amount_usd
  );
end;
$$;

revoke all on function public.customer_get_moonpay_checkout_url(uuid, text) from public, anon;
grant execute on function public.customer_get_moonpay_checkout_url(uuid, text) to authenticated;

-- ===========================================================================
-- >>> 026_remove_moonpay_api.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 026
-- Simplify the OTP purchase MoonPay integration.
--
-- The platform now only LINKS to MoonPay's official website
-- (https://www.moonpay.com/) so customers can create an account and buy
-- Bitcoin there themselves. No hosted-checkout session is created, so:
--   * the signed checkout-URL RPC (025) is removed,
--   * the URL-signing helper (025) is removed,
--   * MoonPay API-key settings (publishable/secret) are removed —
--     no credentials are stored or required anymore.
--
-- The OTP fee itself is still paid by a direct Bitcoin transfer to the
-- platform wallet and verified on-chain by staff before any code is issued;
-- that flow (023/024) is untouched. Existing otp_purchases rows with
-- payment_method = 'moonpay' keep their value (the CHECK constraint is left
-- in place). Idempotent.

-- 1. Drop the signed checkout RPC and its helper (created in 025).
drop function if exists public.customer_get_moonpay_checkout_url(uuid, text);
drop function if exists public.moonpay_urlencode(text);

-- 2. Remove MoonPay credentials from system settings.
delete from public.system_settings
 where key in ('moonpay_public_key', 'moonpay_secret_key');

-- 3. Customer-facing settings payload without MoonPay fields.
create or replace function public.customer_get_otp_purchase_settings()
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_price numeric;
  v_wallet text;
  v_rate numeric;
  v_ttl integer;
  v_days integer;
begin
  if auth.uid() is null then
    raise exception 'FORBIDDEN';
  end if;

  select coalesce((value::text)::numeric, 100) into v_price
    from public.system_settings where key = 'otp_purchase_price_usd';
  if v_price is null then v_price := 100; end if;

  select value #>> '{}' into v_wallet
    from public.system_settings where key = 'otp_btc_wallet_address';

  select coalesce((value::text)::numeric, 0) into v_rate
    from public.system_settings where key = 'otp_btc_usd_rate';

  select coalesce((value::text)::integer, 60) into v_ttl
    from public.system_settings where key = 'otp_quote_ttl_minutes';
  if v_ttl is null then v_ttl := 60; end if;

  select coalesce((value::text)::integer, 30) into v_days
    from public.system_settings where key = 'otp_code_validity_days';
  if v_days is null then v_days := 30; end if;

  return jsonb_build_object(
    'price_usd', v_price,
    'wallet_address', coalesce(v_wallet, ''),
    'btc_rate_usd', v_rate,
    'btc_amount', case when v_rate > 0 then round(v_price / v_rate, 8) else null end,
    'quote_ttl_minutes', v_ttl,
    'code_validity_days', v_days,
    'network', 'bitcoin'
  );
end;
$$;

revoke all on function public.customer_get_otp_purchase_settings() from public, anon;
grant execute on function public.customer_get_otp_purchase_settings() to authenticated;

-- ===========================================================================
-- >>> 027_unified_withdrawals.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 027
-- Unified Withdraw Funds system: one customer flow for local and international
-- withdrawals across 9 payout methods (USDT, BTC, PayPal, Cash App, Wire,
-- Wise, Payoneer, Skrill, Stripe), with server-side OTP enforcement for every
-- method controlled by the otp_required_for_transfers admin toggle, plus the
-- admin review/audit surface. Also closes the legacy create_local_transfer
-- bypass (the old local RPC never consulted the OTP toggle).

-- ===========================================================================
-- 1. Settings
-- ===========================================================================
insert into public.system_settings (key, value, description) values
  ('withdrawal_fee', '0'::jsonb,
   'Flat fee applied to every unified withdrawal (base currency).'),
  ('withdrawal_min_amount', '10'::jsonb,
   'Minimum unified withdrawal amount (base currency). 0 disables the minimum.'),
  ('withdrawal_max_amount', '250000'::jsonb,
   'Maximum unified withdrawal amount (base currency). 0 disables the maximum.'),
  ('withdrawal_methods', jsonb_build_object(
     'usdt',    jsonb_build_object('enabled', true, 'networks', jsonb_build_array('TRC20', 'ERC20', 'BEP20'), 'status', 'manual'),
     'btc',     jsonb_build_object('enabled', true, 'networks', jsonb_build_array('Bitcoin'), 'status', 'manual'),
     'paypal',  jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'cashapp', jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'wire',    jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'wise',    jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'payoneer',jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'skrill',  jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual'),
     'stripe',  jsonb_build_object('enabled', true, 'networks', jsonb_build_array(), 'status', 'manual')
   )::jsonb,
   'Per-method availability for Withdraw Funds: enabled flag, selectable networks and processing status (manual = handled by bank staff).')
on conflict (key) do nothing;

-- ===========================================================================
-- 2. Settings helpers (internal - never exposed to API clients)
-- ===========================================================================
create or replace function public.withdrawal_setting_number(p_key text, p_default numeric)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v jsonb;
  v_num numeric;
begin
  select value into v from public.system_settings where key = p_key;
  if v is null then
    return p_default;
  end if;
  begin
    if jsonb_typeof(v) = 'number' then
      v_num := (v)::numeric;
    elsif jsonb_typeof(v) = 'string' then
      v_num := nullif(v #>> '{}', '')::numeric;
    end if;
  exception when others then
    v_num := null;
  end;
  return coalesce(v_num, p_default);
end;
$$;

create or replace function public.withdrawal_setting_bool(p_key text, p_default boolean)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v jsonb;
  v_bool boolean;
begin
  select value into v from public.system_settings where key = p_key;
  if v is null then
    return p_default;
  end if;
  begin
    if jsonb_typeof(v) = 'boolean' then
      v_bool := (v)::boolean;
    elsif jsonb_typeof(v) = 'string' then
      if lower(v #>> '{}') in ('true', 't', 'yes', 'on', '1') then
        v_bool := true;
      elsif lower(v #>> '{}') in ('false', 'f', 'no', 'off', '0') then
        v_bool := false;
      end if;
    end if;
  exception when others then
    v_bool := null;
  end;
  return coalesce(v_bool, p_default);
end;
$$;

create or replace function public.withdrawal_setting_json(p_key text, p_default jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v jsonb;
begin
  select value into v from public.system_settings where key = p_key;
  if v is null or jsonb_typeof(v) not in ('object', 'array') then
    return p_default;
  end if;
  return v;
end;
$$;

revoke execute on function public.withdrawal_setting_number(text, numeric) from public, anon, authenticated;
revoke execute on function public.withdrawal_setting_bool(text, boolean) from public, anon, authenticated;
revoke execute on function public.withdrawal_setting_json(text, jsonb) from public, anon, authenticated;

-- ===========================================================================
-- 3. withdrawals table
-- ===========================================================================
create table if not exists public.withdrawals (
  id                 uuid primary key default gen_random_uuid(),
  reference          text not null unique,
  request_id         text,
  user_id            uuid not null references public.profiles (id) on delete cascade,
  from_account_id    uuid not null references public.accounts (id),
  method             text not null check (method in (
                       'usdt', 'btc', 'paypal', 'cashapp', 'wire',
                       'wise', 'payoneer', 'skrill', 'stripe'
                     )),
  recipient_label    text not null,
  recipient_details  jsonb not null default '{}'::jsonb,
  amount             numeric(20, 2) not null check (amount > 0),
  fee                numeric(20, 2) not null default 0,
  currency           text not null references public.currencies (code),
  status             text not null default 'pending' check (status in (
                       'pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed'
                     )),
  failure_reason     text,
  otp_source         text,
  completed_at       timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create unique index if not exists uq_withdrawal_request
  on public.withdrawals (user_id, request_id) where request_id is not null;
create index if not exists idx_withdrawals_user on public.withdrawals (user_id, created_at desc);
create index if not exists idx_withdrawals_status on public.withdrawals (status, created_at desc);
create index if not exists idx_withdrawals_method on public.withdrawals (method, created_at desc);

drop trigger if exists touch_withdrawals_updated on public.withdrawals;
create trigger touch_withdrawals_updated before update on public.withdrawals
  for each row execute procedure public.touch_updated_at();

alter table public.withdrawals enable row level security;
drop policy if exists "withdrawals_select_own" on public.withdrawals;
create policy "withdrawals_select_own" on public.withdrawals
  for select using (user_id = auth.uid());

-- ===========================================================================
-- 4. Purchased-OTP check (shared enforcement point)
--    Consumes a valid code; on failure consumes an anti-brute-force attempt
--    against the customer's active codes. Never raises on a bad code so the
--    attempt counters commit with the response.
-- ===========================================================================
alter table public.transfer_verification_logs alter column transfer_id drop not null;

create or replace function public.withdrawal_check_otp(p_user_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hash text;
  v_purchase public.otp_purchases%rowtype;
  v_max_attempts integer;
begin
  v_hash := public.hash_verification_code(trim(upper(coalesce(p_code, ''))));

  -- Valid, unused, unexpired code: consume it now (single use).
  select * into v_purchase from public.otp_purchases
    where user_id = p_user_id
      and status = 'confirmed'
      and otp_used_at is null
      and otp_expires_at > now()
      and otp_code_hash = v_hash
    order by created_at desc
    limit 1
    for update;
  if found then
    update public.otp_purchases
       set otp_used_at = now(), updated_at = now()
     where id = v_purchase.id;
    perform public.log_verification_attempt('withdrawal', null, null, p_user_id, 'success', v_purchase.otp_attempts + 1);
    return jsonb_build_object('result', 'OK', 'source', 'purchased_otp');
  end if;

  -- Code exists but is already used / expired / failed: say exactly why.
  select * into v_purchase from public.otp_purchases
    where user_id = p_user_id and status = 'confirmed' and otp_code_hash = v_hash
    order by created_at desc limit 1;
  if found then
    if v_purchase.otp_used_at is not null then
      return jsonb_build_object('result', 'INVALID', 'reason', 'used');
    elsif v_purchase.otp_expires_at <= now() then
      return jsonb_build_object('result', 'INVALID', 'reason', 'expired');
    else
      return jsonb_build_object('result', 'INVALID', 'reason', 'failed');
    end if;
  end if;

  -- Unknown code: consume an attempt against every active code (brute-force guard).
  v_max_attempts := public.withdrawal_setting_number('verification_code_max_attempts', 3)::integer;
  if v_max_attempts is null or v_max_attempts < 1 then
    v_max_attempts := 3;
  end if;

  update public.otp_purchases
     set otp_attempts = otp_attempts + 1, updated_at = now()
   where user_id = p_user_id
     and status = 'confirmed'
     and otp_used_at is null
     and otp_expires_at > now();

  select * into v_purchase from public.otp_purchases
    where user_id = p_user_id
      and status = 'confirmed'
      and otp_used_at is null
      and otp_expires_at > now()
    order by created_at desc limit 1;

  if found then
    perform public.log_verification_attempt('withdrawal', null, null, p_user_id, 'invalid_code', v_purchase.otp_attempts);
    if v_purchase.otp_attempts >= v_max_attempts then
      update public.otp_purchases
         set status = 'failed', failure_reason = 'Too many invalid code attempts', updated_at = now()
       where user_id = p_user_id
         and status = 'confirmed'
         and otp_used_at is null
         and otp_expires_at > now()
         and otp_attempts >= v_max_attempts;
      return jsonb_build_object('result', 'INVALID', 'reason', 'locked', 'attempts_left', 0);
    end if;
    return jsonb_build_object('result', 'INVALID', 'reason', 'invalid',
                              'attempts_left', greatest(v_max_attempts - v_purchase.otp_attempts, 0));
  end if;

  perform public.log_verification_attempt('withdrawal', null, null, p_user_id, 'no_code', 0);
  return jsonb_build_object('result', 'INVALID', 'reason', 'none');
end;
$$;

revoke execute on function public.withdrawal_check_otp(uuid, text) from public, anon, authenticated;

-- ===========================================================================
-- 5. Customer: withdrawal configuration
-- ===========================================================================
create or replace function public.customer_get_withdrawal_config(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_currency text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  select code into v_currency from public.currencies where is_base = true limit 1;
  return jsonb_build_object(
    'methods', public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb),
    'fee', public.withdrawal_setting_number('withdrawal_fee', 0),
    'min', public.withdrawal_setting_number('withdrawal_min_amount', 0),
    'max', public.withdrawal_setting_number('withdrawal_max_amount', 0),
    'otp_required', public.withdrawal_setting_bool('otp_required_for_transfers', true),
    'currency', coalesce(v_currency, 'USD')
  );
end;
$$;

-- ===========================================================================
-- 6. Customer: create withdrawal (the single enforcement point)
--    - PIN, outgoing restriction, account, method availability, limits and
--      balance are all validated here.
--    - When the admin OTP toggle is on (or missing - fail closed) a valid
--      purchased OTP must be supplied and is consumed atomically with the
--      debit: no row is ever created without it, and no client can skip it.
-- ===========================================================================
create or replace function public.customer_create_withdrawal(
  p_user_id            uuid,
  p_from_account_id    uuid,
  p_method             text,
  p_amount             numeric,
  p_recipient_label    text,
  p_recipient_details  jsonb default '{}'::jsonb,
  p_pin                text default null,
  p_otp_code           text default null,
  p_request_id         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_min numeric;
  v_max numeric;
  v_methods jsonb;
  v_method_cfg jsonb;
  v_otp_required boolean := true;
  v_check jsonb;
  v_wd public.withdrawals%rowtype;
  v_created boolean := true;
  v_label text;
  v_details jsonb;
  v_sender text;
  v_key text;
  v_val text;
  v_req text[];
  v_networks jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  -- Idempotent replay: return the existing row before touching the OTP.
  if p_request_id is not null then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object(
        'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
        'created', false, 'amount', v_wd.amount, 'currency', v_wd.currency,
        'fee', v_wd.fee, 'method', v_wd.method
      );
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_method is null or p_method not in (
    'usdt', 'btc', 'paypal', 'cashapp', 'wire', 'wise', 'payoneer', 'skrill', 'stripe'
  ) then
    raise exception 'INVALID_METHOD';
  end if;

  v_methods := public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb);
  v_method_cfg := v_methods -> p_method;
  if v_method_cfg is null or jsonb_typeof(v_method_cfg) <> 'object' then
    raise exception 'METHOD_UNAVAILABLE';
  end if;
  if coalesce((v_method_cfg ->> 'enabled')::boolean, false) is not true then
    raise exception 'METHOD_DISABLED';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_amount > 1000000000 then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;
  v_min := public.withdrawal_setting_number('withdrawal_min_amount', 0);
  v_max := public.withdrawal_setting_number('withdrawal_max_amount', 0);
  if v_min > 0 and p_amount < v_min then
    raise exception 'AMOUNT_BELOW_MINIMUM';
  end if;
  if v_max > 0 and p_amount > v_max then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;

  v_fee := public.withdrawal_setting_number('withdrawal_fee', 0);
  if v_fee is null or v_fee < 0 then
    v_fee := 0;
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Recipient validation: label, required fields per method, no credentials.
  v_label := nullif(trim(coalesce(p_recipient_label, '')), '');
  if v_label is null then
    raise exception 'RECIPIENT_REQUIRED';
  end if;
  if length(v_label) > 160 then
    raise exception 'RECIPIENT_TOO_LONG';
  end if;
  if p_recipient_details is null or jsonb_typeof(p_recipient_details) <> 'object' then
    raise exception 'RECIPIENT_DETAILS_REQUIRED';
  end if;
  if exists (
    select 1 from jsonb_object_keys(p_recipient_details) k
    where lower(k) in (
      'password', 'passcode', 'pin', 'ssn', 'social_security', 'private_key',
      'secret_key', 'seed', 'recovery_phrase', 'mnemonic', 'cvv', 'card_number'
    )
  ) then
    raise exception 'SENSITIVE_DETAILS_NOT_ALLOWED';
  end if;

  v_req := case p_method
    when 'usdt'     then array['address', 'network']
    when 'btc'      then array['address']
    when 'paypal'   then array['email']
    when 'cashapp'  then array['cashtag']
    when 'wire'     then array['beneficiary_name', 'bank_name', 'account_number', 'routing_number']
    when 'wise'     then array['recipient_name', 'email']
    when 'payoneer' then array['recipient_name', 'email']
    when 'skrill'   then array['recipient_name', 'email']
    when 'stripe'   then array['connected_account']
    else array[]::text[]
  end;

  foreach v_key in array v_req loop
    v_val := nullif(trim(coalesce(p_recipient_details ->> v_key, '')), '');
    if v_val is null then
      raise exception 'MISSING_FIELD:%', v_key;
    end if;
    if length(v_val) > 300 then
      raise exception 'FIELD_TOO_LONG:%', v_key;
    end if;
    if v_key = 'email' and v_val !~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' then
      raise exception 'INVALID_EMAIL';
    end if;
    if v_key = 'cashtag' and regexp_replace(v_val, '^\$', '') !~ '^[A-Za-z0-9_]{1,32}$' then
      raise exception 'INVALID_CASHTAG';
    end if;
  end loop;

  if p_method = 'usdt' then
    v_networks := coalesce(v_method_cfg -> 'networks', '[]'::jsonb);
    v_val := lower(nullif(trim(coalesce(p_recipient_details ->> 'network', '')), ''));
    if v_val is null then
      raise exception 'MISSING_FIELD:network';
    end if;
    if not exists (
      select 1 from jsonb_array_elements_text(v_networks) n where lower(n) = v_val
    ) then
      raise exception 'NETWORK_NOT_SUPPORTED';
    end if;
  end if;

  -- Admin OTP toggle: missing/invalid setting means REQUIRED (fail closed).
  v_otp_required := public.withdrawal_setting_bool('otp_required_for_transfers', true);
  if v_otp_required then
    if p_otp_code is null or trim(p_otp_code) = '' then
      raise exception 'OTP_REQUIRED';
    end if;
    v_check := public.withdrawal_check_otp(p_user_id, p_otp_code);
    if (v_check ->> 'result') <> 'OK' then
      return v_check;
    end if;
  end if;

  select full_name into v_sender from public.profiles where id = p_user_id;

  insert into public.withdrawals (
    reference, request_id, user_id, from_account_id, method,
    recipient_label, recipient_details, amount, fee, currency, status, otp_source
  ) values (
    public.generate_reference('WD'), p_request_id, p_user_id, p_from_account_id, p_method,
    v_label, p_recipient_details, p_amount, v_fee, v_account.currency, 'pending',
    case when v_otp_required then 'purchased_otp' else null end
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), v_account.currency);
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'withdrawal', 'debit', p_amount, v_account.currency,
      'pending', 'Withdrawal via ' || upper(p_method) || ' to ' || v_label,
      v_sender, v_label, v_fee, v_wd.id
    );
    perform public.notify_user(
      p_user_id, 'Withdrawal submitted',
      'Your withdrawal of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
      ' via ' || upper(p_method) || ' was submitted for review. Ref: ' || v_wd.reference || '.',
      'transfer'
    );
  end if;

  return jsonb_build_object(
    'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
    'created', v_created, 'amount', v_wd.amount, 'currency', v_wd.currency,
    'fee', v_wd.fee, 'method', v_wd.method
  );
end;
$$;

-- ===========================================================================
-- 7. Customer: list + cancel (cancel refunds while still pending/processing)
-- ===========================================================================
create or replace function public.customer_list_withdrawals(p_user_id uuid)
returns setof public.withdrawals
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  return query
    select * from public.withdrawals
    where user_id = p_user_id
    order by created_at desc
    limit 100;
end;
$$;

create or replace function public.customer_cancel_withdrawal(p_user_id uuid, p_withdrawal_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_wd public.withdrawals%rowtype;
  v_sender text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_wd from public.withdrawals
    where id = p_withdrawal_id and user_id = p_user_id
    for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;
  if v_wd.status not in ('pending', 'processing') then
    raise exception 'NOT_CANCELLABLE';
  end if;

  perform public.apply_balance_change(v_wd.from_account_id, v_wd.amount + v_wd.fee, v_wd.currency);
  update public.withdrawals
     set status = 'cancelled',
         failure_reason = coalesce(v_wd.failure_reason, 'Cancelled by customer'),
         updated_at = now()
   where id = v_wd.id;
  update public.transactions set status = 'cancelled', updated_at = now()
   where related_id = v_wd.id and direction = 'debit';

  select full_name into v_sender from public.profiles where id = p_user_id;
  perform public.record_transaction(
    p_user_id, v_wd.from_account_id, 'reversal', 'credit',
    v_wd.amount + v_wd.fee, v_wd.currency, 'completed',
    'Refund - cancelled withdrawal ' || v_wd.reference,
    'MeridianTrustRegion', coalesce(v_sender, 'Customer'), 0, v_wd.id
  );
  perform public.notify_user(
    p_user_id, 'Withdrawal cancelled',
    'Withdrawal ' || v_wd.reference || ' was cancelled and ' ||
    to_char(v_wd.amount + v_wd.fee, 'FM9,999,999,990.00') || ' ' || v_wd.currency ||
    ' was returned to your account.', 'transfer'
  );

  return jsonb_build_object('status', 'cancelled', 'id', v_wd.id, 'reference', v_wd.reference);
end;
$$;

-- ===========================================================================
-- 8. Admin: list + status updates with audit trail and refunds
-- ===========================================================================
create or replace function public.admin_list_withdrawals(
  p_token text, p_search text default '', p_status text default null,
  p_limit int default 100, p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select w.*, p.full_name as user_name, p.email as user_email
    from public.withdrawals w join public.profiles p on p.id = w.user_id
    where (p_search = '' or w.reference ilike '%' || p_search || '%'
           or w.recipient_label ilike '%' || p_search || '%'
           or p.email ilike '%' || p_search || '%')
      and (p_status is null or w.status = p_status)
    order by w.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_update_withdrawal(
  p_token text, p_withdrawal_id uuid, p_status text, p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_wd public.withdrawals%rowtype;
  v_refund boolean := false;
  v_user_name text;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_wd from public.withdrawals where id = p_withdrawal_id for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;

  if v_wd.status = p_status then
    return;
  end if;

  if not (
    (v_wd.status = 'pending'     and p_status in ('processing', 'completed', 'failed', 'cancelled')) or
    (v_wd.status = 'processing'  and p_status in ('completed', 'failed', 'cancelled')) or
    (v_wd.status = 'completed'   and p_status = 'reversed')
  ) then
    raise exception 'INVALID_STATUS_TRANSITION';
  end if;

  v_refund := p_status in ('failed', 'cancelled', 'reversed');
  select to_jsonb(w) into v_old from public.withdrawals w where id = p_withdrawal_id;

  update public.withdrawals
     set status = p_status,
         failure_reason = case
           when p_status in ('failed', 'cancelled', 'reversed')
             then coalesce(nullif(trim(p_reason), ''), failure_reason, p_status)
           else failure_reason
         end,
         completed_at = case when p_status = 'completed' then now() else completed_at end,
         updated_at = now()
   where id = p_withdrawal_id;

  update public.transactions set status = p_status, updated_at = now()
   where related_id = p_withdrawal_id and direction = 'debit';

  if v_refund then
    perform public.apply_balance_change(v_wd.from_account_id, v_wd.amount + v_wd.fee, v_wd.currency);
    select full_name into v_user_name from public.profiles where id = v_wd.user_id;
    perform public.record_transaction(
      v_wd.user_id, v_wd.from_account_id, 'reversal', 'credit',
      v_wd.amount + v_wd.fee, v_wd.currency, 'completed',
      'Refund - withdrawal ' || v_wd.reference || ' (' || p_status || ')',
      'MeridianTrustRegion', coalesce(v_user_name, 'Customer'), 0, v_wd.id
    );
  end if;

  if p_status = 'completed' then
    perform public.notify_user(
      v_wd.user_id, 'Withdrawal completed',
      'Your withdrawal of ' || to_char(v_wd.amount, 'FM9,999,999,990.00') || ' ' || v_wd.currency ||
      ' via ' || upper(v_wd.method) || ' has been completed. Ref: ' || v_wd.reference || '.', 'transfer'
    );
  elsif p_status in ('failed', 'cancelled', 'reversed') then
    perform public.notify_user(
      v_wd.user_id, 'Withdrawal ' || p_status,
      'Withdrawal ' || v_wd.reference || ' is now ' || p_status || '. ' ||
      case when v_refund then to_char(v_wd.amount + v_wd.fee, 'FM9,999,999,990.00') || ' ' || v_wd.currency || ' was returned to your account.' else '' end,
      'transfer'
    );
  end if;

  perform public.log_audit(
    p_token, 'UPDATE_STATUS', 'withdrawal', p_withdrawal_id::text, v_old,
    jsonb_build_object('status', p_status, 'reason', p_reason)
  );
end;
$$;

-- ===========================================================================
-- 9. Close the legacy local-transfer OTP bypass
--    The old local RPC always completed immediately and never consulted
--    otp_required_for_transfers. It is redefined here to enforce the same
--    server-side OTP check (fail closed) while keeping its legacy behaviour.
-- ===========================================================================
drop function if exists public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid);
drop function if exists public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text);

create or replace function public.create_local_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_account_number text,
  p_recipient_bank        text,
  p_amount                numeric,
  p_currency              text,
  p_description           text,
  p_internal_recipient    uuid default null,
  p_pin                   text default null,
  p_otp_code              text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_transfer public.local_transfers%rowtype;
  v_sender_name text;
  v_otp_required boolean := true;
  v_check jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances
    where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Admin OTP toggle: enforced here as well (fail closed on missing setting).
  v_otp_required := public.withdrawal_setting_bool('otp_required_for_transfers', true);
  if v_otp_required then
    if p_otp_code is null or trim(p_otp_code) = '' then
      raise exception 'OTP_REQUIRED';
    end if;
    v_check := public.withdrawal_check_otp(p_user_id, p_otp_code);
    if (v_check ->> 'result') <> 'OK' then
      return v_check;
    end if;
  end if;

  select full_name into v_sender_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, p_currency);

  insert into public.local_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_account_number,
    recipient_bank, amount, currency, fee, description, status, completed_at
  ) values (
    public.generate_reference('LT'), p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_account_number, p_recipient_bank, p_amount, p_currency, 0,
    p_description, 'completed', now()
  ) returning * into v_transfer;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'local_transfer', 'debit', p_amount, p_currency,
    'completed', coalesce(p_description, 'Local transfer'),
    v_sender_name, p_recipient_name, 0, v_transfer.id
  );

  if p_internal_recipient is not null then
    declare
      v_dest public.accounts%rowtype;
    begin
      select * into v_dest from public.accounts
        where user_id = p_internal_recipient and currency = p_currency
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_dest.id, p_amount, p_currency);
        perform public.record_transaction(
          p_internal_recipient, v_dest.id, 'local_transfer', 'credit', p_amount, p_currency,
          'completed', 'Incoming local transfer', p_recipient_name, v_sender_name, 0, v_transfer.id
        );
        perform public.notify_user(p_internal_recipient,
          'Transfer received',
          'You received ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
          ' from ' || coalesce(v_sender_name, 'a customer') || '.',
          'transfer');
      end if;
    end;
  end if;

  perform public.notify_user(p_user_id,
    'Transfer completed',
    'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' was completed. Ref: ' || v_transfer.reference || '.',
    'transfer');

  return jsonb_build_object(
    'result', 'OK', 'status', 'completed', 'id', v_transfer.id,
    'reference', v_transfer.reference, 'amount', v_transfer.amount,
    'currency', v_transfer.currency, 'fee', 0
  );
end;
$$;

-- ===========================================================================
-- 10. Grants
-- ===========================================================================
grant execute on function public.customer_get_withdrawal_config(uuid) to authenticated;
grant execute on function public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text, text) to authenticated;
grant execute on function public.customer_list_withdrawals(uuid) to authenticated;
grant execute on function public.customer_cancel_withdrawal(uuid, uuid) to authenticated;
grant execute on function public.admin_list_withdrawals(text, text, text, int, int) to anon, authenticated;
grant execute on function public.admin_update_withdrawal(text, uuid, text, text) to anon, authenticated;
grant execute on function public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text, text) to anon, authenticated;

-- ===========================================================================
-- >>> 028_user_currency_and_transfers.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 028
-- User-Specific Currency Management and Unified Transfer Terminology.
--
-- 1. Currencies & Exchange Rates:
--    Ensures support for the 5 major currencies:
--    USD (US Dollar - Base), EUR (Euro), GBP (British Pound), NGN (Nigerian Naira), CAD (Canadian Dollar).
--
-- 2. User-Specific Currency:
--    Enhances admin_set_user_currency to allow administrators to assign or update
--    any customer's preferred display currency (USD, EUR, GBP, NGN, CAD), or revert
--    to platform default currency. Each user's currency applies exclusively to their account.
--
-- 3. Unified Transfer Terminology:
--    Updates notifications, transaction descriptions, and settings to replace
--    legacy "Withdraw Funds" / "Withdrawal" terminology with "Transfer".
--
-- Safe to re-run (idempotent).

-- ===========================================================================
-- 1. Ensure 5 Major Currencies and Rates
-- ===========================================================================
insert into public.currencies (code, name, symbol, is_base, enabled) values
  ('USD', 'US Dollar',      '$',  true,  true),
  ('EUR', 'Euro',           '€',  false, true),
  ('GBP', 'British Pound',  '£',  false, true),
  ('NGN', 'Nigerian Naira', '₦',  false, true),
  ('CAD', 'Canadian Dollar','C$', false, true)
on conflict (code) do update
  set name = excluded.name,
      symbol = excluded.symbol,
      enabled = true;

insert into public.exchange_rates (base_currency, quote_currency, rate, fee_percent) values
  ('USD', 'EUR', 0.9200, 0.50),
  ('USD', 'GBP', 0.7900, 0.50),
  ('USD', 'NGN', 1580.00, 1.00),
  ('USD', 'CAD', 1.3700, 0.50),
  ('EUR', 'USD', 1.0870, 0.50),
  ('GBP', 'USD', 1.2660, 0.50),
  ('NGN', 'USD', 0.00063, 1.00),
  ('CAD', 'USD', 0.7300, 0.50)
on conflict (base_currency, quote_currency) do update
  set rate = excluded.rate,
      fee_percent = excluded.fee_percent;

-- Ensure display_currency column exists on profiles
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'profiles' and column_name = 'display_currency'
  ) then
    alter table public.profiles
      add column display_currency text default 'USD' references public.currencies (code);
  else
    alter table public.profiles alter column display_currency drop not null;
  end if;
end $$;

-- ===========================================================================
-- 2. Enhanced admin_set_user_currency
-- ===========================================================================
drop function if exists public.admin_set_user_currency(text, uuid, text);

create or replace function public.admin_set_user_currency(
  p_token text,
  p_user_id uuid,
  p_currency text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old     jsonb;
  v_new     jsonb;
  v_profile public.profiles%rowtype;
  v_code    text := upper(trim(coalesce(p_currency, '')));
  v_base    text;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;

  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  select code into v_base from public.currencies where is_base = true limit 1;
  if v_base is null then v_base := 'USD'; end if;

  -- If DEFAULT, empty, or NULL requested, reset to platform default currency
  if v_code = '' or v_code = 'DEFAULT' or v_code = 'NULL' then
    v_code := v_base;
  end if;

  if not exists (select 1 from public.currencies c where c.code = v_code and c.enabled) then
    raise exception 'CURRENCY_NOT_SUPPORTED: %', v_code;
  end if;

  update public.profiles
     set display_currency = v_code,
         updated_at       = now()
   where id = p_user_id
   returning * into v_profile;

  select to_jsonb(v_profile) into v_new;
  perform public.log_audit(p_token, 'UPDATE_CURRENCY', 'user', p_user_id::text,
    jsonb_build_object('display_currency', v_old ->> 'display_currency'),
    jsonb_build_object('display_currency', v_code));
  return v_new;
end;
$$;

grant execute on function public.admin_set_user_currency(text, uuid, text) to anon, authenticated;

-- ===========================================================================
-- 3. Transfer Terminology for customer_create_withdrawal
-- ===========================================================================
drop function if exists public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text, text);

create or replace function public.customer_create_withdrawal(
  p_user_id            uuid,
  p_from_account_id    uuid,
  p_method             text,
  p_amount             numeric,
  p_recipient_label    text,
  p_recipient_details  jsonb default '{}'::jsonb,
  p_pin                text default null,
  p_otp_code           text default null,
  p_request_id         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_min numeric;
  v_max numeric;
  v_methods jsonb;
  v_method_cfg jsonb;
  v_otp_required boolean := true;
  v_check jsonb;
  v_wd public.withdrawals%rowtype;
  v_created boolean := true;
  v_label text;
  v_details jsonb;
  v_sender text;
  v_key text;
  v_val text;
  v_req text[];
  v_networks jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  -- Idempotent replay: return the existing row before touching the OTP.
  if p_request_id is not null then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object(
        'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
        'created', false, 'amount', v_wd.amount, 'currency', v_wd.currency,
        'fee', v_wd.fee, 'method', v_wd.method
      );
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_method is null or p_method not in (
    'usdt', 'btc', 'paypal', 'cashapp', 'wire', 'wise', 'payoneer', 'skrill', 'stripe'
  ) then
    raise exception 'INVALID_METHOD';
  end if;

  v_methods := public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb);
  v_method_cfg := v_methods -> p_method;
  if v_method_cfg is null or jsonb_typeof(v_method_cfg) <> 'object' then
    raise exception 'METHOD_UNAVAILABLE';
  end if;
  if coalesce((v_method_cfg ->> 'enabled')::boolean, false) is not true then
    raise exception 'METHOD_DISABLED';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_amount > 1000000000 then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;
  v_min := public.withdrawal_setting_number('withdrawal_min_amount', 0);
  v_max := public.withdrawal_setting_number('withdrawal_max_amount', 0);
  if v_min > 0 and p_amount < v_min then
    raise exception 'AMOUNT_BELOW_MINIMUM';
  end if;
  if v_max > 0 and p_amount > v_max then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;

  v_fee := public.withdrawal_setting_number('withdrawal_fee', 0);
  if v_fee is null or v_fee < 0 then
    v_fee := 0;
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Recipient validation: label, required fields per method, no credentials.
  v_label := nullif(trim(coalesce(p_recipient_label, '')), '');
  if v_label is null then
    raise exception 'RECIPIENT_REQUIRED';
  end if;
  if length(v_label) > 160 then
    raise exception 'RECIPIENT_TOO_LONG';
  end if;
  if p_recipient_details is null or jsonb_typeof(p_recipient_details) <> 'object' then
    raise exception 'RECIPIENT_DETAILS_REQUIRED';
  end if;
  if exists (
    select 1 from jsonb_object_keys(p_recipient_details) k
    where lower(k) in (
      'password', 'passcode', 'pin', 'ssn', 'social_security', 'private_key',
      'secret_key', 'seed', 'recovery_phrase', 'mnemonic', 'cvv', 'card_number'
    )
  ) then
    raise exception 'SENSITIVE_DETAILS_NOT_ALLOWED';
  end if;

  v_req := case p_method
    when 'usdt'     then array['address', 'network']
    when 'btc'      then array['address']
    when 'paypal'   then array['email']
    when 'cashapp'  then array['cashtag']
    when 'wire'     then array['beneficiary_name', 'bank_name', 'account_number', 'routing_number']
    when 'wise'     then array['recipient_name', 'email']
    when 'payoneer' then array['recipient_name', 'email']
    when 'skrill'   then array['recipient_name', 'email']
    when 'stripe'   then array['connected_account']
    else array[]::text[]
  end;

  foreach v_key in array v_req loop
    v_val := nullif(trim(coalesce(p_recipient_details ->> v_key, '')), '');
    if v_val is null then
      raise exception 'MISSING_FIELD:%', v_key;
    end if;
    if length(v_val) > 300 then
      raise exception 'FIELD_TOO_LONG:%', v_key;
    end if;
    if v_key = 'email' and v_val !~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' then
      raise exception 'INVALID_EMAIL';
    end if;
    if v_key = 'cashtag' and regexp_replace(v_val, '^\$', '') !~ '^[A-Za-z0-9_]{1,32}$' then
      raise exception 'INVALID_CASHTAG';
    end if;
  end loop;

  if p_method = 'usdt' then
    v_networks := coalesce(v_method_cfg -> 'networks', '[]'::jsonb);
    v_val := lower(nullif(trim(coalesce(p_recipient_details ->> 'network', '')), ''));
    if v_val is null then
      raise exception 'MISSING_FIELD:network';
    end if;
    if not exists (
      select 1 from jsonb_array_elements_text(v_networks) n where lower(n) = v_val
    ) then
      raise exception 'NETWORK_NOT_SUPPORTED';
    end if;
  end if;

  -- Admin OTP toggle: missing/invalid setting means REQUIRED (fail closed).
  v_otp_required := public.withdrawal_setting_bool('otp_required_for_transfers', true);
  if v_otp_required then
    if p_otp_code is null or trim(p_otp_code) = '' then
      raise exception 'OTP_REQUIRED';
    end if;
    v_check := public.withdrawal_check_otp(p_user_id, p_otp_code);
    if (v_check ->> 'result') <> 'OK' then
      return v_check;
    end if;
  end if;

  select full_name into v_sender from public.profiles where id = p_user_id;

  insert into public.withdrawals (
    reference, request_id, user_id, from_account_id, method,
    recipient_label, recipient_details, amount, fee, currency, status, otp_source
  ) values (
    public.generate_reference('WD'), p_request_id, p_user_id, p_from_account_id, p_method,
    v_label, p_recipient_details, p_amount, v_fee, v_account.currency, 'pending',
    case when v_otp_required then 'purchased_otp' else null end
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), v_account.currency);
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'withdrawal', 'debit', p_amount, v_account.currency,
      'pending', 'Transfer via ' || upper(p_method) || ' to ' || v_label,
      v_sender, v_label, v_fee, v_wd.id
    );
    perform public.notify_user(
      p_user_id, 'Transfer submitted',
      'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
      ' via ' || upper(p_method) || ' was submitted for review. Ref: ' || v_wd.reference || '.',
      'transfer'
    );
  end if;

  return jsonb_build_object(
    'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
    'created', v_created, 'amount', v_wd.amount, 'currency', v_wd.currency,
    'fee', v_wd.fee, 'method', v_wd.method
  );
end;
$$;

grant execute on function public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text, text) to authenticated;

-- ===========================================================================
-- 4. Transfer Terminology for customer_cancel_withdrawal
-- ===========================================================================
drop function if exists public.customer_cancel_withdrawal(uuid, uuid);

create or replace function public.customer_cancel_withdrawal(p_user_id uuid, p_withdrawal_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_wd public.withdrawals%rowtype;
  v_sender text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_wd from public.withdrawals
    where id = p_withdrawal_id and user_id = p_user_id for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;

  if v_wd.status not in ('pending', 'processing') then
    raise exception 'CANNOT_CANCEL_IN_STATUS';
  end if;

  perform public.apply_balance_change(v_wd.from_account_id, v_wd.amount + v_wd.fee, v_wd.currency);
  update public.withdrawals
     set status = 'cancelled',
         failure_reason = coalesce(v_wd.failure_reason, 'Cancelled by customer'),
         updated_at = now()
   where id = v_wd.id;
  update public.transactions set status = 'cancelled', updated_at = now()
   where related_id = v_wd.id and direction = 'debit';

  select full_name into v_sender from public.profiles where id = p_user_id;
  perform public.record_transaction(
    p_user_id, v_wd.from_account_id, 'reversal', 'credit',
    v_wd.amount + v_wd.fee, v_wd.currency, 'completed',
    'Refund - cancelled transfer ' || v_wd.reference,
    'MeridianTrustRegion', coalesce(v_sender, 'Customer'), 0, v_wd.id
  );
  perform public.notify_user(
    p_user_id, 'Transfer cancelled',
    'Transfer ' || v_wd.reference || ' was cancelled and ' ||
    to_char(v_wd.amount + v_wd.fee, 'FM9,999,999,990.00') || ' ' || v_wd.currency ||
    ' was returned to your account.', 'transfer'
  );

  return jsonb_build_object('status', 'cancelled', 'id', v_wd.id, 'reference', v_wd.reference);
end;
$$;

grant execute on function public.customer_cancel_withdrawal(uuid, uuid) to authenticated;

-- ===========================================================================
-- 5. Transfer Terminology for admin_update_withdrawal
-- ===========================================================================
drop function if exists public.admin_update_withdrawal(text, uuid, text, text);

create or replace function public.admin_update_withdrawal(
  p_token text, p_withdrawal_id uuid, p_status text, p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_wd public.withdrawals%rowtype;
  v_refund boolean := false;
  v_user_name text;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_wd from public.withdrawals where id = p_withdrawal_id for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;

  if v_wd.status = p_status then
    return;
  end if;

  if not (
    (v_wd.status = 'pending'     and p_status in ('processing', 'completed', 'failed', 'cancelled')) or
    (v_wd.status = 'processing'  and p_status in ('completed', 'failed', 'cancelled')) or
    (v_wd.status = 'completed'   and p_status = 'reversed')
  ) then
    raise exception 'INVALID_STATUS_TRANSITION';
  end if;

  v_refund := p_status in ('failed', 'cancelled', 'reversed');
  select to_jsonb(w) into v_old from public.withdrawals w where id = p_withdrawal_id;

  update public.withdrawals
     set status = p_status,
         failure_reason = case
           when p_status in ('failed', 'cancelled', 'reversed')
             then coalesce(nullif(trim(p_reason), ''), failure_reason, p_status)
           else failure_reason
         end,
         completed_at = case when p_status = 'completed' then now() else completed_at end,
         updated_at = now()
   where id = p_withdrawal_id;

  update public.transactions set status = p_status, updated_at = now()
   where related_id = p_withdrawal_id and direction = 'debit';

  if v_refund then
    perform public.apply_balance_change(v_wd.from_account_id, v_wd.amount + v_wd.fee, v_wd.currency);
    select full_name into v_user_name from public.profiles where id = v_wd.user_id;
    perform public.record_transaction(
      v_wd.user_id, v_wd.from_account_id, 'reversal', 'credit',
      v_wd.amount + v_wd.fee, v_wd.currency, 'completed',
      'Refund - transfer ' || v_wd.reference || ' (' || p_status || ')',
      'MeridianTrustRegion', coalesce(v_user_name, 'Customer'), 0, v_wd.id
    );
  end if;

  if p_status = 'completed' then
    perform public.notify_user(
      v_wd.user_id, 'Transfer completed',
      'Your transfer of ' || to_char(v_wd.amount, 'FM9,999,999,990.00') || ' ' || v_wd.currency ||
      ' via ' || upper(v_wd.method) || ' has been completed. Ref: ' || v_wd.reference || '.', 'transfer'
    );
  elsif p_status in ('failed', 'cancelled', 'reversed') then
    perform public.notify_user(
      v_wd.user_id, 'Transfer ' || p_status,
      'Transfer ' || v_wd.reference || ' is now ' || p_status || '. ' ||
      case when v_refund then to_char(v_wd.amount + v_wd.fee, 'FM9,999,999,990.00') || ' ' || v_wd.currency || ' was returned to your account.' else '' end,
      'transfer'
    );
  end if;

  perform public.log_audit(
    p_token, 'UPDATE_STATUS', 'transfer', p_withdrawal_id::text, v_old,
    jsonb_build_object('status', p_status, 'reason', p_reason)
  );
end;
$$;

grant execute on function public.admin_update_withdrawal(text, uuid, text, text) to anon, authenticated;

-- ===========================================================================
-- >>> 030_remove_otp_purchase.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 030
-- Removes the paid "OTP purchase" flow (Bitcoin-denominated verification code
-- sales) from the backend, while KEEPING the legitimate security features:
--   * 4-digit security PIN on all money movement
--   * admin-issued per-transfer verification codes for international transfers
--     and crypto withdrawals (transfer_verification_codes)
--
-- What this migration does:
--   1. Archives any existing otp_purchases rows to otp_purchases_archive,
--      then drops the OTP purchase RPCs and the otp_purchases table.
--   2. Deletes the OTP / MoonPay system_settings rows (including the Bitcoin
--      wallet address).
--   3. Drops the withdrawals.otp_source column and the withdrawal_check_otp
--      helper.
--   4. Restores customer_verify_transfer to the admin-issued-code-only version
--      (migration 016 behaviour) and redefines the transfer-creation RPCs so
--      they never depend on a purchased code:
--        - international transfers and crypto withdrawals are always created
--          in 'awaiting_admin_verification' and released when staff issue a
--          per-transfer code;
--        - unified withdrawals and local transfers require only the PIN.
--
-- Idempotent: safe to re-run. Archiving uses IF NOT EXISTS and all function
-- changes use CREATE OR REPLACE / DROP ... IF EXISTS.
--
-- NOTE: Run this during a maintenance window. Existing confirmed OTP codes stop
-- working immediately; customers use the PIN + admin verification instead.

-- ===========================================================================
-- 1. Drop OTP purchase RPCs (they reference otp_purchases)
-- ===========================================================================
drop function if exists public.customer_get_otp_purchase_settings();
drop function if exists public.customer_create_otp_purchase(uuid, text);
drop function if exists public.customer_submit_otp_payment(uuid, text);
drop function if exists public.customer_cancel_otp_purchase(uuid);
drop function if exists public.customer_list_otp_purchases(uuid);
drop function if exists public.admin_list_otp_purchases(text);
drop function if exists public.admin_verify_otp_purchase(text, uuid, text, text);

-- ===========================================================================
-- 2. Archive + drop otp_purchases
-- ===========================================================================
do $$
begin
  if to_regclass('public.otp_purchases') is not null then
    execute 'create table if not exists public.otp_purchases_archive as table public.otp_purchases';
    -- Archive is internal only: no customer or anon access.
    execute 'revoke all on public.otp_purchases_archive from anon, authenticated';
    execute 'drop table public.otp_purchases cascade';
  end if;
end $$;

-- ===========================================================================
-- 3. Remove OTP / MoonPay settings (includes the Bitcoin wallet address)
-- ===========================================================================
delete from public.system_settings
 where key in (
   'otp_required_for_transfers',
   'otp_purchase_price_usd',
   'otp_btc_wallet_address',
   'otp_btc_usd_rate',
   'otp_quote_ttl_minutes',
   'otp_code_validity_days',
   'moonpay_public_key'
 );

-- ===========================================================================
-- 4. Remove OTP helpers / column
-- ===========================================================================
drop function if exists public.withdrawal_check_otp(uuid, text);
drop function if exists public.release_verified_transfer(text, uuid, uuid, uuid, integer);

alter table public.withdrawals drop column if exists otp_source;

-- ===========================================================================
-- 5. customer_verify_transfer — admin-issued per-transfer code only
--    (restores the migration 016 implementation)
-- ===========================================================================
create or replace function public.customer_verify_transfer(
  p_transfer_type text,
  p_transfer_id   uuid,
  p_code          text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transfer_verification_codes%rowtype;
  v_hash text;
  v_fail integer;
  v_ref text;
  v_xfer public.international_transfers%rowtype;
  v_wd public.crypto_withdrawals%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_name text;
begin
  if p_transfer_type not in ('international_transfer', 'crypto_withdrawal') then
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  if p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  else
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_code from public.transfer_verification_codes
    where transfer_type = p_transfer_type and transfer_id = p_transfer_id and user_id = v_uid
    order by created_at desc limit 1
    for update;

  if not found then
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, null, v_uid, 'no_code', 0);
    return jsonb_build_object('status', 'no_code');
  end if;

  -- Exhausted attempts invalidates the code (before expiry is even checked).
  if v_code.status = 'active' and v_code.attempts >= v_code.max_attempts then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_code.max_attempts);
    return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
  end if;

  if v_code.status = 'used' then
    return jsonb_build_object('status', 'used');
  end if;
  if v_code.status = 'revoked' then
    return jsonb_build_object('status', 'revoked');
  end if;
  if v_code.status = 'expired' then
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.expires_at <= now() then
    update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
    perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'expired', v_code.attempts);
    return jsonb_build_object('status', 'expired');
  end if;

  v_hash := public.hash_verification_code(p_code);
  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transfer_verification_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    if v_fail >= v_code.max_attempts then
      update public.transfer_verification_codes set status = 'expired', updated_at = now() where id = v_code.id;
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'attempts_exceeded', v_fail);
      return jsonb_build_object('status', 'attempts_exceeded', 'attempts_left', 0);
    else
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'invalid_code', v_fail);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  -- Correct code: mark the code used and advance the transfer to processing.
  -- Funds are deducted NOW - never before verification completes.
  update public.transfer_verification_codes set status = 'used', used_at = now(), updated_at = now() where id = v_code.id;

  if p_transfer_type = 'international_transfer' then
    select * into v_xfer from public.international_transfers where id = p_transfer_id for update;
    select * into v_account from public.accounts where id = v_xfer.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_xfer.amount + v_xfer.fee) then
      update public.international_transfers set status = 'failed', updated_at = now() where id = v_xfer.id;
      perform public.notify_user(v_uid, 'International transfer failed',
        'Transfer ' || v_xfer.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'failed_insufficient_funds', v_code.attempts + 1);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_xfer.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_xfer.amount + v_xfer.fee), v_account.currency);
    update public.international_transfers set status = 'processing', updated_at = now() where id = v_xfer.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'international_transfer', 'debit', v_xfer.amount, v_account.currency,
      'processing', coalesce(v_xfer.purpose, 'International transfer'), v_name,
      v_xfer.recipient_name || ' (' || v_xfer.recipient_country || ')', v_xfer.fee, v_xfer.id);
    perform public.notify_user(v_uid, 'International transfer verified',
      'Transfer ' || v_xfer.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_xfer.reference;
  else
    select * into v_wd from public.crypto_withdrawals where id = p_transfer_id for update;
    select * into v_account from public.accounts where id = v_wd.from_account_id for update;
    select available_balance into v_balance from public.account_balances where account_id = v_account.id;
    if v_balance is null or v_balance < (v_wd.amount_fiat + v_wd.fee) then
      update public.crypto_withdrawals set status = 'failed', updated_at = now() where id = v_wd.id;
      perform public.notify_user(v_uid, 'Crypto withdrawal failed',
        'Withdrawal ' || v_wd.reference || ' could not be processed due to insufficient funds.', 'transfer');
      perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'failed_insufficient_funds', v_code.attempts + 1);
      return jsonb_build_object('status', 'failed_insufficient_funds', 'reference', v_wd.reference);
    end if;
    perform public.apply_balance_change(v_account.id, -(v_wd.amount_fiat + v_wd.fee), v_account.currency);
    update public.crypto_withdrawals set status = 'processing', updated_at = now() where id = v_wd.id;
    select full_name into v_name from public.profiles where id = v_uid;
    perform public.record_transaction(
      v_uid, v_account.id, 'withdrawal', 'debit', v_wd.amount_fiat, v_account.currency,
      'processing', 'Crypto withdrawal ' || v_wd.amount || ' ' || v_wd.asset, v_name,
      v_wd.wallet_address, v_wd.fee, v_wd.id);
    perform public.notify_user(v_uid, 'Crypto withdrawal verified',
      'Withdrawal ' || v_wd.reference || ' has been verified and is now processing.', 'transfer');
    v_ref := v_wd.reference;
  end if;

  perform public.log_verification_attempt(p_transfer_type, p_transfer_id, v_code.id, v_uid, 'success', v_code.attempts + 1);
  return jsonb_build_object('status', 'ok', 'reference', v_ref, 'transfer_id', p_transfer_id::text);
end;
$$;

-- ===========================================================================
-- 6. create_international_transfer — always awaiting admin verification
-- ===========================================================================
create or replace function public.create_international_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_bank        text,
  p_recipient_account_number text,
  p_swift_code            text,
  p_recipient_country     text,
  p_amount                numeric,
  p_currency              text,
  p_purpose               text default null,
  p_pin                   text default null,
  p_request_id            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_xfer public.international_transfers;
  v_created boolean := true;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  insert into public.international_transfers (
    reference, request_id, user_id, from_account_id, recipient_name, recipient_bank,
    recipient_account_number, swift_code, recipient_country, purpose, amount, currency,
    exchange_rate, fee, estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_request_id, p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_bank, p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose,
    p_amount, p_currency, 1, v_fee, now() + interval '2 days',
    'awaiting_admin_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_xfer;

  if not found then
    select * into v_xfer from public.international_transfers
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.notify_user(p_user_id,
      'International transfer submitted',
      'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
      ' to ' || p_recipient_name || ' was received and is awaiting administrative verification. Ref: ' ||
      v_xfer.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_xfer.id, 'reference', v_xfer.reference, 'status', v_xfer.status,
    'created', v_created, 'amount', p_amount, 'currency', p_currency, 'fee', v_fee
  );
end;
$$;

-- ===========================================================================
-- 7. create_crypto_withdrawal — always awaiting admin verification
-- ===========================================================================
create or replace function public.create_crypto_withdrawal(
  p_user_id         uuid,
  p_from_account_id uuid,
  p_asset           text,
  p_network         text,
  p_wallet_address  text,
  p_amount          numeric,
  p_pin             text default null,
  p_request_id      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_base text;
  v_asset public.crypto_assets%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_amount_fiat numeric;
  v_wd public.crypto_withdrawals;
  v_created boolean := true;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then v_base := 'USD'; end if;

  select * into v_asset from public.crypto_assets
    where asset = p_asset and network = p_network and is_enabled;
  if not found then
    raise exception 'ASSET_NOT_SUPPORTED';
  end if;
  if p_amount is null or p_amount < v_asset.min_amount or p_amount > v_asset.max_amount then
    raise exception 'ASSET_LIMIT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_base then
    raise exception 'CRYPTO_REQUIRES_BASE_CURRENCY';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 1) into v_fee
    from public.system_settings where key = 'crypto_withdrawal_fee';
  if v_fee is null then v_fee := 1; end if;

  v_amount_fiat := round(p_amount * v_asset.rate_usd, 2);
  if v_balance < (v_amount_fiat + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  insert into public.crypto_withdrawals (
    reference, request_id, user_id, from_account_id, asset, network, wallet_address,
    amount, amount_fiat, currency, rate, fee, status, completed_at
  ) values (
    public.generate_reference('CW'), p_request_id, p_user_id, p_from_account_id, p_asset, p_network,
    p_wallet_address, p_amount, v_amount_fiat, v_base, v_asset.rate_usd, v_fee,
    'awaiting_admin_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.crypto_withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.notify_user(p_user_id,
      'Crypto withdrawal submitted',
      'Your withdrawal of ' || p_amount || ' ' || p_asset || ' to ' || p_wallet_address ||
      ' was received and is awaiting administrative verification. Ref: ' || v_wd.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_wd.id, 'reference', v_wd.reference, 'status', v_wd.status,
    'created', v_created, 'amount', p_amount, 'asset', p_asset,
    'amount_fiat', v_amount_fiat, 'currency', v_base, 'fee', v_fee
  );
end;
$$;

-- ===========================================================================
-- 8. customer_get_withdrawal_config — no OTP requirement flag
-- ===========================================================================
create or replace function public.customer_get_withdrawal_config(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_currency text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  select code into v_currency from public.currencies where is_base = true limit 1;
  return jsonb_build_object(
    'methods', public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb),
    'fee', public.withdrawal_setting_number('withdrawal_fee', 0),
    'min', public.withdrawal_setting_number('withdrawal_min_amount', 0),
    'max', public.withdrawal_setting_number('withdrawal_max_amount', 0),
    'currency', coalesce(v_currency, 'USD')
  );
end;
$$;

-- ===========================================================================
-- 9. customer_create_withdrawal — PIN + balance + method checks only
--    (drops p_otp_code and the otp_source column)
-- ===========================================================================
drop function if exists public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text, text);

create or replace function public.customer_create_withdrawal(
  p_user_id            uuid,
  p_from_account_id    uuid,
  p_method             text,
  p_amount             numeric,
  p_recipient_label    text,
  p_recipient_details  jsonb default '{}'::jsonb,
  p_pin                text default null,
  p_request_id         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_min numeric;
  v_max numeric;
  v_methods jsonb;
  v_method_cfg jsonb;
  v_wd public.withdrawals%rowtype;
  v_created boolean := true;
  v_label text;
  v_sender text;
  v_key text;
  v_val text;
  v_req text[];
  v_networks jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  -- Idempotent replay: return the existing row.
  if p_request_id is not null then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object(
        'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
        'created', false, 'amount', v_wd.amount, 'currency', v_wd.currency,
        'fee', v_wd.fee, 'method', v_wd.method
      );
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_method is null or p_method not in (
    'usdt', 'btc', 'paypal', 'cashapp', 'wire', 'wise', 'payoneer', 'skrill', 'stripe'
  ) then
    raise exception 'INVALID_METHOD';
  end if;

  v_methods := public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb);
  v_method_cfg := v_methods -> p_method;
  if v_method_cfg is null or jsonb_typeof(v_method_cfg) <> 'object' then
    raise exception 'METHOD_UNAVAILABLE';
  end if;
  if coalesce((v_method_cfg ->> 'enabled')::boolean, false) is not true then
    raise exception 'METHOD_DISABLED';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_amount > 1000000000 then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;
  v_min := public.withdrawal_setting_number('withdrawal_min_amount', 0);
  v_max := public.withdrawal_setting_number('withdrawal_max_amount', 0);
  if v_min > 0 and p_amount < v_min then
    raise exception 'AMOUNT_BELOW_MINIMUM';
  end if;
  if v_max > 0 and p_amount > v_max then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;

  v_fee := public.withdrawal_setting_number('withdrawal_fee', 0);
  if v_fee is null or v_fee < 0 then
    v_fee := 0;
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  -- Recipient validation: label, required fields per method, no credentials.
  v_label := nullif(trim(coalesce(p_recipient_label, '')), '');
  if v_label is null then
    raise exception 'RECIPIENT_REQUIRED';
  end if;
  if length(v_label) > 160 then
    raise exception 'RECIPIENT_TOO_LONG';
  end if;
  if p_recipient_details is null or jsonb_typeof(p_recipient_details) <> 'object' then
    raise exception 'RECIPIENT_DETAILS_REQUIRED';
  end if;
  if exists (
    select 1 from jsonb_object_keys(p_recipient_details) k
    where lower(k) in (
      'password', 'passcode', 'pin', 'ssn', 'social_security', 'private_key',
      'secret_key', 'seed', 'recovery_phrase', 'mnemonic', 'cvv', 'card_number'
    )
  ) then
    raise exception 'SENSITIVE_DETAILS_NOT_ALLOWED';
  end if;

  v_req := case p_method
    when 'usdt'     then array['address', 'network']
    when 'btc'      then array['address']
    when 'paypal'   then array['email']
    when 'cashapp'  then array['cashtag']
    when 'wire'     then array['beneficiary_name', 'bank_name', 'account_number', 'routing_number']
    when 'wise'     then array['recipient_name', 'email']
    when 'payoneer' then array['recipient_name', 'email']
    when 'skrill'   then array['recipient_name', 'email']
    when 'stripe'   then array['connected_account']
    else array[]::text[]
  end;

  foreach v_key in array v_req loop
    v_val := nullif(trim(coalesce(p_recipient_details ->> v_key, '')), '');
    if v_val is null then
      raise exception 'MISSING_FIELD:%', v_key;
    end if;
    if length(v_val) > 300 then
      raise exception 'FIELD_TOO_LONG:%', v_key;
    end if;
    if v_key = 'email' and v_val !~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' then
      raise exception 'INVALID_EMAIL';
    end if;
    if v_key = 'cashtag' and regexp_replace(v_val, '^\$', '') !~ '^[A-Za-z0-9_]{1,32}$' then
      raise exception 'INVALID_CASHTAG';
    end if;
  end loop;

  if p_method = 'usdt' then
    v_networks := coalesce(v_method_cfg -> 'networks', '[]'::jsonb);
    v_val := lower(nullif(trim(coalesce(p_recipient_details ->> 'network', '')), ''));
    if v_val is null then
      raise exception 'MISSING_FIELD:network';
    end if;
    if not exists (
      select 1 from jsonb_array_elements_text(v_networks) n where lower(n) = v_val
    ) then
      raise exception 'NETWORK_NOT_SUPPORTED';
    end if;
  end if;

  select full_name into v_sender from public.profiles where id = p_user_id;

  insert into public.withdrawals (
    reference, request_id, user_id, from_account_id, method,
    recipient_label, recipient_details, amount, fee, currency, status
  ) values (
    public.generate_reference('WD'), p_request_id, p_user_id, p_from_account_id, p_method,
    v_label, p_recipient_details, p_amount, v_fee, v_account.currency, 'pending'
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), v_account.currency);
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'withdrawal', 'debit', p_amount, v_account.currency,
      'pending', 'Transfer via ' || upper(p_method) || ' to ' || v_label,
      v_sender, v_label, v_fee, v_wd.id
    );
    perform public.notify_user(
      p_user_id, 'Transfer submitted',
      'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
      ' via ' || upper(p_method) || ' was submitted for review. Ref: ' || v_wd.reference || '.',
      'transfer'
    );
  end if;

  return jsonb_build_object(
    'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
    'created', v_created, 'amount', v_wd.amount, 'currency', v_wd.currency,
    'fee', v_wd.fee, 'method', v_wd.method
  );
end;
$$;

-- ===========================================================================
-- 10. create_local_transfer — PIN only (drops p_otp_code)
-- ===========================================================================
drop function if exists public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text, text);

create or replace function public.create_local_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_account_number text,
  p_recipient_bank        text,
  p_amount                numeric,
  p_currency              text,
  p_description           text,
  p_internal_recipient    uuid default null,
  p_pin                   text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_transfer public.local_transfers%rowtype;
  v_sender_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances
    where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_sender_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, p_currency);

  insert into public.local_transfers (
    reference, user_id, from_account_id, recipient_name, recipient_account_number,
    recipient_bank, amount, currency, fee, description, status, completed_at
  ) values (
    public.generate_reference('LT'), p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_account_number, p_recipient_bank, p_amount, p_currency, 0,
    p_description, 'completed', now()
  ) returning * into v_transfer;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'local_transfer', 'debit', p_amount, p_currency,
    'completed', coalesce(p_description, 'Local transfer'),
    v_sender_name, p_recipient_name, 0, v_transfer.id
  );

  if p_internal_recipient is not null then
    declare
      v_dest public.accounts%rowtype;
    begin
      select * into v_dest from public.accounts
        where user_id = p_internal_recipient and currency = p_currency
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_dest.id, p_amount, p_currency);
        perform public.record_transaction(
          p_internal_recipient, v_dest.id, 'local_transfer', 'credit', p_amount, p_currency,
          'completed', 'Incoming local transfer', p_recipient_name, v_sender_name, 0, v_transfer.id
        );
        perform public.notify_user(p_internal_recipient,
          'Transfer received',
          'You received ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
          ' from ' || coalesce(v_sender_name, 'a customer') || '.',
          'transfer');
      end if;
    end;
  end if;

  perform public.notify_user(p_user_id,
    'Transfer completed',
    'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
    ' to ' || p_recipient_name || ' was completed. Ref: ' || v_transfer.reference || '.',
    'transfer');

  return jsonb_build_object(
    'result', 'OK', 'status', 'completed', 'id', v_transfer.id,
    'reference', v_transfer.reference, 'amount', v_transfer.amount,
    'currency', v_transfer.currency, 'fee', 0
  );
end;
$$;

-- ===========================================================================
-- 11. Grants
-- ===========================================================================
grant execute on function public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text) to authenticated;
grant execute on function public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text) to authenticated;
grant execute on function public.customer_verify_transfer(text, uuid, text) to authenticated;
grant execute on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text) to authenticated;
grant execute on function public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text) to authenticated;
grant execute on function public.customer_get_withdrawal_config(uuid) to authenticated;

-- ===========================================================================
-- >>> 031_remove_fabricated_transactions.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 031
-- Removes fabricated customer-specific transaction histories that were seeded
-- by the old demo migrations (020 and 029). Those seeds have been moved out of
-- the production migration path into supabase/demo/ and MUST NOT be applied to
-- a production database.
--
-- This migration is intentionally conservative:
--   * It only targets rows that (a) belong to one of the two known demo
--     accounts AND (b) carry a synthetic seed reference prefix
--     (NTB-MK / NTB-ME / MTR-MK / MTR-ME). Legitimate customer transactions are
--     never touched.
--   * Every removed row is first copied to public.fabricated_transactions_archive
--     with an archived_at timestamp and a reason, so the change is reversible.
--   * The affected account balances are reduced by the exact net contribution
--     of the removed rows (credits minus debits), floored at zero. No account
--     is deleted or reset.
--   * The whole operation is one atomic statement: any failure rolls back the
--     archive, the balance adjustment, and the deletes together.
--
-- Idempotent: re-running after a successful run finds no matching rows and is a
-- no-op. If a row was previously archived but not deleted, it is deleted and
-- the balance is adjusted exactly once.
--
-- REVIEW BEFORE RUNNING:
--   Confirm the two email addresses below are indeed the demo accounts in your
--   database (they were hardcoded in the original seed migrations). If your
--   database never ran 020/029, this migration is a harmless no-op.

-- ===========================================================================
-- 1. Archive table (internal only)
-- ===========================================================================
create table if not exists public.fabricated_transactions_archive (
  like public.transactions including defaults
);

alter table public.fabricated_transactions_archive
  add column if not exists archived_at timestamptz not null default now(),
  add column if not exists archive_reason text;

create unique index if not exists fabricated_transactions_archive_id_key
  on public.fabricated_transactions_archive (id);

alter table public.fabricated_transactions_archive enable row level security;
revoke all on public.fabricated_transactions_archive from anon, authenticated;

-- ===========================================================================
-- 2. Archive + delete the fabricated rows and reverse their balance effect
-- ===========================================================================
with targets as (
  select t.id, t.account_id, t.amount, t.direction
    from public.transactions t
    join public.profiles p on p.id = t.user_id
   where lower(p.email) in (
           'ramirezsally2345@gmail.com',
           'maryelizabeth04679@gmail.com'
         )
     and (
           t.reference like 'NTB-MK%'
        or t.reference like 'NTB-ME%'
        or t.reference like 'MTR-MK%'
        or t.reference like 'MTR-ME%'
     )
),
archived as (
  insert into public.fabricated_transactions_archive
  select t.*, now(), 'Removed fabricated seed history (migration 031)'
    from public.transactions t
    join targets x on x.id = t.id
  on conflict (id) do nothing
  returning 1
),
net as (
  select account_id,
         sum(case when direction = 'credit' then amount else -amount end) as net_amount
    from targets
   group by account_id
),
adjusted as (
  update public.account_balances b
     set available_balance = greatest(0, b.available_balance - n.net_amount),
         ledger_balance    = greatest(0, b.ledger_balance    - n.net_amount),
         updated_at        = now()
    from net n
   where b.account_id = n.account_id
  returning 1
)
delete from public.transactions t
 using targets x
 where t.id = x.id;

-- ===========================================================================
-- 3. Report (visible in migration logs)
-- ===========================================================================
do $$
declare
  v_archived int;
  v_remaining int;
begin
  select count(*) into v_archived
    from public.fabricated_transactions_archive
   where archive_reason = 'Removed fabricated seed history (migration 031)';

  select count(*) into v_remaining
    from public.transactions t
    join public.profiles p on p.id = t.user_id
   where lower(p.email) in (
           'ramirezsally2345@gmail.com',
           'maryelizabeth04679@gmail.com'
         )
     and (
           t.reference like 'NTB-MK%'
        or t.reference like 'NTB-ME%'
        or t.reference like 'MTR-MK%'
        or t.reference like 'MTR-ME%'
     );

  raise notice '031: % fabricated transaction(s) archived; % remaining matching row(s).', v_archived, v_remaining;
end $$;

-- ===========================================================================
-- >>> 032_contact_messages.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 032
-- Adds a real, working contact form backend and aligns the stored bank name.
--
--   * public.contact_messages stores messages submitted from contact.html.
--   * RLS: anyone (anon/authenticated) may INSERT a message, but only staff
--     (service role / admin) can read them. This makes the public form work
--     without exposing submitted messages to other visitors.
--   * Basic server-side validation is enforced by CHECK constraints and a
--     trigger that trims/normalises input.
--   * Updates the system_settings 'bank_name' to the new brand.
--
-- Idempotent: safe to re-run.

-- ===========================================================================
-- 1. contact_messages
-- ===========================================================================
create table if not exists public.contact_messages (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 120),
  email       text not null check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$'),
  subject     text check (subject is null or char_length(subject) <= 200),
  message     text not null check (char_length(message) between 1 and 5000),
  status      text not null default 'new' check (status in ('new', 'in_progress', 'resolved')),
  ip_hash     text,
  created_at  timestamptz not null default now()
);

create index if not exists contact_messages_created_at_idx
  on public.contact_messages (created_at desc);
create index if not exists contact_messages_status_idx
  on public.contact_messages (status);

alter table public.contact_messages enable row level security;

-- Public can submit a message...
drop policy if exists "contact_messages_public_insert" on public.contact_messages;
create policy "contact_messages_public_insert"
  on public.contact_messages
  for insert
  to anon, authenticated
  with check (
    status = 'new'
    and char_length(name) between 1 and 120
    and char_length(message) between 1 and 5000
  );

-- ...but cannot read, update, or delete messages (staff use the service role).
drop policy if exists "contact_messages_no_public_select" on public.contact_messages;
create policy "contact_messages_no_public_select"
  on public.contact_messages
  for select
  to anon, authenticated
  using (false);

-- ===========================================================================
-- 2. Trim/normalise input before insert
-- ===========================================================================
create or replace function public.contact_messages_normalise()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.name    := trim(coalesce(new.name, ''));
  new.email   := lower(trim(coalesce(new.email, '')));
  new.subject := nullif(trim(coalesce(new.subject, '')), '');
  new.message := trim(coalesce(new.message, ''));
  if new.name = '' or new.message = '' or new.email = '' then
    raise exception 'INVALID_CONTACT_MESSAGE';
  end if;
  return new;
end;
$$;

drop trigger if exists contact_messages_normalise_trg on public.contact_messages;
create trigger contact_messages_normalise_trg
  before insert on public.contact_messages
  for each row execute function public.contact_messages_normalise();

grant insert on public.contact_messages to anon, authenticated;
revoke select, update, delete on public.contact_messages from anon, authenticated;

-- ===========================================================================
-- 3. Align stored bank name with the rebrand
-- ===========================================================================
insert into public.system_settings (key, value)
values ('bank_name', '"MeridianTrustRegion"'::jsonb)
on conflict (key) do update set value = excluded.value;
-- ===========================================================================
-- >>> 033_transaction_codes_itp_imf.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 033
-- ITP / IMF transaction security codes + integration with all money movement.
--
--   ITP  = Internal Transfer Preliminary Code  -> unlocks a transfer/withdrawal
--   IMF  = International Money Financial Code  -> completes a transfer/withdrawal
--
-- Both codes are issued by admins to a specific customer, are hashed at rest,
-- single-use by default, expiring, attempt-limited, and revocable. The backend
-- enforces them; the UI only reflects the state.
--
-- Flow enforced server-side:
--   1. customer_unlock_with_itp(code) validates the ITP and opens a short
--      "unlock window" for that customer (attempts persist on failure).
--   2. The create_* transfer RPCs require a valid unlock window (consume the
--      ITP) and create the transfer in 'awaiting_imf_verification'. Funds are
--      held (debited) at creation so the balance cannot be double-spent.
--   3. customer_verify_imf(...) validates the IMF, finalises the transfer
--      (status -> completed, related transaction -> completed, internal
--      recipients credited) and consumes the IMF.
--
-- Idempotent: all objects use IF NOT EXISTS / CREATE OR REPLACE / DROP IF EXISTS.

-- ===========================================================================
-- 1. Status vocabularies: add 'awaiting_imf_verification'
-- ===========================================================================
alter table public.transactions drop constraint if exists transactions_status_check;
alter table public.transactions
  add constraint transactions_status_check check (status in (
    'pending', 'awaiting_admin_verification', 'awaiting_imf_verification',
    'processing', 'completed', 'failed', 'cancelled', 'rejected', 'reversed'
  ));

alter table public.local_transfers drop constraint if exists local_transfers_status_check;
alter table public.local_transfers
  add constraint local_transfers_status_check check (status in (
    'pending', 'awaiting_imf_verification', 'processing', 'completed',
    'failed', 'cancelled', 'reversed'
  ));

alter table public.withdrawals drop constraint if exists withdrawals_status_check;
alter table public.withdrawals
  add constraint withdrawals_status_check check (status in (
    'pending', 'awaiting_imf_verification', 'processing', 'completed',
    'failed', 'cancelled', 'rejected', 'reversed'
  ));

alter table public.international_transfers drop constraint if exists international_transfers_status_check;
alter table public.international_transfers
  add constraint international_transfers_status_check check (status in (
    'pending', 'awaiting_admin_verification', 'awaiting_imf_verification',
    'processing', 'completed', 'failed', 'cancelled', 'rejected', 'reversed'
  ));

alter table public.crypto_withdrawals drop constraint if exists crypto_withdrawals_status_check;
alter table public.crypto_withdrawals
  add constraint crypto_withdrawals_status_check check (status in (
    'pending', 'awaiting_admin_verification', 'awaiting_imf_verification',
    'processing', 'completed', 'failed', 'cancelled', 'rejected', 'reversed'
  ));

-- Extend transaction type vocabulary for the new dashboard features.
alter table public.transactions drop constraint if exists transactions_type_check;
alter table public.transactions
  add constraint transactions_type_check check (type in (
    'deposit', 'withdrawal', 'local_transfer', 'international_transfer',
    'currency_swap', 'loan_disbursement', 'loan_repayment',
    'fee', 'interest', 'reversal', 'adjustment',
    'bill_payment', 'cd_deposit', 'cd_redemption', 'savings_transfer',
    'savings_withdrawal', 'mortgage_disbursement', 'mortgage_payment'
  ));

-- Remember the internal recipient of a local transfer so it can be credited
-- when the IMF completes the transfer.
alter table public.local_transfers
  add column if not exists internal_recipient uuid references public.profiles (id);

-- Idempotency key for local transfers (prevents duplicate submissions).
alter table public.local_transfers add column if not exists request_id text;
create unique index if not exists uq_local_transfer_request
  on public.local_transfers (user_id, request_id) where request_id is not null;

-- ===========================================================================
-- 2. Code tables
-- ===========================================================================
create table if not exists public.transaction_codes (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null references public.profiles (id) on delete cascade,
  code_type             text not null check (code_type in ('itp', 'imf')),
  code_hash             text not null,
  code_prefix           text not null,
  expires_at            timestamptz not null,
  max_attempts          int not null default 5,
  attempts              int not null default 0,
  max_uses              int not null default 1,
  uses                  int not null default 0,
  validated_at          timestamptz,
  validation_expires_at timestamptz,
  status                text not null default 'active'
                        check (status in ('active', 'used', 'revoked', 'expired')),
  created_by            uuid references public.admin_users (id),
  used_at               timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);
create index if not exists idx_txn_codes_user_type
  on public.transaction_codes (user_id, code_type, status);
create index if not exists idx_txn_codes_status
  on public.transaction_codes (status);

create table if not exists public.transaction_code_logs (
  id         uuid primary key default gen_random_uuid(),
  code_id    uuid references public.transaction_codes (id) on delete set null,
  user_id    uuid references public.profiles (id) on delete cascade,
  code_type  text not null,
  event      text not null,
  details    jsonb,
  created_at timestamptz not null default now()
);
create index if not exists idx_txn_code_logs_user on public.transaction_code_logs (user_id);

-- Backend-only: no client policies.
alter table public.transaction_codes enable row level security;
revoke all on table public.transaction_codes from anon, authenticated;
alter table public.transaction_code_logs enable row level security;
revoke all on table public.transaction_code_logs from anon, authenticated;

-- ===========================================================================
-- 3. Internal helper: consume a validated ITP (called by create_* RPCs)
-- ===========================================================================
create or replace function public.consume_validated_itp(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code public.transaction_codes%rowtype;
begin
  select * into v_code from public.transaction_codes
    where user_id = p_user_id and code_type = 'itp' and status = 'active'
      and validation_expires_at is not null and validation_expires_at > now()
    order by validated_at desc nulls last
    limit 1
    for update;
  if not found then
    raise exception 'ITP_REQUIRED';
  end if;
  update public.transaction_codes
    set uses = uses + 1,
        status = case when uses + 1 >= max_uses then 'used' else 'active' end,
        used_at = case when uses + 1 >= max_uses then now() else used_at end,
        validated_at = null,
        validation_expires_at = null,
        updated_at = now()
  where id = v_code.id;
  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_code.id, p_user_id, 'itp', 'consumed',
          jsonb_build_object('reference', 'transfer_creation'));
end;
$$;
revoke execute on function public.consume_validated_itp(uuid) from public, anon, authenticated;

-- ===========================================================================
-- 4. Customer: ITP gate
-- ===========================================================================
create or replace function public.customer_itp_status()
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_active int;
  v_validated boolean;
begin
  if v_uid is null then
    raise exception 'FORBIDDEN';
  end if;
  select count(*) into v_active from public.transaction_codes
    where user_id = v_uid and code_type = 'itp' and status = 'active'
      and expires_at > now() and attempts < max_attempts;
  select exists(
    select 1 from public.transaction_codes
    where user_id = v_uid and code_type = 'itp' and status = 'active'
      and validation_expires_at is not null and validation_expires_at > now()
  ) into v_validated;
  return jsonb_build_object('has_active', v_active > 0, 'validated', v_validated);
end;
$$;

create or replace function public.customer_unlock_with_itp(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code public.transaction_codes%rowtype;
  v_hash text;
  v_fail int;
  v_window interval := interval '15 minutes';
begin
  if v_uid is null then
    raise exception 'FORBIDDEN';
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  select * into v_code from public.transaction_codes
    where user_id = v_uid and code_type = 'itp' and status = 'active'
    order by created_at desc limit 1
    for update;
  if not found then
    return jsonb_build_object('status', 'not_issued');
  end if;
  if v_code.expires_at <= now() then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.attempts >= v_code.max_attempts then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'locked', 'attempts_left', 0);
  end if;

  v_hash := public.hash_verification_code(p_code);
  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transaction_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
    values (v_code.id, v_uid, 'itp', 'invalid_attempt', jsonb_build_object('attempts', v_fail));
    if v_fail >= v_code.max_attempts then
      update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
      return jsonb_build_object('status', 'locked', 'attempts_left', 0);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  update public.transaction_codes
    set validated_at = now(), validation_expires_at = now() + v_window, updated_at = now()
  where id = v_code.id;
  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_code.id, v_uid, 'itp', 'validated', jsonb_build_object('expires_at', now() + v_window));
  return jsonb_build_object('status', 'ok', 'expires_at', now() + v_window);
end;
$$;

-- ===========================================================================
-- 5. Customer: IMF status + completion
-- ===========================================================================
create or replace function public.customer_imf_status()
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_active int;
begin
  if v_uid is null then
    raise exception 'FORBIDDEN';
  end if;
  select count(*) into v_active from public.transaction_codes
    where user_id = v_uid and code_type = 'imf' and status = 'active'
      and expires_at > now() and attempts < max_attempts;
  return jsonb_build_object('has_active', v_active > 0);
end;
$$;

create or replace function public.customer_verify_imf(
  p_transfer_type text,
  p_transfer_id   uuid,
  p_code          text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transaction_codes%rowtype;
  v_hash text;
  v_fail int;
  v_ref text;
  v_internal uuid;
  v_xfer public.international_transfers%rowtype;
  v_wd public.crypto_withdrawals%rowtype;
  v_uw public.withdrawals%rowtype;
  v_lt public.local_transfers%rowtype;
  v_account public.accounts%rowtype;
  v_name text;
begin
  if p_transfer_type not in ('local_transfer', 'withdrawal', 'international_transfer', 'crypto_withdrawal') then
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  if p_transfer_type = 'local_transfer' then
    select user_id into v_uid from public.local_transfers where id = p_transfer_id;
  elsif p_transfer_type = 'withdrawal' then
    select user_id into v_uid from public.withdrawals where id = p_transfer_id;
  elsif p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  else
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_code from public.transaction_codes
    where user_id = v_uid and code_type = 'imf' and status = 'active'
    order by created_at desc limit 1
    for update;
  if not found then
    return jsonb_build_object('status', 'not_issued');
  end if;
  if v_code.expires_at <= now() then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.attempts >= v_code.max_attempts then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'locked', 'attempts_left', 0);
  end if;

  v_hash := public.hash_verification_code(p_code);
  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transaction_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
    values (v_code.id, v_uid, 'imf', 'invalid_attempt', jsonb_build_object('attempts', v_fail, 'transfer_type', p_transfer_type, 'transfer_id', p_transfer_id));
    if v_fail >= v_code.max_attempts then
      update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
      return jsonb_build_object('status', 'locked', 'attempts_left', 0);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  -- Consume the IMF.
  update public.transaction_codes
    set uses = uses + 1,
        status = case when uses + 1 >= max_uses then 'used' else 'active' end,
        used_at = case when uses + 1 >= max_uses then now() else used_at end,
        updated_at = now()
  where id = v_code.id;

  if p_transfer_type = 'local_transfer' then
    select * into v_lt from public.local_transfers where id = p_transfer_id for update;
    if v_lt.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_lt.reference);
    end if;
    update public.local_transfers set status = 'completed', completed_at = now(), updated_at = now() where id = v_lt.id;
    update public.transactions set status = 'completed', updated_at = now() where related_id = v_lt.id;
    v_internal := v_lt.internal_recipient;
    if v_internal is not null then
      declare
        v_dest public.accounts%rowtype;
      begin
        select * into v_dest from public.accounts
          where user_id = v_internal and currency = v_lt.currency
          order by created_at limit 1;
        if found then
          perform public.apply_balance_change(v_dest.id, v_lt.amount, v_lt.currency);
          perform public.record_transaction(
            v_internal, v_dest.id, 'local_transfer', 'credit', v_lt.amount, v_lt.currency,
            'completed', 'Incoming local transfer', v_lt.recipient_name, v_lt.recipient_name, 0, v_lt.id);
          perform public.notify_user(v_internal, 'Transfer received',
            'You received ' || to_char(v_lt.amount, 'FM9,999,999,990.00') || ' ' || v_lt.currency || '.', 'transfer');
        end if;
      end;
    end if;
    perform public.notify_user(v_uid, 'Transfer completed',
      'Your transfer of ' || to_char(v_lt.amount, 'FM9,999,999,990.00') || ' ' || v_lt.currency ||
      ' to ' || v_lt.recipient_name || ' was completed. Ref: ' || v_lt.reference || '.', 'transfer');
    v_ref := v_lt.reference;

  elsif p_transfer_type = 'withdrawal' then
    select * into v_uw from public.withdrawals where id = p_transfer_id for update;
    if v_uw.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_uw.reference);
    end if;
    update public.withdrawals set status = 'completed', completed_at = now(), updated_at = now() where id = v_uw.id;
    update public.transactions set status = 'completed', updated_at = now() where related_id = v_uw.id;
    perform public.notify_user(v_uid, 'Transfer completed',
      'Your transfer ' || v_uw.reference || ' was completed.', 'transfer');
    v_ref := v_uw.reference;

  elsif p_transfer_type = 'international_transfer' then
    select * into v_xfer from public.international_transfers where id = p_transfer_id for update;
    if v_xfer.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_xfer.reference);
    end if;
    update public.international_transfers set status = 'completed', completed_at = now(), updated_at = now() where id = v_xfer.id;
    update public.transactions set status = 'completed', updated_at = now() where related_id = v_xfer.id;
    perform public.notify_user(v_uid, 'International transfer completed',
      'Transfer ' || v_xfer.reference || ' was completed.', 'transfer');
    v_ref := v_xfer.reference;

  else
    select * into v_wd from public.crypto_withdrawals where id = p_transfer_id for update;
    if v_wd.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_wd.reference);
    end if;
    update public.crypto_withdrawals set status = 'completed', completed_at = now(), updated_at = now() where id = v_wd.id;
    update public.transactions set status = 'completed', updated_at = now() where related_id = v_wd.id;
    perform public.notify_user(v_uid, 'Crypto withdrawal completed',
      'Withdrawal ' || v_wd.reference || ' was completed.', 'transfer');
    v_ref := v_wd.reference;
  end if;

  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_code.id, v_uid, 'imf', 'verified', jsonb_build_object('transfer_type', p_transfer_type, 'transfer_id', p_transfer_id, 'reference', v_ref));

  return jsonb_build_object('status', 'ok', 'reference', v_ref, 'transfer_id', p_transfer_id::text);
end;
$$;

-- ===========================================================================
-- 6. Customer: cancel a transfer still awaiting IMF (refunds the hold)
-- ===========================================================================
create or replace function public.customer_cancel_pending_transfer(
  p_transfer_type text,
  p_transfer_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_ref text;
  v_amt numeric;
  v_fee numeric;
  v_acc uuid;
  v_cur text;
begin
  if p_transfer_type not in ('local_transfer', 'withdrawal', 'international_transfer', 'crypto_withdrawal') then
    raise exception 'INVALID_TYPE';
  end if;

  if p_transfer_type = 'local_transfer' then
    select user_id, reference, amount, 0, from_account_id, currency into v_uid, v_ref, v_amt, v_fee, v_acc, v_cur
      from public.local_transfers where id = p_transfer_id and status = 'awaiting_imf_verification' for update;
  elsif p_transfer_type = 'withdrawal' then
    select user_id, reference, amount, fee, from_account_id, currency into v_uid, v_ref, v_amt, v_fee, v_acc, v_cur
      from public.withdrawals where id = p_transfer_id and status = 'awaiting_imf_verification' for update;
  elsif p_transfer_type = 'international_transfer' then
    select user_id, reference, amount, fee, from_account_id, currency into v_uid, v_ref, v_amt, v_fee, v_acc, v_cur
      from public.international_transfers where id = p_transfer_id and status = 'awaiting_imf_verification' for update;
  else
    select user_id, reference, amount_fiat, fee, from_account_id, currency into v_uid, v_ref, v_amt, v_fee, v_acc, v_cur
      from public.crypto_withdrawals where id = p_transfer_id and status = 'awaiting_imf_verification' for update;
  end if;
  if v_uid is null then
    raise exception 'TRANSFER_NOT_CANCELLABLE';
  end if;
  if v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  if p_transfer_type = 'local_transfer' then
    update public.local_transfers set status = 'cancelled', updated_at = now() where id = p_transfer_id;
  elsif p_transfer_type = 'withdrawal' then
    update public.withdrawals set status = 'cancelled', updated_at = now() where id = p_transfer_id;
  elsif p_transfer_type = 'international_transfer' then
    update public.international_transfers set status = 'cancelled', updated_at = now() where id = p_transfer_id;
  else
    update public.crypto_withdrawals set status = 'cancelled', updated_at = now() where id = p_transfer_id;
  end if;

  perform public.apply_balance_change(v_acc, v_amt + v_fee, v_cur);
  update public.transactions set status = 'cancelled', updated_at = now() where related_id = p_transfer_id;
  perform public.notify_user(v_uid, 'Transfer cancelled',
    'Transfer ' || v_ref || ' was cancelled and the held funds were returned to your account.', 'transfer');
  return jsonb_build_object('status', 'cancelled', 'reference', v_ref);
end;
$$;

-- ===========================================================================
-- 7. Redefine transfer-creation RPCs: require ITP, hold funds, await IMF
-- ===========================================================================

-- 7a. Unified withdrawal
drop function if exists public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text);

create or replace function public.customer_create_withdrawal(
  p_user_id            uuid,
  p_from_account_id    uuid,
  p_method             text,
  p_amount             numeric,
  p_recipient_label    text,
  p_recipient_details  jsonb default '{}'::jsonb,
  p_pin                text default null,
  p_request_id         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_min numeric;
  v_max numeric;
  v_methods jsonb;
  v_method_cfg jsonb;
  v_wd public.withdrawals%rowtype;
  v_created boolean := true;
  v_label text;
  v_sender text;
  v_key text;
  v_val text;
  v_req text[];
  v_networks jsonb;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  if p_request_id is not null then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object(
        'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
        'created', false, 'amount', v_wd.amount, 'currency', v_wd.currency,
        'fee', v_wd.fee, 'method', v_wd.method
      );
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);
  perform public.consume_validated_itp(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_method is null or p_method not in (
    'usdt', 'btc', 'paypal', 'cashapp', 'wire', 'wise', 'payoneer', 'skrill', 'stripe'
  ) then
    raise exception 'INVALID_METHOD';
  end if;

  v_methods := public.withdrawal_setting_json('withdrawal_methods', '{}'::jsonb);
  v_method_cfg := v_methods -> p_method;
  if v_method_cfg is null or jsonb_typeof(v_method_cfg) <> 'object' then
    raise exception 'METHOD_UNAVAILABLE';
  end if;
  if coalesce((v_method_cfg ->> 'enabled')::boolean, false) is not true then
    raise exception 'METHOD_DISABLED';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_amount > 1000000000 then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;
  v_min := public.withdrawal_setting_number('withdrawal_min_amount', 0);
  v_max := public.withdrawal_setting_number('withdrawal_max_amount', 0);
  if v_min > 0 and p_amount < v_min then
    raise exception 'AMOUNT_BELOW_MINIMUM';
  end if;
  if v_max > 0 and p_amount > v_max then
    raise exception 'AMOUNT_ABOVE_MAXIMUM';
  end if;

  v_fee := public.withdrawal_setting_number('withdrawal_fee', 0);
  if v_fee is null or v_fee < 0 then
    v_fee := 0;
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_label := nullif(trim(coalesce(p_recipient_label, '')), '');
  if v_label is null then
    raise exception 'RECIPIENT_REQUIRED';
  end if;
  if length(v_label) > 160 then
    raise exception 'RECIPIENT_TOO_LONG';
  end if;
  if p_recipient_details is null or jsonb_typeof(p_recipient_details) <> 'object' then
    raise exception 'RECIPIENT_DETAILS_REQUIRED';
  end if;
  if exists (
    select 1 from jsonb_object_keys(p_recipient_details) k
    where lower(k) in (
      'password', 'passcode', 'pin', 'ssn', 'social_security', 'private_key',
      'secret_key', 'seed', 'recovery_phrase', 'mnemonic', 'cvv', 'card_number'
    )
  ) then
    raise exception 'SENSITIVE_DETAILS_NOT_ALLOWED';
  end if;

  v_req := case p_method
    when 'usdt'     then array['address', 'network']
    when 'btc'      then array['address']
    when 'paypal'   then array['email']
    when 'cashapp'  then array['cashtag']
    when 'wire'     then array['beneficiary_name', 'bank_name', 'account_number', 'routing_number']
    when 'wise'     then array['recipient_name', 'email']
    when 'payoneer' then array['recipient_name', 'email']
    when 'skrill'   then array['recipient_name', 'email']
    when 'stripe'   then array['connected_account']
    else array[]::text[]
  end;

  foreach v_key in array v_req loop
    v_val := nullif(trim(coalesce(p_recipient_details ->> v_key, '')), '');
    if v_val is null then
      raise exception 'MISSING_FIELD:%', v_key;
    end if;
    if length(v_val) > 300 then
      raise exception 'FIELD_TOO_LONG:%', v_key;
    end if;
    if v_key = 'email' and v_val !~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' then
      raise exception 'INVALID_EMAIL';
    end if;
    if v_key = 'cashtag' and regexp_replace(v_val, '^\$', '') !~ '^[A-Za-z0-9_]{1,32}$' then
      raise exception 'INVALID_CASHTAG';
    end if;
  end loop;

  if p_method = 'usdt' then
    v_networks := coalesce(v_method_cfg -> 'networks', '[]'::jsonb);
    v_val := lower(nullif(trim(coalesce(p_recipient_details ->> 'network', '')), ''));
    if v_val is null then
      raise exception 'MISSING_FIELD:network';
    end if;
    if not exists (
      select 1 from jsonb_array_elements_text(v_networks) n where lower(n) = v_val
    ) then
      raise exception 'NETWORK_NOT_SUPPORTED';
    end if;
  end if;

  select full_name into v_sender from public.profiles where id = p_user_id;

  insert into public.withdrawals (
    reference, request_id, user_id, from_account_id, method,
    recipient_label, recipient_details, amount, fee, currency, status
  ) values (
    public.generate_reference('WD'), p_request_id, p_user_id, p_from_account_id, p_method,
    v_label, p_recipient_details, p_amount, v_fee, v_account.currency, 'awaiting_imf_verification'
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), v_account.currency);
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'withdrawal', 'debit', p_amount, v_account.currency,
      'awaiting_imf_verification', 'Transfer via ' || upper(p_method) || ' to ' || v_label,
      v_sender, v_label, v_fee, v_wd.id
    );
    perform public.notify_user(
      p_user_id, 'Transfer awaiting final verification',
      'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
      ' via ' || upper(p_method) || ' is awaiting the final IMF verification. Ref: ' || v_wd.reference || '.',
      'transfer'
    );
  end if;

  return jsonb_build_object(
    'result', 'OK', 'status', v_wd.status, 'id', v_wd.id, 'reference', v_wd.reference,
    'created', v_created, 'amount', v_wd.amount, 'currency', v_wd.currency,
    'fee', v_wd.fee, 'method', v_wd.method
  );
end;
$$;

-- 7b. Local transfer
drop function if exists public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text);

create or replace function public.create_local_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_account_number text,
  p_recipient_bank        text,
  p_amount                numeric,
  p_currency              text,
  p_description           text,
  p_internal_recipient    uuid default null,
  p_pin                   text default null,
  p_request_id            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_transfer public.local_transfers%rowtype;
  v_sender_name text;
  v_created boolean := true;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  if p_request_id is not null then
    select * into v_transfer from public.local_transfers
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object(
        'result', 'OK', 'status', v_transfer.status, 'id', v_transfer.id,
        'reference', v_transfer.reference, 'amount', v_transfer.amount,
        'currency', v_transfer.currency, 'fee', v_transfer.fee, 'created', false
      );
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);
  perform public.consume_validated_itp(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_recipient_name is null or trim(p_recipient_name) = '' then
    raise exception 'RECIPIENT_REQUIRED';
  end if;

  select available_balance into v_balance from public.account_balances
    where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_sender_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, v_account.currency);

  insert into public.local_transfers (
    reference, request_id, user_id, from_account_id, recipient_name, recipient_account_number,
    recipient_bank, amount, currency, fee, description, status, internal_recipient
  ) values (
    public.generate_reference('LT'), p_request_id, p_user_id, p_from_account_id, trim(p_recipient_name),
    p_recipient_account_number, p_recipient_bank, p_amount, v_account.currency, 0,
    p_description, 'awaiting_imf_verification', p_internal_recipient
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_transfer;

  if not found then
    select * into v_transfer from public.local_transfers
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
    -- The concurrent insert already debited the funds; undo our hold.
    perform public.apply_balance_change(p_from_account_id, p_amount, v_account.currency);
  end if;

  if v_created then
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'local_transfer', 'debit', p_amount, v_account.currency,
      'awaiting_imf_verification', coalesce(p_description, 'Local transfer'),
      v_sender_name, trim(p_recipient_name), 0, v_transfer.id
    );

    perform public.notify_user(p_user_id,
      'Transfer awaiting final verification',
      'Your transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
      ' to ' || trim(p_recipient_name) || ' is awaiting the final IMF verification. Ref: ' || v_transfer.reference || '.',
      'transfer');
  end if;

  return jsonb_build_object(
    'result', 'OK', 'status', v_transfer.status, 'id', v_transfer.id,
    'reference', v_transfer.reference, 'amount', v_transfer.amount,
    'currency', v_transfer.currency, 'fee', 0, 'created', v_created
  );
end;
$$;

-- 7c. International transfer
drop function if exists public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text);

create or replace function public.create_international_transfer(
  p_user_id               uuid,
  p_from_account_id       uuid,
  p_recipient_name        text,
  p_recipient_bank        text,
  p_recipient_account_number text,
  p_swift_code            text,
  p_recipient_country     text,
  p_amount                numeric,
  p_currency              text,
  p_purpose               text default null,
  p_pin                   text default null,
  p_request_id            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_xfer public.international_transfers;
  v_created boolean := true;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  if p_request_id is not null then
    select * into v_xfer from public.international_transfers
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object('id', v_xfer.id, 'reference', v_xfer.reference, 'status', v_xfer.status,
        'created', false, 'amount', v_xfer.amount, 'currency', v_xfer.currency, 'fee', v_xfer.fee);
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);
  perform public.consume_validated_itp(p_user_id);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 15) into v_fee
    from public.system_settings where key = 'intl_transfer_fee';
  if v_fee is null then v_fee := 15; end if;

  if v_balance < (p_amount + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  perform public.apply_balance_change(p_from_account_id, -(p_amount + v_fee), v_account.currency);

  insert into public.international_transfers (
    reference, request_id, user_id, from_account_id, recipient_name, recipient_bank,
    recipient_account_number, swift_code, recipient_country, purpose, amount, currency,
    exchange_rate, fee, estimated_delivery, status, completed_at
  ) values (
    public.generate_reference('IT'), p_request_id, p_user_id, p_from_account_id, p_recipient_name,
    p_recipient_bank, p_recipient_account_number, p_swift_code, p_recipient_country, p_purpose,
    p_amount, p_currency, 1, v_fee, now() + interval '2 days',
    'awaiting_imf_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_xfer;

  if not found then
    select * into v_xfer from public.international_transfers
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    select full_name into v_name from public.profiles where id = p_user_id;
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'international_transfer', 'debit', p_amount, v_account.currency,
      'awaiting_imf_verification', coalesce(p_purpose, 'International transfer'), v_name,
      p_recipient_name || ' (' || p_recipient_country || ')', v_fee, v_xfer.id);
    perform public.notify_user(p_user_id,
      'International transfer awaiting final verification',
      'Your international transfer of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || p_currency ||
      ' to ' || p_recipient_name || ' is awaiting the final IMF verification. Ref: ' || v_xfer.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_xfer.id, 'reference', v_xfer.reference, 'status', v_xfer.status,
    'created', v_created, 'amount', p_amount, 'currency', p_currency, 'fee', v_fee
  );
end;
$$;

-- 7d. Crypto withdrawal
drop function if exists public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text);

create or replace function public.create_crypto_withdrawal(
  p_user_id         uuid,
  p_from_account_id uuid,
  p_asset           text,
  p_network         text,
  p_wallet_address  text,
  p_amount          numeric,
  p_pin             text default null,
  p_request_id      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_base text;
  v_asset public.crypto_assets%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_fee numeric;
  v_amount_fiat numeric;
  v_wd public.crypto_withdrawals;
  v_created boolean := true;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  if p_request_id is not null then
    select * into v_wd from public.crypto_withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    if found then
      return jsonb_build_object('id', v_wd.id, 'reference', v_wd.reference, 'status', v_wd.status,
        'created', false, 'amount', v_wd.amount, 'asset', v_wd.asset,
        'amount_fiat', v_wd.amount_fiat, 'currency', v_wd.currency, 'fee', v_wd.fee);
    end if;
  end if;

  perform public.require_customer_pin(p_user_id, p_pin);
  perform public.require_outgoing_transfers(p_user_id);
  perform public.consume_validated_itp(p_user_id);

  select code into v_base from public.currencies where is_base = true limit 1;
  if not found then v_base := 'USD'; end if;

  select * into v_asset from public.crypto_assets
    where asset = p_asset and network = p_network and is_enabled;
  if not found then
    raise exception 'ASSET_NOT_SUPPORTED';
  end if;
  if p_amount is null or p_amount < v_asset.min_amount or p_amount > v_asset.max_amount then
    raise exception 'ASSET_LIMIT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active' for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_base then
    raise exception 'CRYPTO_REQUIRES_BASE_CURRENCY';
  end if;

  select available_balance into v_balance from public.account_balances where account_id = p_from_account_id;
  if v_balance is null then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select coalesce((value::text)::numeric, 1) into v_fee
    from public.system_settings where key = 'crypto_withdrawal_fee';
  if v_fee is null then v_fee := 1; end if;

  v_amount_fiat := round(p_amount * v_asset.rate_usd, 2);
  if v_balance < (v_amount_fiat + v_fee) then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  perform public.apply_balance_change(p_from_account_id, -(v_amount_fiat + v_fee), v_account.currency);

  insert into public.crypto_withdrawals (
    reference, request_id, user_id, from_account_id, asset, network, wallet_address,
    amount, amount_fiat, currency, rate, fee, status, completed_at
  ) values (
    public.generate_reference('CW'), p_request_id, p_user_id, p_from_account_id, p_asset, p_network,
    p_wallet_address, p_amount, v_amount_fiat, v_base, v_asset.rate_usd, v_fee,
    'awaiting_imf_verification', null
  )
  on conflict (user_id, request_id) where request_id is not null do nothing
  returning * into v_wd;

  if not found then
    select * into v_wd from public.crypto_withdrawals
      where user_id = p_user_id and request_id = p_request_id;
    v_created := false;
  end if;

  if v_created then
    select full_name into v_name from public.profiles where id = p_user_id;
    perform public.record_transaction(
      p_user_id, p_from_account_id, 'withdrawal', 'debit', v_amount_fiat, v_account.currency,
      'awaiting_imf_verification', 'Crypto withdrawal ' || p_amount || ' ' || p_asset, v_name,
      p_wallet_address, v_fee, v_wd.id);
    perform public.notify_user(p_user_id,
      'Crypto withdrawal awaiting final verification',
      'Your withdrawal of ' || p_amount || ' ' || p_asset || ' is awaiting the final IMF verification. Ref: ' || v_wd.reference || '.', 'transfer');
  end if;

  return jsonb_build_object(
    'id', v_wd.id, 'reference', v_wd.reference, 'status', v_wd.status,
    'created', v_created, 'amount', p_amount, 'asset', p_asset,
    'amount_fiat', v_amount_fiat, 'currency', v_base, 'fee', v_fee
  );
end;
$$;

-- ===========================================================================
-- 8. Admin: issue / list / revoke ITP + IMF codes
-- ===========================================================================
create or replace function public.admin_issue_transaction_code(
  p_token       text,
  p_user_id     uuid,
  p_code_type   text,
  p_ttl_minutes int default null,
  p_max_attempts int default null,
  p_max_uses    int default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_admin public.admin_users;
  v_code text;
  v_hash text;
  v_prefix text;
  v_ttl int;
  v_max int;
  v_expires timestamptz;
  v_id uuid;
  v_email text;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_code_type not in ('itp', 'imf') then
    raise exception 'INVALID_TYPE';
  end if;
  select email into v_email from public.profiles where id = p_user_id;
  if v_email is null then
    raise exception 'USER_NOT_FOUND';
  end if;
  v_admin := public.admin_from_token(p_token);

  v_ttl := coalesce(p_ttl_minutes, 60);
  if v_ttl < 1 or v_ttl > 10080 then
    raise exception 'INVALID_TTL';
  end if;
  v_max := coalesce(p_max_attempts, 5);
  if v_max < 1 or v_max > 20 then
    raise exception 'INVALID_MAX_ATTEMPTS';
  end if;
  if p_max_uses is null or p_max_uses < 1 or p_max_uses > 100 then
    raise exception 'INVALID_MAX_USES';
  end if;

  -- Regenerate: revoke any prior active code of the same type for this user.
  update public.transaction_codes
    set status = 'revoked', updated_at = now()
  where user_id = p_user_id and code_type = p_code_type and status = 'active';

  v_code := public.generate_verification_code();
  v_hash := public.hash_verification_code(v_code);
  v_prefix := '••••-' || right(v_code, 4);
  v_expires := now() + (v_ttl * interval '1 minute');

  insert into public.transaction_codes (
    user_id, code_type, code_hash, code_prefix, expires_at, max_attempts, attempts, max_uses, uses, status, created_by
  ) values (
    p_user_id, p_code_type, v_hash, v_prefix, v_expires, v_max, 0, p_max_uses, 0, 'active', v_admin.id
  ) returning id into v_id;

  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_id, p_user_id, p_code_type, 'issued',
          jsonb_build_object('ttl_minutes', v_ttl, 'max_attempts', v_max, 'max_uses', p_max_uses, 'prefix', v_prefix));

  perform public.log_audit(p_token, 'ISSUE_' || upper(p_code_type) || '_CODE', 'transaction_code', v_id::text, null,
    jsonb_build_object('user_email', v_email, 'code_prefix', v_prefix, 'expires_at', v_expires));

  return jsonb_build_object(
    'id', v_id, 'code', v_code, 'code_prefix', v_prefix, 'code_type', p_code_type,
    'expires_at', v_expires, 'user_email', v_email
  );
end;
$$;

create or replace function public.admin_list_transaction_codes(
  p_token text,
  p_code_type text default null,
  p_status text default null,
  p_search text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(c) order by c.created_at desc), '[]') into v_rows
  from (
    select tc.id, tc.user_id, tc.code_type, tc.code_prefix, tc.status, tc.attempts, tc.max_attempts,
           tc.uses, tc.max_uses, tc.expires_at, tc.validated_at, tc.validation_expires_at,
           tc.used_at, tc.created_at, p.full_name as user_name, p.email as user_email,
           au.email as created_by_email,
           (tc.expires_at <= now() and tc.status = 'active') as is_expired
    from public.transaction_codes tc
    join public.profiles p on p.id = tc.user_id
    left join public.admin_users au on au.id = tc.created_by
    where (p_code_type is null or tc.code_type = p_code_type)
      and (p_status is null or
           (p_status = 'expired' and (tc.status = 'expired' or (tc.status = 'active' and tc.expires_at <= now())))
           or (p_status <> 'expired' and tc.status = p_status))
      and (p_search = '' or p.email ilike '%' || p_search || '%' or p.full_name ilike '%' || p_search || '%'
           or tc.code_prefix ilike '%' || p_search || '%')
  ) c;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_revoke_transaction_code(p_token text, p_code_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_old jsonb;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(c) into v_old from public.transaction_codes c where id = p_code_id;
  if not found then
    raise exception 'CODE_NOT_FOUND';
  end if;
  update public.transaction_codes set status = 'revoked', updated_at = now() where id = p_code_id;
  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  select id, user_id, code_type, 'revoked_by_admin', jsonb_build_object('admin_token_used', true)
  from public.transaction_codes where id = p_code_id;
  perform public.log_audit(p_token, 'REVOKE_TRANSACTION_CODE', 'transaction_code', p_code_id::text, v_old,
    jsonb_build_object('status', 'revoked'));
end;
$$;

-- Transactions currently held awaiting an IMF code (across all transfer types).
create or replace function public.admin_list_imf_pending(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u) order by u.created_at desc), '[]') into v_rows
  from (
    select lt.id, lt.reference, 'local_transfer' as transfer_type, lt.user_id,
           p.full_name as user_name, p.email as user_email,
           lt.amount, lt.currency, lt.created_at
    from public.local_transfers lt join public.profiles p on p.id = lt.user_id
    where lt.status = 'awaiting_imf_verification'
    union all
    select w.id, w.reference, 'withdrawal' as transfer_type, w.user_id,
           p.full_name, p.email, w.amount, w.currency, w.created_at
    from public.withdrawals w join public.profiles p on p.id = w.user_id
    where w.status = 'awaiting_imf_verification'
    union all
    select it.id, it.reference, 'international_transfer' as transfer_type, it.user_id,
           p.full_name, p.email, it.amount, it.currency, it.created_at
    from public.international_transfers it join public.profiles p on p.id = it.user_id
    where it.status = 'awaiting_imf_verification'
    union all
    select cw.id, cw.reference, 'crypto_withdrawal' as transfer_type, cw.user_id,
           p.full_name, p.email, cw.amount_fiat, cw.currency, cw.created_at
    from public.crypto_withdrawals cw join public.profiles p on p.id = cw.user_id
    where cw.status = 'awaiting_imf_verification'
  ) u;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

-- ===========================================================================
-- 9. Grants
-- ===========================================================================
grant execute on function public.customer_itp_status() to authenticated;
grant execute on function public.customer_unlock_with_itp(text) to authenticated;
grant execute on function public.customer_imf_status() to authenticated;
grant execute on function public.customer_verify_imf(text, uuid, text) to authenticated;
grant execute on function public.customer_cancel_pending_transfer(text, uuid) to authenticated;

grant execute on function public.customer_create_withdrawal(uuid, uuid, text, numeric, text, jsonb, text, text) to authenticated;
grant execute on function public.create_local_transfer(uuid, uuid, text, text, text, numeric, text, text, uuid, text, text) to authenticated;
grant execute on function public.create_international_transfer(uuid, uuid, text, text, text, text, text, numeric, text, text, text, text) to authenticated;
grant execute on function public.create_crypto_withdrawal(uuid, uuid, text, text, text, numeric, text, text) to authenticated;

grant execute on function public.admin_issue_transaction_code(text, uuid, text, int, int, int) to anon, authenticated;
grant execute on function public.admin_list_transaction_codes(text, text, text, text) to anon, authenticated;
grant execute on function public.admin_revoke_transaction_code(text, uuid) to anon, authenticated;
grant execute on function public.admin_list_imf_pending(text) to anon, authenticated;

-- ===========================================================================
-- >>> 034_dashboard_features.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 034
-- Fully functional dashboard features:
--   * Pay Bills          -> bill_payees + bill_payments + customer_create_bill_payment
--   * Deposit Checks     -> deposits check fields + customer_deposit_check
--   * Snapshots          -> computed client-side from real transactions (no schema)
--   * Savings            -> savings_goals + contribute/withdraw/close RPCs
--   * CDs                -> cd_accounts + open/redeem RPCs
--   * Mortgage           -> mortgages + mortgage_payments + apply/pay + admin review
--
-- All money movement reuses apply_balance_change()/record_transaction() so
-- balances, ledger rows and transactions stay consistent and atomic.
-- Idempotent: IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS.

-- ===========================================================================
-- 0. Extend the transaction type vocabulary for the new features
-- ===========================================================================
alter table public.transactions drop constraint if exists transactions_type_check;
alter table public.transactions
  add constraint transactions_type_check check (type in (
    'deposit', 'withdrawal', 'local_transfer', 'international_transfer',
    'currency_swap', 'loan_disbursement', 'loan_repayment',
    'fee', 'interest', 'reversal', 'adjustment',
    'bill_payment', 'cd_deposit', 'cd_redemption', 'savings_transfer',
    'savings_withdrawal', 'mortgage_disbursement', 'mortgage_payment'
  ));

-- Notifications for the new feature types.
alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications
  add constraint notifications_type_check check (type in (
    'transfer', 'deposit', 'loan', 'card', 'swap', 'security', 'account', 'system',
    'payment', 'savings', 'mortgage'
  ));

-- ===========================================================================
-- 1. Deposit Checks: extra fields on deposits
-- ===========================================================================
alter table public.deposits add column if not exists check_number     text;
alter table public.deposits add column if not exists payer_name       text;
alter table public.deposits add column if not exists check_front_url  text;
alter table public.deposits add column if not exists check_back_url   text;
alter table public.deposits add column if not exists mobile_deposit   boolean not null default false;

-- ===========================================================================
-- 2. Pay Bills
-- ===========================================================================
create table if not exists public.bill_payees (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references public.profiles (id) on delete cascade,
  name           text not null check (char_length(name) between 1 and 120),
  category       text not null default 'other'
                 check (category in ('utilities', 'telecom', 'rent', 'insurance',
                                     'loan', 'tax', 'subscription', 'education', 'other')),
  account_number text,
  bank_name      text,
  created_at     timestamptz not null default now()
);
create index if not exists idx_bill_payees_user on public.bill_payees (user_id);

create table if not exists public.bill_payments (
  id              uuid primary key default gen_random_uuid(),
  reference       text not null unique,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  from_account_id uuid not null references public.accounts (id),
  payee_id        uuid references public.bill_payees (id) on delete set null,
  payee_name      text not null,
  category        text not null default 'other',
  amount          numeric(20, 2) not null check (amount > 0),
  fee             numeric(20, 2) not null default 0 check (fee >= 0),
  currency        text not null references public.currencies (code),
  note            text,
  status          text not null default 'completed'
                  check (status in ('pending', 'processing', 'completed', 'failed', 'cancelled')),
  scheduled_for   date,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  completed_at    timestamptz
);
create index if not exists idx_bill_payments_user on public.bill_payments (user_id, created_at desc);

alter table public.bill_payees enable row level security;
alter table public.bill_payments enable row level security;

drop policy if exists "bill_payees_select_own" on public.bill_payees;
create policy "bill_payees_select_own" on public.bill_payees
  for select using (auth.uid() = user_id);
drop policy if exists "bill_payees_insert_own" on public.bill_payees;
create policy "bill_payees_insert_own" on public.bill_payees
  for insert with check (auth.uid() = user_id);
drop policy if exists "bill_payees_update_own" on public.bill_payees;
create policy "bill_payees_update_own" on public.bill_payees
  for update using (auth.uid() = user_id);
drop policy if exists "bill_payees_delete_own" on public.bill_payees;
create policy "bill_payees_delete_own" on public.bill_payees
  for delete using (auth.uid() = user_id);

drop policy if exists "bill_payments_select_own" on public.bill_payments;
create policy "bill_payments_select_own" on public.bill_payments
  for select using (auth.uid() = user_id);

grant select, insert, update, delete on public.bill_payees to authenticated;
grant select on public.bill_payments to authenticated;

-- ===========================================================================
-- 3. Savings goals
-- ===========================================================================
create table if not exists public.savings_goals (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles (id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 120),
  target_amount numeric(20, 2) not null check (target_amount > 0),
  saved_amount  numeric(20, 2) not null default 0 check (saved_amount >= 0),
  currency      text not null references public.currencies (code),
  target_date   date,
  status        text not null default 'active'
                check (status in ('active', 'completed', 'closed')),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_savings_goals_user on public.savings_goals (user_id);

alter table public.savings_goals enable row level security;
drop policy if exists "savings_goals_select_own" on public.savings_goals;
create policy "savings_goals_select_own" on public.savings_goals
  for select using (auth.uid() = user_id);
grant select on public.savings_goals to authenticated;

-- ===========================================================================
-- 4. Certificates of Deposit
-- ===========================================================================
create table if not exists public.cd_accounts (
  id              uuid primary key default gen_random_uuid(),
  reference       text not null unique,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  from_account_id uuid references public.accounts (id) on delete set null,
  principal       numeric(20, 2) not null check (principal > 0),
  currency        text not null references public.currencies (code),
  apy             numeric(6, 2) not null check (apy >= 0),
  term_months     int not null check (term_months between 1 and 120),
  interest_earned numeric(20, 2) not null default 0 check (interest_earned >= 0),
  status          text not null default 'active'
                  check (status in ('active', 'matured', 'closed')),
  opened_at       timestamptz not null default now(),
  maturity_date   date not null,
  closed_at       timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index if not exists idx_cd_accounts_user on public.cd_accounts (user_id, created_at desc);

alter table public.cd_accounts enable row level security;
drop policy if exists "cd_accounts_select_own" on public.cd_accounts;
create policy "cd_accounts_select_own" on public.cd_accounts
  for select using (auth.uid() = user_id);
grant select on public.cd_accounts to authenticated;

-- ===========================================================================
-- 5. Mortgages
-- ===========================================================================
insert into public.system_settings (key, value, description) values
  ('mortgage_rate', '6.5'::jsonb, 'Default annual mortgage interest rate (percent)')
on conflict (key) do nothing;

create table if not exists public.mortgages (
  id                  uuid primary key default gen_random_uuid(),
  reference           text not null unique,
  user_id             uuid not null references public.profiles (id) on delete cascade,
  property_address    text not null,
  property_value      numeric(20, 2) not null check (property_value > 0),
  loan_amount         numeric(20, 2) not null check (loan_amount > 0),
  down_payment        numeric(20, 2) not null default 0 check (down_payment >= 0),
  currency            text not null references public.currencies (code),
  term_months         int not null check (term_months between 12 and 480),
  interest_rate       numeric(6, 4) not null check (interest_rate >= 0),
  monthly_payment     numeric(20, 2) not null default 0,
  outstanding_balance numeric(20, 2) not null default 0,
  purpose             text,
  status              text not null default 'pending'
                      check (status in ('pending', 'under_review', 'approved', 'active',
                                        'completed', 'rejected', 'cancelled')),
  admin_note          text,
  disbursed_at        timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index if not exists idx_mortgages_user on public.mortgages (user_id, created_at desc);

create table if not exists public.mortgage_payments (
  id                uuid primary key default gen_random_uuid(),
  mortgage_id       uuid not null references public.mortgages (id) on delete cascade,
  user_id           uuid not null references public.profiles (id) on delete cascade,
  account_id        uuid references public.accounts (id) on delete set null,
  amount            numeric(20, 2) not null check (amount > 0),
  principal_portion numeric(20, 2) not null default 0,
  interest_portion  numeric(20, 2) not null default 0,
  currency          text not null references public.currencies (code),
  status            text not null default 'completed' check (status in ('completed', 'failed')),
  created_at        timestamptz not null default now()
);
create index if not exists idx_mortgage_payments_mortgage on public.mortgage_payments (mortgage_id, created_at desc);

alter table public.mortgages enable row level security;
alter table public.mortgage_payments enable row level security;
drop policy if exists "mortgages_select_own" on public.mortgages;
create policy "mortgages_select_own" on public.mortgages
  for select using (auth.uid() = user_id);
drop policy if exists "mortgage_payments_select_own" on public.mortgage_payments;
create policy "mortgage_payments_select_own" on public.mortgage_payments
  for select using (auth.uid() = user_id);
grant select on public.mortgages to authenticated;
grant select on public.mortgage_payments to authenticated;

-- ===========================================================================
-- 6. Customer RPCs - Pay Bills
-- ===========================================================================
create or replace function public.customer_save_bill_payee(
  p_user_id        uuid,
  p_name           text,
  p_category       text default 'other',
  p_account_number text default null,
  p_bank_name      text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.bill_payees;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  if p_name is null or trim(p_name) = '' then
    raise exception 'PAYEE_NAME_REQUIRED';
  end if;
  if p_category is null or p_category not in (
    'utilities', 'telecom', 'rent', 'insurance', 'loan', 'tax',
    'subscription', 'education', 'other'
  ) then
    raise exception 'INVALID_CATEGORY';
  end if;
  insert into public.bill_payees (user_id, name, category, account_number, bank_name)
  values (p_user_id, trim(p_name), p_category,
          nullif(trim(coalesce(p_account_number, '')), ''),
          nullif(trim(coalesce(p_bank_name, '')), ''))
  returning * into v_row;
  return to_jsonb(v_row);
end;
$$;

create or replace function public.customer_create_bill_payment(
  p_user_id        uuid,
  p_from_account_id uuid,
  p_payee_name     text,
  p_category       text,
  p_amount         numeric,
  p_payee_id       uuid default null,
  p_note           text default null,
  p_pin            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_pay public.bill_payments;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_payee_name is null or trim(p_payee_name) = '' then
    raise exception 'PAYEE_REQUIRED';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_category is null or p_category not in (
    'utilities', 'telecom', 'rent', 'insurance', 'loan', 'tax',
    'subscription', 'education', 'other'
  ) then
    raise exception 'INVALID_CATEGORY';
  end if;
  if p_payee_id is not null and not exists (
    select 1 from public.bill_payees where id = p_payee_id and user_id = p_user_id
  ) then
    raise exception 'INVALID_PAYEE';
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, v_account.currency);

  insert into public.bill_payments (
    reference, user_id, from_account_id, payee_id, payee_name, category,
    amount, fee, currency, note, status, completed_at
  ) values (
    public.generate_reference('BP'), p_user_id, p_from_account_id, p_payee_id,
    trim(p_payee_name), p_category, p_amount, 0, v_account.currency,
    nullif(trim(coalesce(p_note, '')), ''), 'completed', now()
  ) returning * into v_pay;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'bill_payment', 'debit', p_amount,
    v_account.currency, 'completed',
    'Bill payment to ' || trim(p_payee_name) || ' (' || p_category || ')',
    v_name, trim(p_payee_name), 0, v_pay.id
  );

  perform public.notify_user(p_user_id, 'Bill payment completed',
    'Your payment of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' ||
    v_account.currency || ' to ' || trim(p_payee_name) || ' was completed. Ref: ' ||
    v_pay.reference || '.', 'payment');

  return jsonb_build_object(
    'id', v_pay.id, 'reference', v_pay.reference, 'status', v_pay.status,
    'amount', v_pay.amount, 'currency', v_pay.currency, 'payee_name', v_pay.payee_name
  );
end;
$$;

-- ===========================================================================
-- 7. Customer RPC - Deposit a check (reviewed by admin, then credited)
-- ===========================================================================
create or replace function public.customer_deposit_check(
  p_user_id      uuid,
  p_account_id   uuid,
  p_amount       numeric,
  p_check_number text,
  p_payer_name   text default null,
  p_note         text default null,
  p_pin          text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_dep public.deposits;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_account_id and user_id = p_user_id and status = 'active';
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_check_number is null or trim(p_check_number) = '' then
    raise exception 'CHECK_NUMBER_REQUIRED';
  end if;
  if length(trim(p_check_number)) > 40 then
    raise exception 'CHECK_NUMBER_TOO_LONG';
  end if;

  insert into public.deposits (
    reference, user_id, account_id, amount, currency, method, note, status,
    check_number, payer_name, mobile_deposit
  ) values (
    public.generate_reference('DP'), p_user_id, p_account_id, p_amount,
    v_account.currency, 'cheque', nullif(trim(coalesce(p_note, '')), ''), 'pending',
    trim(p_check_number), nullif(trim(coalesce(p_payer_name, '')), ''), true
  ) returning * into v_dep;

  perform public.notify_user(p_user_id, 'Check deposit submitted',
    'Your check deposit of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' ||
    v_account.currency || ' was received and is pending review. Ref: ' ||
    v_dep.reference || '.', 'deposit');

  return jsonb_build_object(
    'id', v_dep.id, 'reference', v_dep.reference, 'status', v_dep.status,
    'amount', v_dep.amount, 'currency', v_dep.currency, 'method', v_dep.method
  );
end;
$$;

-- ===========================================================================
-- 8. Customer RPCs - Savings goals
-- ===========================================================================
create or replace function public.customer_create_savings_goal(
  p_user_id       uuid,
  p_name          text,
  p_target_amount numeric,
  p_currency      text default 'USD',
  p_target_date   date default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_goal public.savings_goals;
  v_cur text := coalesce(nullif(trim(p_currency), ''), 'USD');
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  if p_name is null or trim(p_name) = '' then
    raise exception 'GOAL_NAME_REQUIRED';
  end if;
  if p_target_amount is null or p_target_amount <= 0 then
    raise exception 'INVALID_TARGET';
  end if;
  if not exists (select 1 from public.currencies where code = v_cur) then
    raise exception 'INVALID_CURRENCY';
  end if;
  if p_target_date is not null and p_target_date < current_date then
    raise exception 'INVALID_TARGET_DATE';
  end if;

  insert into public.savings_goals (user_id, name, target_amount, currency, target_date)
  values (p_user_id, trim(p_name), p_target_amount, v_cur, p_target_date)
  returning * into v_goal;

  return to_jsonb(v_goal);
end;
$$;

create or replace function public.customer_savings_contribute(
  p_user_id        uuid,
  p_goal_id        uuid,
  p_from_account_id uuid,
  p_amount         numeric,
  p_pin            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_goal public.savings_goals%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_name text;
  v_new numeric;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_goal from public.savings_goals
    where id = p_goal_id and user_id = p_user_id for update;
  if not found then
    raise exception 'GOAL_NOT_FOUND';
  end if;
  if v_goal.status = 'closed' then
    raise exception 'GOAL_CLOSED';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_goal.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, v_account.currency);

  v_new := v_goal.saved_amount + p_amount;
  update public.savings_goals
    set saved_amount = v_new,
        status = case when v_new >= target_amount then 'completed' else 'active' end,
        updated_at = now()
  where id = v_goal.id;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'savings_transfer', 'debit', p_amount,
    v_account.currency, 'completed', 'Savings goal: ' || v_goal.name,
    v_name, v_goal.name, 0, v_goal.id
  );

  perform public.notify_user(p_user_id, 'Savings contribution',
    'You added ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
    ' to "' || v_goal.name || '".', 'savings');

  return jsonb_build_object(
    'goal_id', v_goal.id, 'saved_amount', v_new, 'target_amount', v_goal.target_amount,
    'status', case when v_new >= v_goal.target_amount then 'completed' else 'active' end
  );
end;
$$;

create or replace function public.customer_savings_withdraw(
  p_user_id      uuid,
  p_goal_id      uuid,
  p_to_account_id uuid,
  p_amount       numeric,
  p_pin          text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_goal public.savings_goals%rowtype;
  v_account public.accounts%rowtype;
  v_name text;
  v_new numeric;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_goal from public.savings_goals
    where id = p_goal_id and user_id = p_user_id for update;
  if not found then
    raise exception 'GOAL_NOT_FOUND';
  end if;
  if v_goal.status = 'closed' then
    raise exception 'GOAL_CLOSED';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;
  if p_amount > v_goal.saved_amount then
    raise exception 'INSUFFICIENT_SAVINGS';
  end if;

  select * into v_account from public.accounts
    where id = p_to_account_id and user_id = p_user_id and status = 'active';
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_goal.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_to_account_id, p_amount, v_account.currency);

  v_new := v_goal.saved_amount - p_amount;
  update public.savings_goals
    set saved_amount = v_new,
        status = case when status = 'completed' and v_new < target_amount then 'active' else status end,
        updated_at = now()
  where id = v_goal.id;

  perform public.record_transaction(
    p_user_id, p_to_account_id, 'savings_withdrawal', 'credit', p_amount,
    v_account.currency, 'completed', 'Savings withdrawal: ' || v_goal.name,
    v_goal.name, v_name, 0, v_goal.id
  );

  perform public.notify_user(p_user_id, 'Savings withdrawal',
    'You moved ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
    ' out of "' || v_goal.name || '".', 'savings');

  return jsonb_build_object(
    'goal_id', v_goal.id, 'saved_amount', v_new, 'status', v_goal.status
  );
end;
$$;

create or replace function public.customer_close_savings_goal(
  p_user_id      uuid,
  p_goal_id      uuid,
  p_to_account_id uuid,
  p_pin          text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_goal public.savings_goals%rowtype;
  v_account public.accounts%rowtype;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_goal from public.savings_goals
    where id = p_goal_id and user_id = p_user_id for update;
  if not found then
    raise exception 'GOAL_NOT_FOUND';
  end if;
  if v_goal.status = 'closed' then
    raise exception 'GOAL_CLOSED';
  end if;

  select * into v_account from public.accounts
    where id = p_to_account_id and user_id = p_user_id and status = 'active';
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_goal.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  if v_goal.saved_amount > 0 then
    perform public.apply_balance_change(p_to_account_id, v_goal.saved_amount, v_account.currency);
    perform public.record_transaction(
      p_user_id, p_to_account_id, 'savings_withdrawal', 'credit', v_goal.saved_amount,
      v_account.currency, 'completed', 'Savings goal closed: ' || v_goal.name,
      v_goal.name, v_name, 0, v_goal.id
    );
  end if;

  update public.savings_goals
    set status = 'closed', saved_amount = 0, updated_at = now()
  where id = v_goal.id;
  perform public.notify_user(p_user_id, 'Savings goal closed',
    'Your savings goal "' || v_goal.name || '" was closed.', 'savings');

  return jsonb_build_object('goal_id', v_goal.id, 'status', 'closed',
    'returned', v_goal.saved_amount);
end;
$$;

-- ===========================================================================
-- 9. Customer RPCs - Certificates of Deposit
-- ===========================================================================
create or replace function public.customer_open_cd(
  p_user_id        uuid,
  p_from_account_id uuid,
  p_principal      numeric,
  p_term_months    int,
  p_pin            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_cd public.cd_accounts;
  v_apy numeric;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;

  if p_principal is null or p_principal < 100 then
    raise exception 'MINIMUM_CD_AMOUNT';
  end if;
  if p_principal > 10000000 then
    raise exception 'MAXIMUM_CD_AMOUNT';
  end if;
  if p_term_months is null or p_term_months not in (3, 6, 12, 24, 36, 60) then
    raise exception 'INVALID_TERM';
  end if;

  v_apy := case
    when p_term_months >= 60 then 5.00
    when p_term_months >= 36 then 4.75
    when p_term_months >= 24 then 4.50
    when p_term_months >= 12 then 4.25
    when p_term_months >= 6  then 3.75
    else 3.25
  end;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_principal then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_principal, v_account.currency);

  insert into public.cd_accounts (
    reference, user_id, from_account_id, principal, currency, apy,
    term_months, status, opened_at, maturity_date
  ) values (
    public.generate_reference('CD'), p_user_id, p_from_account_id, p_principal,
    v_account.currency, v_apy, p_term_months, 'active', now(),
    (now() + (p_term_months || ' months')::interval)::date
  ) returning * into v_cd;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'cd_deposit', 'debit', p_principal,
    v_account.currency, 'completed',
    'Certificate of deposit ' || v_cd.reference || ' (' || p_term_months || ' months)',
    v_name, 'MeridianTrustRegion CD', 0, v_cd.id
  );

  perform public.notify_user(p_user_id, 'CD opened',
    'Your ' || to_char(p_principal, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
    ' CD was opened at ' || v_apy || '% APY. Ref: ' || v_cd.reference || '.', 'savings');

  return jsonb_build_object(
    'id', v_cd.id, 'reference', v_cd.reference, 'principal', v_cd.principal,
    'currency', v_cd.currency, 'apy', v_cd.apy, 'term_months', v_cd.term_months,
    'maturity_date', v_cd.maturity_date, 'status', v_cd.status
  );
end;
$$;

create or replace function public.customer_redeem_cd(
  p_user_id      uuid,
  p_cd_id        uuid,
  p_to_account_id uuid,
  p_pin          text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cd public.cd_accounts%rowtype;
  v_account public.accounts%rowtype;
  v_days numeric;
  v_interest numeric;
  v_total numeric;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_cd from public.cd_accounts
    where id = p_cd_id and user_id = p_user_id for update;
  if not found then
    raise exception 'CD_NOT_FOUND';
  end if;
  if v_cd.status = 'closed' then
    raise exception 'CD_ALREADY_CLOSED';
  end if;

  select * into v_account from public.accounts
    where id = p_to_account_id and user_id = p_user_id and status = 'active';
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_cd.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  v_days := greatest(0, extract(epoch from (least(now(), v_cd.maturity_date::timestamptz) - v_cd.opened_at)) / 86400);
  v_interest := round(v_cd.principal * (v_cd.apy / 100) * (v_days / 365), 2);
  if now() < v_cd.maturity_date::timestamptz then
    -- early redemption pays half of the accrued interest
    v_interest := round(v_interest * 0.5, 2);
  end if;
  v_total := v_cd.principal + v_interest;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_to_account_id, v_total, v_account.currency);

  update public.cd_accounts
    set status = 'closed', interest_earned = v_interest, closed_at = now(), updated_at = now()
  where id = v_cd.id;

  perform public.record_transaction(
    p_user_id, p_to_account_id, 'cd_redemption', 'credit', v_total,
    v_account.currency, 'completed',
    'CD redemption ' || v_cd.reference || ' (principal + interest)',
    'MeridianTrustRegion CD', v_name, 0, v_cd.id
  );

  perform public.notify_user(p_user_id, 'CD redeemed',
    'Your CD ' || v_cd.reference || ' was redeemed. ' ||
    to_char(v_total, 'FM9,999,999,990.00') || ' ' || v_account.currency ||
    ' was credited to your account.', 'savings');

  return jsonb_build_object(
    'id', v_cd.id, 'reference', v_cd.reference, 'principal', v_cd.principal,
    'interest', v_interest, 'total', v_total, 'currency', v_cd.currency, 'status', 'closed'
  );
end;
$$;

-- ===========================================================================
-- 10. Customer RPCs - Mortgage
-- ===========================================================================
create or replace function public.customer_apply_mortgage(
  p_user_id         uuid,
  p_property_address text,
  p_property_value  numeric,
  p_loan_amount     numeric,
  p_down_payment    numeric,
  p_currency        text,
  p_term_months     int,
  p_purpose         text default null,
  p_pin             text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rate numeric;
  v_monthly numeric;
  v_m public.mortgages;
  v_cur text := coalesce(nullif(trim(p_currency), ''), 'USD');
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  if p_property_address is null or trim(p_property_address) = '' then
    raise exception 'PROPERTY_REQUIRED';
  end if;
  if p_property_value is null or p_property_value <= 0 then
    raise exception 'INVALID_PROPERTY_VALUE';
  end if;
  if p_loan_amount is null or p_loan_amount <= 0 then
    raise exception 'INVALID_LOAN_AMOUNT';
  end if;
  if p_loan_amount > p_property_value then
    raise exception 'LOAN_EXCEEDS_PROPERTY_VALUE';
  end if;
  if p_down_payment is null or p_down_payment < 0 then
    raise exception 'INVALID_DOWN_PAYMENT';
  end if;
  if p_term_months is null or p_term_months < 12 or p_term_months > 480 then
    raise exception 'INVALID_TERM';
  end if;
  if not exists (select 1 from public.currencies where code = v_cur) then
    raise exception 'INVALID_CURRENCY';
  end if;

  select coalesce((value #>> '{}')::numeric, 6.5) into v_rate
    from public.system_settings where key = 'mortgage_rate';
  if v_rate is null then v_rate := 6.5; end if;

  if v_rate = 0 then
    v_monthly := round(p_loan_amount / p_term_months, 2);
  else
    v_monthly := round(
      p_loan_amount * (v_rate / 100 / 12) /
      (1 - power(1 + (v_rate / 100 / 12), -p_term_months)), 2);
  end if;

  insert into public.mortgages (
    reference, user_id, property_address, property_value, loan_amount,
    down_payment, currency, term_months, interest_rate, monthly_payment,
    outstanding_balance, purpose, status
  ) values (
    public.generate_reference('MG'), p_user_id, trim(p_property_address),
    p_property_value, p_loan_amount, p_down_payment, v_cur, p_term_months,
    v_rate, v_monthly, 0, nullif(trim(coalesce(p_purpose, '')), ''), 'pending'
  ) returning * into v_m;

  perform public.notify_user(p_user_id, 'Mortgage application received',
    'Your mortgage application ' || v_m.reference || ' is under review.', 'mortgage');

  return jsonb_build_object(
    'id', v_m.id, 'reference', v_m.reference, 'status', v_m.status,
    'loan_amount', v_m.loan_amount, 'monthly_payment', v_m.monthly_payment,
    'interest_rate', v_m.interest_rate, 'term_months', v_m.term_months,
    'currency', v_m.currency
  );
end;
$$;

create or replace function public.customer_make_mortgage_payment(
  p_user_id        uuid,
  p_mortgage_id    uuid,
  p_from_account_id uuid,
  p_amount         numeric,
  p_pin            text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_m public.mortgages%rowtype;
  v_account public.accounts%rowtype;
  v_balance numeric;
  v_interest numeric;
  v_principal numeric;
  v_name text;
begin
  if p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;
  perform public.require_customer_pin(p_user_id, p_pin);

  select * into v_m from public.mortgages
    where id = p_mortgage_id and user_id = p_user_id for update;
  if not found then
    raise exception 'MORTGAGE_NOT_FOUND';
  end if;
  if v_m.status <> 'active' then
    raise exception 'MORTGAGE_NOT_ACTIVE';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;

  select * into v_account from public.accounts
    where id = p_from_account_id and user_id = p_user_id and status = 'active'
    for update;
  if not found then
    raise exception 'INVALID_ACCOUNT';
  end if;
  if v_account.currency <> v_m.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  select available_balance into v_balance
    from public.account_balances where account_id = p_from_account_id;
  if v_balance is null or v_balance < p_amount then
    raise exception 'INSUFFICIENT_FUNDS';
  end if;

  v_interest := round(v_m.outstanding_balance * (v_m.interest_rate / 100 / 12), 2);
  v_principal := round(greatest(0, p_amount - v_interest), 2);

  if p_amount > v_m.outstanding_balance + v_interest then
    raise exception 'AMOUNT_EXCEEDS_BALANCE';
  end if;

  select full_name into v_name from public.profiles where id = p_user_id;

  perform public.apply_balance_change(p_from_account_id, -p_amount, v_account.currency);

  insert into public.mortgage_payments (
    mortgage_id, user_id, account_id, amount, principal_portion, interest_portion, currency, status
  ) values (
    v_m.id, p_user_id, p_from_account_id, p_amount, v_principal, v_interest, v_account.currency, 'completed'
  );

  update public.mortgages
    set outstanding_balance = greatest(0, outstanding_balance - v_principal),
        status = case when greatest(0, outstanding_balance - v_principal) <= 0 then 'completed' else status end,
        updated_at = now()
  where id = v_m.id;

  perform public.record_transaction(
    p_user_id, p_from_account_id, 'mortgage_payment', 'debit', p_amount,
    v_account.currency, 'completed', 'Mortgage payment ' || v_m.reference,
    v_name, 'MeridianTrustRegion Mortgage', 0, v_m.id
  );

  perform public.notify_user(p_user_id, 'Mortgage payment received',
    'Your mortgage payment of ' || to_char(p_amount, 'FM9,999,999,990.00') || ' ' ||
    v_account.currency || ' was applied.', 'mortgage');

  return jsonb_build_object(
    'mortgage_id', v_m.id, 'amount', p_amount,
    'principal_portion', v_principal, 'interest_portion', v_interest,
    'outstanding_balance', greatest(0, v_m.outstanding_balance - v_principal)
  );
end;
$$;

-- ===========================================================================
-- 11. Admin RPCs - Mortgage review / disbursement
-- ===========================================================================
create or replace function public.admin_list_mortgages(
  p_token text,
  p_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'loans.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(m) order by m.created_at desc), '[]') into v_rows
  from (
    select mg.id, mg.reference, mg.user_id, p.full_name as user_name, p.email as user_email,
           mg.property_address, mg.property_value, mg.loan_amount, mg.down_payment,
           mg.currency, mg.term_months, mg.interest_rate, mg.monthly_payment,
           mg.outstanding_balance, mg.purpose, mg.status, mg.admin_note,
           mg.disbursed_at, mg.created_at
    from public.mortgages mg
    join public.profiles p on p.id = mg.user_id
    where (p_status is null or mg.status = p_status)
  ) m;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_update_mortgage(
  p_token       text,
  p_mortgage_id uuid,
  p_status      text,
  p_admin_note  text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_m public.mortgages%rowtype;
  v_old jsonb;
  v_acc uuid;
begin
  if not public.admin_can(p_token, 'loans.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is null or p_status not in ('pending', 'under_review', 'approved', 'active', 'completed', 'rejected', 'cancelled') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_m from public.mortgages where id = p_mortgage_id for update;
  if not found then
    raise exception 'MORTGAGE_NOT_FOUND';
  end if;
  v_old := to_jsonb(v_m);

  update public.mortgages
    set status = p_status,
        admin_note = coalesce(p_admin_note, admin_note),
        disbursed_at = case when p_status = 'active' and disbursed_at is null then now() else disbursed_at end,
        outstanding_balance = case
          when p_status = 'active' and outstanding_balance = 0 then loan_amount
          when p_status = 'completed' then 0
          else outstanding_balance
        end,
        updated_at = now()
  where id = p_mortgage_id;

  if p_status = 'approved' then
    perform public.notify_user(v_m.user_id, 'Mortgage approved',
      'Your mortgage application ' || v_m.reference || ' has been approved.', 'mortgage');
  elsif p_status = 'rejected' then
    perform public.notify_user(v_m.user_id, 'Mortgage application update',
      'Your mortgage application ' || v_m.reference || ' was not approved.' ||
      coalesce(' Reason: ' || p_admin_note, ''), 'mortgage');
  elsif p_status = 'active' and v_m.status <> 'active' then
    -- Disburse the loan into the customer's matching-currency account.
    select id into v_acc from public.accounts
      where user_id = v_m.user_id and currency = v_m.currency and status = 'active'
      order by created_at limit 1;
    if v_acc is null then
      raise exception 'NO_DISBURSEMENT_ACCOUNT';
    end if;
    perform public.apply_balance_change(v_acc, v_m.loan_amount, v_m.currency);
    perform public.record_transaction(
      v_m.user_id, v_acc, 'mortgage_disbursement', 'credit', v_m.loan_amount,
      v_m.currency, 'completed', 'Mortgage disbursement ' || v_m.reference,
      'MeridianTrustRegion', v_m.user_id::text, 0, v_m.id
    );
    perform public.notify_user(v_m.user_id, 'Mortgage disbursed',
      'Your mortgage of ' || to_char(v_m.loan_amount, 'FM9,999,999,990.00') || ' ' ||
      v_m.currency || ' has been disbursed.', 'mortgage');
  end if;

  perform public.log_audit(p_token, 'UPDATE_MORTGAGE', 'mortgage', p_mortgage_id::text, v_old,
    jsonb_build_object('status', p_status, 'admin_note', p_admin_note));

  select * into v_m from public.mortgages where id = p_mortgage_id;
  return to_jsonb(v_m);
end;
$$;

-- ===========================================================================
-- 12. Grants
-- ===========================================================================
grant execute on function public.customer_save_bill_payee(uuid, text, text, text, text) to authenticated;
grant execute on function public.customer_create_bill_payment(uuid, uuid, text, text, numeric, uuid, text, text) to authenticated;
grant execute on function public.customer_deposit_check(uuid, uuid, numeric, text, text, text, text) to authenticated;
grant execute on function public.customer_create_savings_goal(uuid, text, numeric, text, date) to authenticated;
grant execute on function public.customer_savings_contribute(uuid, uuid, uuid, numeric, text) to authenticated;
grant execute on function public.customer_savings_withdraw(uuid, uuid, uuid, numeric, text) to authenticated;
grant execute on function public.customer_close_savings_goal(uuid, uuid, uuid, text) to authenticated;
grant execute on function public.customer_open_cd(uuid, uuid, numeric, int, text) to authenticated;
grant execute on function public.customer_redeem_cd(uuid, uuid, uuid, text) to authenticated;
grant execute on function public.customer_apply_mortgage(uuid, text, numeric, numeric, numeric, text, int, text, text) to authenticated;
grant execute on function public.customer_make_mortgage_payment(uuid, uuid, uuid, numeric, text) to authenticated;

grant execute on function public.admin_list_mortgages(text, text) to anon, authenticated;
grant execute on function public.admin_update_mortgage(text, uuid, text, text) to anon, authenticated;

-- ===========================================================================
-- >>> 035_email_currencies.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 035
-- Email management system + expanded currencies + signup currency selection
--
--  1. email_templates     — pre-designed, professionally branded email templates
--  2. email_outbound       — outbound email log (history/delivery tracking)
--  3. Admin RPCs for email management
--  4. Seed 50+ world currencies (ISO 4217) for the signup selector
--  5. Update handle_new_user/handle_new_profile to support display_currency
--  6. Grant permissions
-- ===========================================================================

-- ===========================================================================
-- 1. Email Templates
-- ===========================================================================
create table if not exists public.email_templates (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  category    text not null default 'general'
              check (category in ('general','welcome','transaction','security','announcement','account','notification')),
  subject     text not null,
  heading     text not null,
  body_html   text not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Add unique constraint on name so on conflict (name) works
-- Using do nothing / if not exists approach so it's idempotent
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.email_templates'::regclass
    and conname = 'email_templates_name_key'
  ) then
    alter table public.email_templates add constraint email_templates_name_key unique (name);
  end if;
end;
$$;

-- ===========================================================================
-- 2. Email Outbound (history / log)
-- ===========================================================================
create table if not exists public.email_outbound (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid references public.profiles (id) on delete set null,
  user_email    text not null,
  user_name     text,
  admin_id      uuid references public.admin_users (id) on delete set null,
  admin_name    text,
  subject       text not null,
  body_html     text not null,
  template_id   uuid references public.email_templates (id) on delete set null,
  status        text not null default 'pending'
                check (status in ('pending','sent','delivered','failed','bounced')),
  error_message text,
  message_id    text,
  sent_at       timestamptz,
  created_at    timestamptz not null default now()
);

create index if not exists idx_email_outbound_user on public.email_outbound (user_id);
create index if not exists idx_email_outbound_created on public.email_outbound (created_at desc);
create index if not exists idx_email_outbound_status on public.email_outbound (status);

-- ===========================================================================
-- 3. Seed email templates (professionally designed, responsive, branded)
-- ===========================================================================
insert into public.email_templates (name, category, subject, heading, body_html) values

('Welcome to MeridianTrustRegion', 'welcome',
 'Welcome to MeridianTrustRegion, {{name}}',
 'Welcome to MeridianTrustRegion',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:22px;font-weight:700}.header p{color:#a8b9d6;margin:0;font-size:14px}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>Welcome to MeridianTrustRegion</h1><p>Your account is ready</p></div><div class="body"><p>Dear {{name}},</p><p>Welcome to <strong>MeridianTrustRegion</strong>. Your account has been successfully created and is ready to use.</p><p>You now have access to:</p><ul><li>Multi-currency checking and savings accounts</li><li>Secure local and international transfers</li><li>Virtual and physical debit cards</li><li>Certificates of deposit and savings goals</li><li>Mortgage services and loan products</li></ul><p>To get started, log in to your dashboard and explore the full range of banking services available to you.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Account Notification', 'account',
 'Important Account Notification — MeridianTrustRegion',
 'Account Notification',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.body .highlight{background:#f0f4ff;padding:16px;border-radius:10px;border-left:4px solid #1a5cff}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><div class="highlight">{{message}}</div><p>If you have any questions, please contact our support team. We are here to help 24/7.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Transaction Alert', 'transaction',
 'Transaction Alert — MeridianTrustRegion',
 'Transaction Alert',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.amount{font-size:26px;font-weight:700;color:#1a5cff;text-align:center;padding:16px;background:#f0f4ff;border-radius:10px;margin:16px 0}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><p>{{message}}</p><p>If you did not authorize this transaction, please contact our support team immediately.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Security Alert', 'security',
 'Security Alert — MeridianTrustRegion',
 'Security Alert',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#b91c1c,#7f1d1d);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.body .alert-box{background:#fef2f2;padding:16px;border-radius:10px;border-left:4px solid #dc2626}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><div class="alert-box">{{message}}</div><p>If this was not you, please contact our support team immediately so we can secure your account.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('General Announcement', 'announcement',
 'MeridianTrustRegion — {{heading}}',
 '{{heading}}',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:22px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p>{{message}}<br><p style="margin-top:16px">Thank you for banking with MeridianTrustRegion.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('General Notification', 'notification',
 'MeridianTrustRegion — {{heading}}',
 '{{heading}}',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p>{{message}}<p>If you have any questions, please do not hesitate to contact our support team.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>')

on conflict (name) do nothing;

-- ===========================================================================
-- 4. Expand supported currencies (worldwide, ISO 4217)
-- ===========================================================================
insert into public.currencies (code, name, symbol, is_base, enabled) values
  ('AED', 'UAE Dirham', 'د.إ', false, true),
  ('AFN', 'Afghan Afghani', '؋', false, true),
  ('ALL', 'Albanian Lek', 'L', false, true),
  ('AMD', 'Armenian Dram', '֏', false, true),
  ('ANG', 'Netherlands Antillean Guilder', 'ƒ', false, true),
  ('AOA', 'Angolan Kwanza', 'Kz', false, true),
  ('ARS', 'Argentine Peso', '$', false, true),
  ('AUD', 'Australian Dollar', 'A$', false, true),
  ('AWG', 'Aruban Florin', 'ƒ', false, true),
  ('AZN', 'Azerbaijani Manat', '₼', false, true),
  ('BAM', 'Bosnia-Herzegovina Convertible Mark', 'KM', false, true),
  ('BBD', 'Barbadian Dollar', 'Bds$', false, true),
  ('BDT', 'Bangladeshi Taka', '৳', false, true),
  ('BGN', 'Bulgarian Lev', 'лв', false, true),
  ('BHD', 'Bahraini Dinar', '.د.ب', false, true),
  ('BIF', 'Burundian Franc', 'FBu', false, true),
  ('BMD', 'Bermudian Dollar', '$', false, true),
  ('BND', 'Brunei Dollar', 'B$', false, true),
  ('BOB', 'Bolivian Boliviano', 'Bs.', false, true),
  ('BRL', 'Brazilian Real', 'R$', false, true),
  ('BSD', 'Bahamian Dollar', 'B$', false, true),
  ('BTN', 'Bhutanese Ngultrum', 'Nu.', false, true),
  ('BWP', 'Botswana Pula', 'P', false, true),
  ('BYN', 'Belarusian Ruble', 'Br', false, true),
  ('BZD', 'Belize Dollar', 'BZ$', false, true),
  ('CDF', 'Congolese Franc', 'FC', false, true),
  ('CHF', 'Swiss Franc', 'CHF', false, true),
  ('CLP', 'Chilean Peso', '$', false, true),
  ('CNY', 'Chinese Yuan', '¥', false, true),
  ('COP', 'Colombian Peso', '$', false, true),
  ('CRC', 'Costa Rican Colón', '₡', false, true),
  ('CUP', 'Cuban Peso', '$', false, true),
  ('CVE', 'Cape Verdean Escudo', 'Esc', false, true),
  ('CZK', 'Czech Koruna', 'Kč', false, true),
  ('DJF', 'Djiboutian Franc', 'Fdj', false, true),
  ('DKK', 'Danish Krone', 'kr', false, true),
  ('DOP', 'Dominican Peso', 'RD$', false, true),
  ('DZD', 'Algerian Dinar', 'د.ج', false, true),
  ('EGP', 'Egyptian Pound', 'E£', false, true),
  ('ERN', 'Eritrean Nakfa', 'Nfk', false, true),
  ('ETB', 'Ethiopian Birr', 'Br', false, true),
  ('EUR', 'Euro', '€', false, true),
  ('FJD', 'Fijian Dollar', 'FJ$', false, true),
  ('FKP', 'Falkland Islands Pound', '£', false, true),
  ('FOK', 'Faroese Króna', 'kr', false, true),
  ('GBP', 'British Pound', '£', false, true),
  ('GEL', 'Georgian Lari', '₾', false, true),
  ('GGP', 'Guernsey Pound', '£', false, true),
  ('GHS', 'Ghanaian Cedi', '₵', false, true),
  ('GIP', 'Gibraltar Pound', '£', false, true),
  ('GMD', 'Gambian Dalasi', 'D', false, true),
  ('GNF', 'Guinean Franc', 'FG', false, true),
  ('GTQ', 'Guatemalan Quetzal', 'Q', false, true),
  ('GYD', 'Guyanese Dollar', 'G$', false, true),
  ('HKD', 'Hong Kong Dollar', 'HK$', false, true),
  ('HNL', 'Honduran Lempira', 'L', false, true),
  ('HRK', 'Croatian Kuna', 'kn', false, true),
  ('HTG', 'Haitian Gourde', 'G', false, true),
  ('HUF', 'Hungarian Forint', 'Ft', false, true),
  ('IDR', 'Indonesian Rupiah', 'Rp', false, true),
  ('ILS', 'Israeli New Shekel', '₪', false, true),
  ('IMP', 'Isle of Man Pound', '£', false, true),
  ('INR', 'Indian Rupee', '₹', false, true),
  ('IQD', 'Iraqi Dinar', 'ع.د', false, true),
  ('IRR', 'Iranian Rial', '﷼', false, true),
  ('ISK', 'Icelandic Króna', 'kr', false, true),
  ('JEP', 'Jersey Pound', '£', false, true),
  ('JMD', 'Jamaican Dollar', 'J$', false, true),
  ('JOD', 'Jordanian Dinar', 'د.ا', false, true),
  ('JPY', 'Japanese Yen', '¥', false, true),
  ('KES', 'Kenyan Shilling', 'KSh', false, true),
  ('KGS', 'Kyrgyzstani Som', 'сом', false, true),
  ('KHR', 'Cambodian Riel', '៛', false, true),
  ('KID', 'Kiribati Dollar', '$', false, true),
  ('KMF', 'Comorian Franc', 'CF', false, true),
  ('KRW', 'South Korean Won', '₩', false, true),
  ('KWD', 'Kuwaiti Dinar', 'د.ك', false, true),
  ('KYD', 'Cayman Islands Dollar', 'CI$', false, true),
  ('KZT', 'Kazakhstani Tenge', '₸', false, true),
  ('LAK', 'Lao Kip', '₭', false, true),
  ('LBP', 'Lebanese Pound', 'ل.ل', false, true),
  ('LKR', 'Sri Lankan Rupee', 'Rs', false, true),
  ('LRD', 'Liberian Dollar', 'L$', false, true),
  ('LSL', 'Lesotho Loti', 'L', false, true),
  ('LYD', 'Libyan Dinar', 'ل.د', false, true),
  ('MAD', 'Moroccan Dirham', 'د.م.', false, true),
  ('MDL', 'Moldovan Leu', 'L', false, true),
  ('MGA', 'Malagasy Ariary', 'Ar', false, true),
  ('MKD', 'Macedonian Denar', 'ден', false, true),
  ('MMK', 'Myanmar Kyat', 'K', false, true),
  ('MNT', 'Mongolian Tögrög', '₮', false, true),
  ('MOP', 'Macanese Pataca', 'MOP$', false, true),
  ('MRU', 'Mauritanian Ouguiya', 'UM', false, true),
  ('MUR', 'Mauritian Rupee', '₨', false, true),
  ('MVR', 'Maldivian Rufiyaa', 'Rf', false, true),
  ('MWK', 'Malawian Kwacha', 'MK', false, true),
  ('MXN', 'Mexican Peso', '$', false, true),
  ('MYR', 'Malaysian Ringgit', 'RM', false, true),
  ('MZN', 'Mozambican Metical', 'MT', false, true),
  ('NAD', 'Namibian Dollar', 'N$', false, true),
  ('NGN', 'Nigerian Naira', '₦', false, true),
  ('NIO', 'Nicaraguan Córdoba', 'C$', false, true),
  ('NOK', 'Norwegian Krone', 'kr', false, true),
  ('NPR', 'Nepalese Rupee', '₨', false, true),
  ('NZD', 'New Zealand Dollar', 'NZ$', false, true),
  ('OMR', 'Omani Rial', 'ر.ع.', false, true),
  ('PAB', 'Panamanian Balboa', 'B/.', false, true),
  ('PEN', 'Peruvian Sol', 'S/', false, true),
  ('PGK', 'Papua New Guinean Kina', 'K', false, true),
  ('PHP', 'Philippine Peso', '₱', false, true),
  ('PKR', 'Pakistani Rupee', '₨', false, true),
  ('PLN', 'Polish Złoty', 'zł', false, true),
  ('PYG', 'Paraguayan Guaraní', '₲', false, true),
  ('QAR', 'Qatari Riyal', 'ر.ق', false, true),
  ('RON', 'Romanian Leu', 'lei', false, true),
  ('RSD', 'Serbian Dinar', 'дин', false, true),
  ('RUB', 'Russian Ruble', '₽', false, true),
  ('RWF', 'Rwandan Franc', 'FRw', false, true),
  ('SAR', 'Saudi Riyal', '﷼', false, true),
  ('SBD', 'Solomon Islands Dollar', 'SI$', false, true),
  ('SCR', 'Seychellois Rupee', '₨', false, true),
  ('SDG', 'Sudanese Pound', 'ج.س.', false, true),
  ('SEK', 'Swedish Krona', 'kr', false, true),
  ('SGD', 'Singapore Dollar', 'S$', false, true),
  ('SHP', 'Saint Helena Pound', '£', false, true),
  ('SLL', 'Sierra Leonean Leone', 'Le', false, true),
  ('SOS', 'Somali Shilling', 'Sh', false, true),
  ('SRD', 'Surinamese Dollar', '$', false, true),
  ('SSP', 'South Sudanese Pound', '£', false, true),
  ('STN', 'São Tomé and Príncipe Dobra', 'Db', false, true),
  ('SYP', 'Syrian Pound', '£', false, true),
  ('SZL', 'Eswatini Lilangeni', 'E', false, true),
  ('THB', 'Thai Baht', '฿', false, true),
  ('TJS', 'Tajikistani Somoni', 'ЅМ', false, true),
  ('TMT', 'Turkmenistani Manat', 'm', false, true),
  ('TND', 'Tunisian Dinar', 'د.ت', false, true),
  ('TOP', 'Tongan Paʻanga', 'T$', false, true),
  ('TRY', 'Turkish Lira', '₺', false, true),
  ('TTD', 'Trinidad and Tobago Dollar', 'TT$', false, true),
  ('TVD', 'Tuvaluan Dollar', '$', false, true),
  ('TWD', 'New Taiwan Dollar', 'NT$', false, true),
  ('TZS', 'Tanzanian Shilling', 'TSh', false, true),
  ('UAH', 'Ukrainian Hryvnia', '₴', false, true),
  ('UGX', 'Ugandan Shilling', 'USh', false, true),
  ('USD', 'US Dollar', '$', true,  true),
  ('UYU', 'Uruguayan Peso', '$U', false, true),
  ('UZS', 'Uzbekistani Som', 'сўм', false, true),
  ('VES', 'Venezuelan Bolívar', 'Bs.', false, true),
  ('VND', 'Vietnamese Đồng', '₫', false, true),
  ('VUV', 'Vanuatu Vatu', 'VT', false, true),
  ('WST', 'Samoan Tālā', 'WS$', false, true),
  ('XAF', 'Central African CFA Franc', 'FCFA', false, true),
  ('XCD', 'East Caribbean Dollar', 'EC$', false, true),
  ('XDR', 'Special Drawing Rights', 'SDR', false, true),
  ('XOF', 'West African CFA Franc', 'F.CFA', false, true),
  ('XPF', 'CFP Franc', '₣', false, true),
  ('YER', 'Yemeni Rial', '﷼', false, true),
  ('ZAR', 'South African Rand', 'R', false, true),
  ('ZMW', 'Zambian Kwacha', 'ZK', false, true),
  ('ZWL', 'Zimbabwean Dollar', 'Z$', false, true)
on conflict (code) do nothing;

-- ===========================================================================
-- 5. Update handle_new_user to store display_currency from registration
-- ===========================================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin text := new.raw_user_meta_data ->> 'pin';
  v_display_currency text := new.raw_user_meta_data ->> 'display_currency';
begin
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;

  -- Set display_currency if provided
  if v_display_currency is not null and v_display_currency ~ '^[A-Z]{3}$' then
    update public.profiles
      set display_currency = upper(v_display_currency)
    where id = new.id and display_currency is distinct from upper(v_display_currency);
  end if;

  if v_pin is not null and v_pin ~ '^[0-9]{4}$' then
    insert into public.customer_pins (user_id, pin_hash, updated_at)
    values (new.id, public.hash_customer_pin(v_pin), now())
    on conflict (user_id) do update
      set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, updated_at = now();
  end if;

  return new;
end;
$$;

-- Update handle_new_profile to create the default account in the user's
-- selected currency instead of always the base currency
create or replace function public.handle_new_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account_id uuid;
  v_cur text;
  v_card_number text;
  v_card_brand text;
  v_masked text;
  v_holder text;
  v_exp_month int;
  v_exp_year int;
begin
  -- Use the user's display_currency if available, otherwise fall back to base currency
  select coalesce(nullif(new.display_currency, ''), code)
    into v_cur
    from public.currencies
    where is_base = true
    order by code
    limit 1;
  if v_cur is null then v_cur := 'USD'; end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency)
  values (
    new.id,
    '48' || lpad(floor(random() * 100000000000000000)::bigint::text, 14, '0'),
    new.full_name, 'checking', v_cur
  )
  on conflict do nothing
  returning id into v_account_id;

  if found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_account_id, 0, 0, v_cur)
    on conflict (account_id) do nothing;

    v_card_brand := 'mastercard';
    v_card_number := public.generate_card_number(v_card_brand);
    v_masked := substr(v_card_number, 1, 4) || ' •••• •••• ' || substr(v_card_number, 13, 4);
    v_holder := coalesce(nullif(new.full_name, ''), 'Card Holder');
    v_exp_month := extract(month from now())::int;
    v_exp_year := (extract(year from now())::int) + 4;

    insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type,
      card_brand, expiry_month, expiry_year, cvv, spending_limit, status)
    values (new.id, v_account_id, v_card_number, v_masked, v_holder, 'debit', v_card_brand,
      v_exp_month, v_exp_year, lpad(floor(random() * 900 + 100)::int::text, 3, '0'), 10000, 'active');

    perform public.notify_user(new.id, 'Your card is ready',
      'A debit ' || v_card_brand || ' card ending in ' || substr(v_card_number, 13, 4) || ' was issued to your account.', 'card');
    perform public.notify_user(new.id, 'Welcome to MeridianTrustRegion',
      'Your account has been created. Explore your dashboard to get started.', 'account');
  end if;
  return new;
end;
$$;

-- ===========================================================================
-- 6. Admin RPCs — email templates
-- ===========================================================================
create or replace function public.admin_list_email_templates(
  p_token     text,
  p_category  text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(t) order by t.name), '[]')
  from (
    select id, name, category, subject, heading, substring(body_html, 1, 200) as body_preview, is_active, created_at, updated_at
    from public.email_templates
    where (p_category is null or category = p_category)
    order by name
  ) t into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_get_email_template(
  p_token      text,
  p_template_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_row
  from public.email_templates t
  where t.id = p_template_id;
  if v_row is null then
    raise exception 'TEMPLATE_NOT_FOUND';
  end if;
  return v_row;
end;
$$;

-- ===========================================================================
-- 7. Admin RPC — send email (creates outbound log record; Vercel API sends it)
-- ===========================================================================
create or replace function public.admin_send_email(
  p_token     text,
  p_user_id   uuid,
  p_subject   text,
  p_body_html text,
  p_template_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users;
  v_profile public.profiles%rowtype;
  v_outbound_id uuid;
  v_subject text;
  v_body text;
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;

  v_admin := public.admin_from_token(p_token);
  if v_admin is null then
    raise exception 'UNAUTHORIZED';
  end if;

  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  if p_subject is null or trim(p_subject) = '' then
    raise exception 'SUBJECT_REQUIRED';
  end if;
  if p_body_html is null or length(trim(p_body_html)) < 10 then
    raise exception 'BODY_REQUIRED';
  end if;

  v_subject := replace(replace(p_subject, '{{name}}', coalesce(v_profile.full_name, 'Valued Customer')), '{{heading}}', coalesce(p_subject, ''));
  v_body := replace(replace(p_body_html, '{{name}}', coalesce(v_profile.full_name, 'Valued Customer')), '{{heading}}', coalesce(p_subject, ''));

  insert into public.email_outbound (
    user_id, user_email, user_name, admin_id, admin_name,
    subject, body_html, template_id, status, created_at
  ) values (
    p_user_id, v_profile.email, v_profile.full_name,
    v_admin.id, v_admin.full_name,
    v_subject, v_body, p_template_id, 'pending', now()
  ) returning id into v_outbound_id;

  perform public.log_audit(p_token, 'SEND_EMAIL', 'email_outbound', v_outbound_id::text,
    null, jsonb_build_object('user_email', v_profile.email, 'subject', v_subject));

  return jsonb_build_object(
    'id', v_outbound_id,
    'user_email', v_profile.email,
    'user_name', v_profile.full_name,
    'subject', v_subject,
    'status', 'pending'
  );
end;
$$;

-- ===========================================================================
-- 8. Admin RPC — list email outbound history
-- ===========================================================================
create or replace function public.admin_list_email_outbound(
  p_token   text,
  p_search  text default '',
  p_status  text default null,
  p_limit   int default 50,
  p_offset  int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
  v_total int;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc), '[]'),
         count(*)::int
  from (
    select eo.id, eo.user_email, eo.user_name, eo.admin_name, eo.subject,
           eo.status, eo.error_message, eo.sent_at, eo.created_at,
           et.name as template_name
    from public.email_outbound eo
    left join public.email_templates et on et.id = eo.template_id
    where (p_search = '' or eo.user_email ilike '%' || p_search || '%' or eo.user_name ilike '%' || p_search || '%' or eo.subject ilike '%' || p_search || '%')
      and (p_status is null or eo.status = p_status)
    order by eo.created_at desc
    limit p_limit offset p_offset
  ) e into v_rows, v_total;
  return jsonb_build_object('rows', v_rows, 'total', v_total);
end;
$$;

-- ===========================================================================
-- 9. Admin RPC — update email delivery status (called by Vercel API)
-- ===========================================================================
create or replace function public.admin_update_email_status(
  p_token       text,
  p_outbound_id uuid,
  p_status      text,
  p_error_message text default null,
  p_message_id  text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  update public.email_outbound
    set status = p_status,
        error_message = coalesce(p_error_message, error_message),
        message_id = coalesce(p_message_id, message_id),
        sent_at = case when p_status in ('sent','delivered') and sent_at is null then now() else sent_at end
  where id = p_outbound_id;
end;
$$;

-- Allow service_role to update email status without admin token
create or replace function public.sys_update_email_status(
  p_outbound_id  uuid,
  p_status       text,
  p_error_message text default null,
  p_message_id   text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.email_outbound
    set status = p_status,
        error_message = coalesce(p_error_message, error_message),
        message_id = coalesce(p_message_id, message_id),
        sent_at = case when p_status in ('sent','delivered') and sent_at is null then now() else sent_at end
  where id = p_outbound_id;
end;
$$;

-- ===========================================================================
-- 10. Admin list users — ensure display_currency and filter by currency
-- ===========================================================================
-- Remove the legacy 5-argument overload so PostgREST can resolve calls
-- unambiguously (otherwise "function is not unique" breaks admin lookups).
drop function if exists public.admin_list_users(text, text, text, integer, integer);
create or replace function public.admin_list_users(
  p_token     text,
  p_search    text default '',
  p_status    text default null,
  p_currency  text default null,
  p_limit     int default 100,
  p_offset    int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_rows jsonb;
  v_total int;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]'), count(*)::int
  from (
    select p.*,
      (select count(*) from public.accounts a where a.user_id = p.id) as account_count,
      (select coalesce(sum(b.ledger_balance), 0) from public.account_balances b
        join public.accounts a on a.id = b.account_id where a.user_id = p.id) as total_balance
    from public.profiles p
    where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or p.status = p_status)
      and (p_currency is null or upper(p.display_currency) = upper(p_currency))
    order by p.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows, v_total;
  return jsonb_build_object('rows', v_rows, 'total', v_total);
end;
$$;

-- ===========================================================================
-- 11. Grants
-- ===========================================================================
grant execute on function public.admin_list_email_templates(text, text) to anon, authenticated;
grant execute on function public.admin_get_email_template(text, uuid) to anon, authenticated;
grant execute on function public.admin_send_email(text, uuid, text, text, uuid) to anon, authenticated;
grant execute on function public.admin_list_email_outbound(text, text, text, int, int) to anon, authenticated;
grant execute on function public.admin_update_email_status(text, uuid, text, text, text) to anon, authenticated;
grant execute on function public.sys_update_email_status(uuid, text, text, text) to anon, authenticated;

-- ===========================================================================
-- >>> 036_make_admin.sql
-- ===========================================================================
-- ===========================================================================
-- MeridianTrustRegion — Make a customer an admin
-- ===========================================================================
-- Run this in the Supabase SQL Editor AFTER migration 035.
-- Replace the password hash with whatever temp password you want.
-- The user can then change their password in the admin Settings page.
--
-- Usage:
--   1. Run this script as-is (sets temp password "Admin@123")
--   2. Tell the user to log in at /admin/login.html
--   3. They should change their password immediately in admin Settings
-- ===========================================================================

do $$
declare
  v_profile public.profiles%rowtype;
  v_role_id uuid;
begin
  -- Find the user by email
  select * into v_profile
  from public.profiles
  where lower(email) = lower('meridiantrustregionbank@gmail.com');

  if not found then
    raise exception 'User with email meridiantrustregionbank@gmail.com not found. Have they signed up?';
  end if;

  -- Get the super_admin role ID
  select id into v_role_id
  from public.admin_roles
  where name = 'super_admin';

  if not found then
    raise exception 'No super_admin role found. Run bootstrap migration first.';
  end if;

  -- Insert into admin_users (upsert: update if already exists)
  insert into public.admin_users (email, password_hash, full_name, role_id, status)
  values (
    lower('meridiantrustregionbank@gmail.com'),
    public.admin_hash_password('Admin@123'),
    coalesce(v_profile.full_name, 'Admin'),
    v_role_id,
    'active'
  )
  on conflict (email) do update
    set role_id = v_role_id,
        status = 'active',
        password_hash = case when public.admin_users.status = 'suspended' then public.admin_users.password_hash else excluded.password_hash end,
        updated_at = now();

  raise notice 'Admin user created/updated for % (temp password: Admin@123)', v_profile.email;
end;
$$;

-- ===========================================================================
-- >>> 037_remove_auto_confirm.sql
-- ===========================================================================
-- MeridianTrustRegion - Migration 037
-- Remove auto-email-confirm trigger (migration 022 workaround)
--
-- Migration 022 added an after-insert trigger that automatically confirmed
-- every new user's email to work around Supabase's unreliable built-in email
-- delivery. Now that custom SMTP (Resend) is configured, new users MUST
-- verify their email before they can sign in.
--
-- The login page already shows an "Email not confirmed" notice with a
-- resend button, and the register page shows a "Confirm your email" step
-- after signup. Removing the trigger restores the proper verification flow.
-- ===========================================================================

-- Drop the trigger (idempotent)
drop trigger if exists on_auth_user_created_confirm on auth.users;

-- Drop the trigger function (idempotent)
drop function if exists public.mark_auth_email_confirmed();

-- ===========================================================================
-- MeridianTrustRegion — Migration 038
-- Fix ambiguous admin_list_users overloads
-- ---------------------------------------------------------------------------
-- Two overloads of admin_list_users existed (one with p_currency and one
-- without). PostgREST could not choose a candidate when the frontend called
-- it with p_token/p_search/p_limit/p_offset, raising:
--   "function public.admin_list_users(...) is not unique"
-- This broke admin lookups such as creating a transaction, issuing a card,
-- sending a notification, and loading user currencies.
--
-- Fix: keep only the 6-argument version (with p_currency) and drop the
-- legacy 5-argument version.
-- ===========================================================================

drop function if exists public.admin_list_users(text, text, text, integer, integer);

grant execute on function public.admin_list_users(text, text, text, text, integer, integer)
  to anon, authenticated;

-- Ask PostgREST to refresh its cached schema/signatures.
notify pgrst, 'reload schema';

-- ===========================================================================
-- MeridianTrustRegion — Migration 039
-- Transfers wait for admin approval after IMF verification
-- ---------------------------------------------------------------------------
-- New business rule:
--   1. Customer creates a transfer            -> status 'awaiting_imf_verification'
--      (funds are held / debited up-front).
--   2. Customer enters their IMF code         -> customer_verify_imf() now sets the
--      transfer + related transaction to 'pending' (NOT 'completed'). The held
--      funds stay held and the recipient is NOT credited yet.
--   3. Admin approves on the admin dashboard  -> admin_update_local_transfer /
--      admin_update_intl_transfer / admin_update_withdrawal /
--      admin_update_crypto_withdrawal with status 'completed' releases the funds
--      (credits an internal recipient for local transfers), syncs the related
--      transaction and notifies the customer.
--   4. Admin rejects (failed / cancelled)     -> held funds are refunded to the
--      customer's account and the customer is notified.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. customer_verify_imf — verify the IMF, then park the transfer as 'pending'
-- ---------------------------------------------------------------------------
create or replace function public.customer_verify_imf(
  p_transfer_type text,
  p_transfer_id uuid,
  p_code text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_code public.transaction_codes%rowtype;
  v_hash text;
  v_fail int;
  v_ref text;
  v_xfer public.international_transfers%rowtype;
  v_wd public.crypto_withdrawals%rowtype;
  v_uw public.withdrawals%rowtype;
  v_lt public.local_transfers%rowtype;
begin
  if p_transfer_type not in ('local_transfer', 'withdrawal', 'international_transfer', 'crypto_withdrawal') then
    return jsonb_build_object('status', 'invalid_type');
  end if;
  if p_code is null or trim(p_code) = '' then
    return jsonb_build_object('status', 'invalid_format');
  end if;

  if p_transfer_type = 'local_transfer' then
    select user_id into v_uid from public.local_transfers where id = p_transfer_id;
  elsif p_transfer_type = 'withdrawal' then
    select user_id into v_uid from public.withdrawals where id = p_transfer_id;
  elsif p_transfer_type = 'international_transfer' then
    select user_id into v_uid from public.international_transfers where id = p_transfer_id;
  else
    select user_id into v_uid from public.crypto_withdrawals where id = p_transfer_id;
  end if;
  if v_uid is null or v_uid is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_code from public.transaction_codes
    where user_id = v_uid and code_type = 'imf' and status = 'active'
    order by created_at desc limit 1
    for update;
  if not found then
    return jsonb_build_object('status', 'not_issued');
  end if;
  if v_code.expires_at <= now() then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'expired');
  end if;
  if v_code.attempts >= v_code.max_attempts then
    update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
    return jsonb_build_object('status', 'locked', 'attempts_left', 0);
  end if;

  v_hash := public.hash_verification_code(p_code);
  if v_hash <> v_code.code_hash then
    v_fail := v_code.attempts + 1;
    update public.transaction_codes set attempts = v_fail, updated_at = now() where id = v_code.id;
    insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
    values (v_code.id, v_uid, 'imf', 'invalid_attempt', jsonb_build_object('attempts', v_fail, 'transfer_type', p_transfer_type, 'transfer_id', p_transfer_id));
    if v_fail >= v_code.max_attempts then
      update public.transaction_codes set status = 'expired', updated_at = now() where id = v_code.id;
      return jsonb_build_object('status', 'locked', 'attempts_left', 0);
    end if;
    return jsonb_build_object('status', 'invalid_code', 'attempts_left', greatest(0, v_code.max_attempts - v_fail));
  end if;

  -- Consume the IMF.
  update public.transaction_codes
    set uses = uses + 1,
        status = case when uses + 1 >= max_uses then 'used' else 'active' end,
        used_at = case when uses + 1 >= max_uses then now() else used_at end,
        updated_at = now()
  where id = v_code.id;

  -- IMF accepted: park the transfer as 'pending' until an admin approves it.
  -- Held funds stay held and recipients are credited only on admin approval.
  if p_transfer_type = 'local_transfer' then
    select * into v_lt from public.local_transfers where id = p_transfer_id for update;
    if v_lt.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_lt.reference);
    end if;
    update public.local_transfers set status = 'pending', updated_at = now() where id = v_lt.id;
    update public.transactions set status = 'pending', updated_at = now() where related_id = v_lt.id;
    perform public.notify_user(v_uid, 'Transfer pending approval',
      'Your transfer of ' || to_char(v_lt.amount, 'FM9,999,999,990.00') || ' ' || v_lt.currency ||
      ' to ' || v_lt.recipient_name || ' passed the final verification and is now pending admin approval. Ref: ' ||
      v_lt.reference || '.', 'transfer');
    v_ref := v_lt.reference;

  elsif p_transfer_type = 'withdrawal' then
    select * into v_uw from public.withdrawals where id = p_transfer_id for update;
    if v_uw.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_uw.reference);
    end if;
    update public.withdrawals set status = 'pending', updated_at = now() where id = v_uw.id;
    update public.transactions set status = 'pending', updated_at = now()
      where related_id = v_uw.id and direction = 'debit';
    perform public.notify_user(v_uid, 'Transfer pending approval',
      'Your transfer ' || v_uw.reference || ' passed the final verification and is now pending admin approval.', 'transfer');
    v_ref := v_uw.reference;

  elsif p_transfer_type = 'international_transfer' then
    select * into v_xfer from public.international_transfers where id = p_transfer_id for update;
    if v_xfer.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_xfer.reference);
    end if;
    update public.international_transfers set status = 'pending', updated_at = now() where id = v_xfer.id;
    update public.transactions set status = 'pending', updated_at = now() where related_id = v_xfer.id;
    perform public.notify_user(v_uid, 'Transfer pending approval',
      'International transfer ' || v_xfer.reference || ' passed the final verification and is now pending admin approval.', 'transfer');
    v_ref := v_xfer.reference;

  else
    select * into v_wd from public.crypto_withdrawals where id = p_transfer_id for update;
    if v_wd.status <> 'awaiting_imf_verification' then
      return jsonb_build_object('status', 'not_pending', 'reference', v_wd.reference);
    end if;
    update public.crypto_withdrawals set status = 'pending', updated_at = now() where id = v_wd.id;
    update public.transactions set status = 'pending', updated_at = now() where related_id = v_wd.id;
    perform public.notify_user(v_uid, 'Withdrawal pending approval',
      'Crypto withdrawal ' || v_wd.reference || ' passed the final verification and is now pending admin approval.', 'transfer');
    v_ref := v_wd.reference;
  end if;

  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_code.id, v_uid, 'imf', 'verified', jsonb_build_object('transfer_type', p_transfer_type, 'transfer_id', p_transfer_id, 'reference', v_ref, 'transfer_status', 'pending'));

  return jsonb_build_object(
    'status', 'ok', 'reference', v_ref, 'transfer_id', p_transfer_id::text, 'transfer_status', 'pending'
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. admin_update_local_transfer — approval releases funds; rejection refunds
-- ---------------------------------------------------------------------------
create or replace function public.admin_update_local_transfer(p_token text, p_transfer_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_lt public.local_transfers%rowtype;
  v_dest public.accounts%rowtype;
  v_recipient_name text;
  v_refund boolean := false;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_lt from public.local_transfers where id = p_transfer_id for update;
  if not found then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  if v_lt.status = p_status then
    return;
  end if;

  if not (
    (v_lt.status = 'awaiting_imf_verification' and p_status in ('pending', 'processing', 'completed', 'failed', 'cancelled')) or
    (v_lt.status = 'pending'   and p_status in ('processing', 'completed', 'failed', 'cancelled')) or
    (v_lt.status = 'processing' and p_status in ('completed', 'failed', 'cancelled')) or
    (v_lt.status = 'completed' and p_status = 'reversed')
  ) then
    raise exception 'INVALID_STATUS_TRANSITION';
  end if;

  select to_jsonb(t) into v_old from public.local_transfers t where id = p_transfer_id;

  update public.local_transfers set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_transfer_id;

  update public.transactions set status = p_status, updated_at = now() where related_id = p_transfer_id;

  v_refund := p_status in ('failed', 'cancelled', 'reversed');
  if v_refund then
    perform public.apply_balance_change(v_lt.from_account_id, v_lt.amount + v_lt.fee, v_lt.currency);
    perform public.record_transaction(
      v_lt.user_id, v_lt.from_account_id, 'reversal', 'credit',
      v_lt.amount + v_lt.fee, v_lt.currency, 'completed',
      'Refund - transfer ' || v_lt.reference || ' (' || p_status || ')',
      'MeridianTrustRegion', v_lt.recipient_name, 0, v_lt.id
    );
  end if;

  -- Approval (completion) releases the held funds to the internal recipient.
  if p_status = 'completed' and v_old->>'status' is distinct from 'completed' then
    if v_lt.internal_recipient is not null then
      select * into v_dest from public.accounts
        where user_id = v_lt.internal_recipient and currency = v_lt.currency
        order by created_at limit 1;
      if found then
        perform public.apply_balance_change(v_dest.id, v_lt.amount, v_lt.currency);
        select full_name into v_recipient_name from public.profiles where id = v_lt.internal_recipient;
        perform public.record_transaction(
          v_lt.internal_recipient, v_dest.id, 'local_transfer', 'credit', v_lt.amount, v_lt.currency,
          'completed', 'Incoming local transfer', v_lt.recipient_name, coalesce(v_recipient_name, v_lt.recipient_name), 0, v_lt.id);
        perform public.notify_user(v_lt.internal_recipient, 'Transfer received',
          'You received ' || to_char(v_lt.amount, 'FM9,999,999,990.00') || ' ' || v_lt.currency || '.', 'transfer');
      end if;
    end if;
  end if;

  if p_status = 'completed' then
    perform public.notify_user(v_lt.user_id, 'Transfer approved',
      'Your transfer of ' || to_char(v_lt.amount, 'FM9,999,999,990.00') || ' ' || v_lt.currency ||
      ' to ' || v_lt.recipient_name || ' has been approved and completed. Ref: ' || v_lt.reference || '.', 'transfer');
  elsif v_refund then
    perform public.notify_user(v_lt.user_id, 'Transfer ' || p_status,
      'Transfer ' || v_lt.reference || ' was ' || p_status || ' by the bank. ' ||
      to_char(v_lt.amount + v_lt.fee, 'FM9,999,999,990.00') || ' ' || v_lt.currency || ' was returned to your account.', 'transfer');
  end if;

  perform public.log_audit(p_token, 'UPDATE_STATUS', 'local_transfer', p_transfer_id::text, v_old,
    jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. admin_update_intl_transfer — approval notifies; rejection refunds
-- ---------------------------------------------------------------------------
create or replace function public.admin_update_intl_transfer(p_token text, p_transfer_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_ix public.international_transfers%rowtype;
  v_refund boolean := false;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_ix from public.international_transfers where id = p_transfer_id for update;
  if not found then
    raise exception 'TRANSFER_NOT_FOUND';
  end if;
  if v_ix.status = p_status then
    return;
  end if;

  if not (
    (v_ix.status = 'awaiting_admin_verification' and p_status in ('pending', 'processing', 'completed', 'failed', 'cancelled')) or
    (v_ix.status = 'awaiting_imf_verification'  and p_status in ('pending', 'processing', 'completed', 'failed', 'cancelled')) or
    (v_ix.status = 'pending'    and p_status in ('processing', 'completed', 'failed', 'cancelled')) or
    (v_ix.status = 'processing' and p_status in ('completed', 'failed', 'cancelled')) or
    (v_ix.status = 'completed'  and p_status = 'reversed')
  ) then
    raise exception 'INVALID_STATUS_TRANSITION';
  end if;

  select to_jsonb(t) into v_old from public.international_transfers t where id = p_transfer_id;

  update public.international_transfers set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_transfer_id;

  update public.transactions set status = p_status, updated_at = now() where related_id = p_transfer_id;

  v_refund := p_status in ('failed', 'cancelled', 'reversed');
  if v_refund then
    perform public.apply_balance_change(v_ix.from_account_id, v_ix.amount + v_ix.fee, v_ix.currency);
    perform public.record_transaction(
      v_ix.user_id, v_ix.from_account_id, 'reversal', 'credit',
      v_ix.amount + v_ix.fee, v_ix.currency, 'completed',
      'Refund - transfer ' || v_ix.reference || ' (' || p_status || ')',
      'MeridianTrustRegion', v_ix.recipient_name, 0, v_ix.id
    );
  end if;

  if p_status = 'completed' then
    perform public.notify_user(v_ix.user_id, 'Transfer approved',
      'Your international transfer ' || v_ix.reference || ' has been approved and completed.', 'transfer');
  elsif v_refund then
    perform public.notify_user(v_ix.user_id, 'Transfer ' || p_status,
      'Transfer ' || v_ix.reference || ' was ' || p_status || ' by the bank. ' ||
      to_char(v_ix.amount + v_ix.fee, 'FM9,999,999,990.00') || ' ' || v_ix.currency || ' was returned to your account.', 'transfer');
  end if;

  perform public.log_audit(p_token, 'UPDATE_STATUS', 'international_transfer', p_transfer_id::text, v_old,
    jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. admin_update_crypto_withdrawal — approval notifies; rejection refunds
-- ---------------------------------------------------------------------------
create or replace function public.admin_update_crypto_withdrawal(
  p_token text,
  p_withdrawal_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old jsonb;
  v_wd public.crypto_withdrawals%rowtype;
  v_refund boolean := false;
begin
  if not public.admin_can(p_token, 'transfers.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('pending', 'processing', 'completed', 'failed', 'cancelled', 'reversed') then
    raise exception 'INVALID_STATUS';
  end if;

  select * into v_wd from public.crypto_withdrawals where id = p_withdrawal_id for update;
  if not found then
    raise exception 'WITHDRAWAL_NOT_FOUND';
  end if;
  if v_wd.status = p_status then
    return;
  end if;

  if not (
    (v_wd.status = 'awaiting_admin_verification' and p_status in ('pending', 'processing', 'completed', 'failed', 'cancelled')) or
    (v_wd.status = 'awaiting_imf_verification'  and p_status in ('pending', 'processing', 'completed', 'failed', 'cancelled')) or
    (v_wd.status = 'pending'    and p_status in ('processing', 'completed', 'failed', 'cancelled')) or
    (v_wd.status = 'processing' and p_status in ('completed', 'failed', 'cancelled')) or
    (v_wd.status = 'completed'  and p_status = 'reversed')
  ) then
    raise exception 'INVALID_STATUS_TRANSITION';
  end if;

  select to_jsonb(w) into v_old from public.crypto_withdrawals w where id = p_withdrawal_id;

  update public.crypto_withdrawals set status = p_status,
    completed_at = case when p_status = 'completed' then now() else completed_at end,
    updated_at = now()
  where id = p_withdrawal_id;

  update public.transactions set status = p_status, updated_at = now() where related_id = p_withdrawal_id;

  v_refund := p_status in ('failed', 'cancelled', 'reversed');
  if v_refund then
    perform public.apply_balance_change(v_wd.from_account_id, v_wd.amount_fiat + v_wd.fee, v_wd.currency);
    perform public.record_transaction(
      v_wd.user_id, v_wd.from_account_id, 'reversal', 'credit',
      v_wd.amount_fiat + v_wd.fee, v_wd.currency, 'completed',
      'Refund - crypto withdrawal ' || v_wd.reference || ' (' || p_status || ')',
      'MeridianTrustRegion', upper(v_wd.asset) || ' withdrawal', 0, v_wd.id
    );
  end if;

  if p_status = 'completed' then
    perform public.notify_user(v_wd.user_id, 'Withdrawal approved',
      'Your crypto withdrawal ' || v_wd.reference || ' (' || upper(v_wd.asset) || ') has been approved and completed.', 'transfer');
  elsif v_refund then
    perform public.notify_user(v_wd.user_id, 'Withdrawal ' || p_status,
      'Crypto withdrawal ' || v_wd.reference || ' was ' || p_status || ' by the bank. ' ||
      to_char(v_wd.amount_fiat + v_wd.fee, 'FM9,999,999,990.00') || ' ' || v_wd.currency || ' was returned to your account.', 'transfer');
  end if;

  perform public.log_audit(p_token, 'UPDATE_STATUS', 'crypto_withdrawal', p_withdrawal_id::text, v_old,
    jsonb_build_object('status', p_status));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. admin_list_crypto_withdrawals — list crypto withdrawals for the admin
--    transfers page (previously unreachable from the UI)
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_crypto_withdrawals(
  p_token text,
  p_search text default '',
  p_status text default null,
  p_limit int default 100,
  p_offset int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_rows jsonb;
begin
  if not public.admin_can(p_token, 'transfers.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]')
  from (
    select w.*, p.full_name as user_name, p.email as user_email
    from public.crypto_withdrawals w join public.profiles p on p.id = w.user_id
    where (p_search = '' or w.reference ilike '%' || p_search || '%'
           or w.asset ilike '%' || p_search || '%'
           or w.wallet_address ilike '%' || p_search || '%'
           or p.email ilike '%' || p_search || '%')
      and (p_status is null or w.status = p_status)
    order by w.created_at desc limit p_limit offset p_offset
  ) u into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Grants
-- ---------------------------------------------------------------------------
grant execute on function public.admin_list_crypto_withdrawals(text, text, text, int, int) to anon, authenticated;
grant execute on function public.admin_update_local_transfer(text, uuid, text) to anon, authenticated;
grant execute on function public.admin_update_intl_transfer(text, uuid, text) to anon, authenticated;
grant execute on function public.admin_update_crypto_withdrawal(text, uuid, text) to anon, authenticated;

notify pgrst, 'reload schema';

