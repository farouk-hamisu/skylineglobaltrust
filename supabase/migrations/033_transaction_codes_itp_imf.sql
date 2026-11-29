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
