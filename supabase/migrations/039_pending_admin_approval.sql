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
