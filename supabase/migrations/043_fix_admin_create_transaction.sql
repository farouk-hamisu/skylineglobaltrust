-- skylineglobaltrust - Migration 043
-- Fix admin transaction creation.
--
-- The admin UI calls admin_create_transaction without p_currency and expects
-- the backend to auto-detect the account currency. The previous function
-- required p_currency, so PostgREST could not find a matching function and the
-- UI showed "An unexpected error occurred. Please try again later."
--
-- This version:
--   * makes p_currency optional (defaults to the account currency)
--   * validates the user, account ownership, account status, direction,
--     transaction type, amount, and currency
--   * keeps the balance update and notification behaviour intact

create or replace function public.admin_create_transaction(
  p_token       text,
  p_user_id     uuid,
  p_account_id  uuid,
  p_type        text,
  p_direction   text,
  p_amount      numeric,
  p_currency    text default null,
  p_description text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_tx        public.transactions;
  v_name      text;
  v_account   public.accounts%rowtype;
  v_currency  text;
  v_type      text := lower(trim(coalesce(p_type, '')));
  v_direction text := lower(trim(coalesce(p_direction, '')));
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;

  if p_user_id is null or p_account_id is null then
    raise exception 'INVALID_USER_OR_ACCOUNT';
  end if;

  select full_name into v_name
  from public.profiles
  where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  select * into v_account
  from public.accounts
  where id = p_account_id;
  if not found then
    raise exception 'ACCOUNT_NOT_FOUND';
  end if;

  if v_account.user_id <> p_user_id then
    raise exception 'ACCOUNT_USER_MISMATCH';
  end if;

  if v_account.status <> 'active' then
    raise exception 'ACCOUNT_NOT_ACTIVE';
  end if;

  if v_direction not in ('credit', 'debit') then
    raise exception 'INVALID_DIRECTION';
  end if;

  if v_type not in (
    'deposit', 'withdrawal', 'local_transfer', 'international_transfer',
    'currency_swap', 'loan_disbursement', 'loan_repayment', 'fee',
    'interest', 'reversal', 'adjustment', 'bill_payment', 'cd_deposit',
    'cd_redemption', 'savings_transfer', 'savings_withdrawal',
    'mortgage_disbursement', 'mortgage_payment'
  ) then
    raise exception 'INVALID_TRANSACTION_TYPE';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_AMOUNT';
  end if;

  v_currency := upper(trim(coalesce(p_currency, '')));
  if v_currency = '' then
    v_currency := v_account.currency;
  end if;
  if v_currency <> v_account.currency then
    raise exception 'CURRENCY_MISMATCH';
  end if;

  v_tx := public.record_transaction(
    p_user_id,
    p_account_id,
    v_type,
    v_direction,
    p_amount,
    v_currency,
    'completed',
    nullif(trim(coalesce(p_description, '')), ''),
    case when v_direction = 'credit' then 'skylineglobaltrust' else coalesce(v_name, 'Customer') end,
    case when v_direction = 'credit' then coalesce(v_name, 'Customer') else 'skylineglobaltrust' end
  );

  if v_direction = 'credit' then
    perform public.apply_balance_change(p_account_id, p_amount, v_currency);
    perform public.notify_user(
      p_user_id,
      'Credit received',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_currency || ' credited to your account.',
      'account'
    );
  else
    perform public.apply_balance_change(p_account_id, -p_amount, v_currency);
    perform public.notify_user(
      p_user_id,
      'Debit applied',
      to_char(p_amount, 'FM9,999,999,990.00') || ' ' || v_currency || ' debited from your account.',
      'account'
    );
  end if;

  perform public.log_audit(p_token, 'CREATE', 'transaction', v_tx.id::text, null, to_jsonb(v_tx));
  return to_jsonb(v_tx);
end;
$$;

grant execute on function public.admin_create_transaction(text, uuid, uuid, text, text, numeric, text, text)
  to anon, authenticated;

notify pgrst, 'reload schema';
