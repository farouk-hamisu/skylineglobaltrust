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
