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
