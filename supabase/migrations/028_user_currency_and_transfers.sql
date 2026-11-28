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
