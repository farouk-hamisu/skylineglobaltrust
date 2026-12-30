-- skylineglobaltrust - Migration 044
-- Transfer/transaction code catalog + admin editing enhancements.
--
--  1. transfer_codes catalog (ordered list with descriptions)
--  2. transactions.transfer_code (saved and returned to customer history)
--  3. admin_list_transfer_codes RPC
--  4. admin_create_transaction accepts optional p_transfer_code
--  5. admin_update_transaction supports transfer_code and adjusts balances
--     correctly when amount/direction/fee/status changes
--  6. admin_set_user_created_at RPC (validated date/time editing)
--  7. Protect admin-only profile columns from direct customer updates
--  8. Harden admin_send_email recipient validation

-- ===========================================================================
-- 1. Transfer code catalog
-- ===========================================================================
create table if not exists public.transfer_codes (
  code        text primary key,
  name        text not null,
  description text not null,
  sort_order  int not null unique,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

insert into public.transfer_codes (code, name, description, sort_order, is_active) values
  ('AAF', 'Account administration fee', 'A recurring or one-time account-level administration fee charged to the customer.', 1, true),
  ('ACF', 'Account fee collected', 'An account-level fee that has been debited or collected from the customer.', 2, true),
  ('ASF', 'Asset fee', 'A fee based on the value of assets held, often a percentage-based management charge.', 3, true),
  ('PAF', 'Payment amount fee', 'A fee calculated on or tied to a payment amount.', 4, true),
  ('PCF', 'Cash advance fee', 'A fee charged for a cash advance on a credit or charge card.', 5, true),
  ('COT', 'Cost of Transfer', 'A fee charged for processing or completing a transfer.', 6, true),
  ('IMF', 'International Money Financial Code', 'The final verification code required to complete an international transfer or withdrawal.', 7, true),
  ('ITP', 'Internal Transfer Preliminary Code', 'The preliminary verification code required to initiate a transfer or withdrawal.', 8, true),
  ('CTO', 'Cost of Transaction', 'A charge associated with processing or completing a transaction.', 9, true)
on conflict (code) do update
set name = excluded.name,
    description = excluded.description,
    sort_order = excluded.sort_order,
    is_active = true,
    updated_at = now();

alter table public.transfer_codes enable row level security;
revoke all on table public.transfer_codes from anon, authenticated;
grant select on table public.transfer_codes to anon, authenticated;
grant all privileges on table public.transfer_codes to service_role;

drop policy if exists "transfer_codes_select_all" on public.transfer_codes;
create policy "transfer_codes_select_all" on public.transfer_codes
  for select using (true);

-- ===========================================================================
-- 2. Store transfer code on transactions
-- ===========================================================================
alter table public.transactions add column if not exists transfer_code text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.transactions'::regclass
      and conname = 'transactions_transfer_code_fkey'
  ) then
    alter table public.transactions
      add constraint transactions_transfer_code_fkey
      foreign key (transfer_code) references public.transfer_codes(code);
  end if;
end;
$$;

create index if not exists idx_transactions_transfer_code
  on public.transactions (transfer_code);

-- ===========================================================================
-- 3. Admin: list transfer codes (ordered, with descriptions)
-- ===========================================================================
create or replace function public.admin_list_transfer_codes(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not (public.admin_can(p_token, 'transactions.view')
          or public.admin_can(p_token, 'transactions.manage')) then
    raise exception 'FORBIDDEN';
  end if;

  select coalesce(jsonb_agg(to_jsonb(c) order by c.sort_order), '[]')
    into v_rows
  from (
    select code, name, description, sort_order, is_active
    from public.transfer_codes
    where is_active
    order by sort_order
  ) c;

  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

revoke all on function public.admin_list_transfer_codes(text) from public;
grant execute on function public.admin_list_transfer_codes(text) to anon, authenticated;
grant execute on function public.admin_list_transfer_codes(text) to service_role;

-- ===========================================================================
-- 4. Admin: create transaction (optional transfer code)
-- ===========================================================================
drop function if exists public.admin_create_transaction(text, uuid, uuid, text, text, numeric, text, text);

create or replace function public.admin_create_transaction(
  p_token        text,
  p_user_id      uuid,
  p_account_id   uuid,
  p_type         text,
  p_direction    text,
  p_amount       numeric,
  p_currency     text default null,
  p_description  text default null,
  p_transfer_code text default null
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
  v_code      text;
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

  v_code := nullif(upper(trim(coalesce(p_transfer_code, ''))), '');
  if v_code is not null and not exists (
    select 1 from public.transfer_codes where code = v_code and is_active
  ) then
    raise exception 'INVALID_TRANSFER_CODE';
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

  if v_code is not null then
    update public.transactions
       set transfer_code = v_code
     where id = v_tx.id
    returning * into v_tx;
  end if;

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

revoke all on function public.admin_create_transaction(text, uuid, uuid, text, text, numeric, text, text, text) from public;
grant execute on function public.admin_create_transaction(text, uuid, uuid, text, text, numeric, text, text, text) to anon, authenticated;
grant execute on function public.admin_create_transaction(text, uuid, uuid, text, text, numeric, text, text, text) to service_role;

-- ===========================================================================
-- 5. Admin: edit transaction in place (with balance reconciliation)
-- ===========================================================================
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
  v_old            jsonb;
  v_old_tx         public.transactions%rowtype;
  v_tx             public.transactions%rowtype;
  v_amount         numeric;
  v_fee            numeric;
  v_ts             timestamptz;
  v_transfer_code  text;
  v_new_amount     numeric;
  v_new_fee        numeric;
  v_new_direction  text;
  v_new_status     text;
  v_new_currency   text;
  v_account_currency text;
  v_old_effect     numeric := 0;
  v_new_effect     numeric := 0;
  v_delta          numeric := 0;
begin
  if not public.admin_can(p_token, 'transactions.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' or p_fields = '{}'::jsonb then
    raise exception 'NO_FIELDS';
  end if;

  select * into v_old_tx from public.transactions where id = p_tx_id;
  if not found then
    raise exception 'TRANSACTION_NOT_FOUND';
  end if;
  v_old := to_jsonb(v_old_tx);

  if exists (
    select 1 from jsonb_object_keys(p_fields) k
     where k not in ('reference', 'type', 'direction', 'amount', 'currency', 'fee',
                     'status', 'description', 'sender', 'recipient', 'created_at',
                     'transfer_code')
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
     and p_fields->>'type' not in (
       'deposit', 'withdrawal', 'local_transfer', 'international_transfer',
       'currency_swap', 'loan_disbursement', 'loan_repayment', 'fee',
       'interest', 'reversal', 'adjustment', 'bill_payment', 'cd_deposit',
       'cd_redemption', 'savings_transfer', 'savings_withdrawal',
       'mortgage_disbursement', 'mortgage_payment'
     ) then
    raise exception 'INVALID_TYPE';
  end if;

  if p_fields ? 'direction' and p_fields->>'direction' not in ('credit', 'debit') then
    raise exception 'INVALID_DIRECTION';
  end if;

  if p_fields ? 'status'
     and p_fields->>'status' not in (
       'pending', 'awaiting_admin_verification', 'awaiting_imf_verification',
       'processing', 'completed', 'failed', 'cancelled', 'rejected', 'reversed'
     ) then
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

  if p_fields ? 'currency' then
    if not exists (
      select 1 from public.currencies
      where code = upper(trim(coalesce(p_fields->>'currency', '')))
    ) then
      raise exception 'CURRENCY_NOT_FOUND';
    end if;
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

  if p_fields ? 'transfer_code' then
    v_transfer_code := nullif(upper(trim(coalesce(p_fields->>'transfer_code', ''))), '');
    if v_transfer_code is not null and not exists (
      select 1 from public.transfer_codes where code = v_transfer_code and is_active
    ) then
      raise exception 'INVALID_TRANSFER_CODE';
    end if;
  end if;

  -- Resolve resulting values so balance changes can be reconciled in place.
  v_new_amount    := case when p_fields ? 'amount'    then v_amount else v_old_tx.amount end;
  v_new_fee       := case when p_fields ? 'fee'       then v_fee else coalesce(v_old_tx.fee, 0) end;
  v_new_direction := case when p_fields ? 'direction' then p_fields->>'direction' else v_old_tx.direction end;
  v_new_status    := case when p_fields ? 'status'    then p_fields->>'status' else v_old_tx.status end;
  v_new_currency  := case when p_fields ? 'currency'  then upper(trim(p_fields->>'currency')) else v_old_tx.currency end;

  if v_old_tx.account_id is not null then
    select currency into v_account_currency
      from public.accounts where id = v_old_tx.account_id;
  end if;

  -- Balance-affecting statuses: funds held or settled. Failed / cancelled /
  -- rejected / reversed movements do not contribute to the account balance.
  if v_old_tx.account_id is not null then
    if v_old_tx.status in ('pending', 'awaiting_admin_verification', 'awaiting_imf_verification', 'processing', 'completed') then
      v_old_effect := case
        when v_old_tx.direction = 'credit' then v_old_tx.amount - coalesce(v_old_tx.fee, 0)
        else -(v_old_tx.amount + coalesce(v_old_tx.fee, 0))
      end;
    end if;
    if v_new_status in ('pending', 'awaiting_admin_verification', 'awaiting_imf_verification', 'processing', 'completed') then
      v_new_effect := case
        when v_new_direction = 'credit' then v_new_amount - v_new_fee
        else -(v_new_amount + v_new_fee)
      end;
    end if;
  end if;

  v_delta := v_new_effect - v_old_effect;

  if v_delta <> 0 then
    if v_old_tx.account_id is null then
      raise exception 'INVALID_ACCOUNT';
    end if;
    if v_account_currency is null then
      raise exception 'ACCOUNT_NOT_FOUND';
    end if;
    if v_new_currency <> v_account_currency then
      raise exception 'CURRENCY_MISMATCH';
    end if;
    perform public.apply_balance_change(v_old_tx.account_id, v_delta, v_account_currency);
  end if;

  update public.transactions
     set reference     = case when p_fields ? 'reference'     then trim(p_fields->>'reference') else reference end,
         type          = case when p_fields ? 'type'          then p_fields->>'type' else type end,
         direction     = case when p_fields ? 'direction'     then p_fields->>'direction' else direction end,
         amount        = case when p_fields ? 'amount'        then v_amount else amount end,
         currency      = case when p_fields ? 'currency'      then v_new_currency else currency end,
         fee           = case when p_fields ? 'fee'           then v_fee else fee end,
         status        = case when p_fields ? 'status'        then v_new_status else status end,
         description   = case when p_fields ? 'description'   then nullif(trim(p_fields->>'description'), '') else description end,
         sender        = case when p_fields ? 'sender'        then nullif(trim(p_fields->>'sender'), '') else sender end,
         recipient     = case when p_fields ? 'recipient'     then nullif(trim(p_fields->>'recipient'), '') else recipient end,
         created_at    = case when p_fields ? 'created_at'    then v_ts else created_at end,
         transfer_code = case when p_fields ? 'transfer_code' then v_transfer_code else transfer_code end,
         updated_at    = now()
   where id = p_tx_id
  returning * into v_tx;

  perform public.log_audit(p_token, 'UPDATE', 'transaction', p_tx_id::text, v_old,
    to_jsonb(v_tx) || jsonb_build_object('balance_delta', v_delta));
  return to_jsonb(v_tx);
end;
$$;

revoke all on function public.admin_update_transaction(text, uuid, jsonb) from public;
grant execute on function public.admin_update_transaction(text, uuid, jsonb) to anon, authenticated;
grant execute on function public.admin_update_transaction(text, uuid, jsonb) to service_role;

-- The quick "Update status" action must reconcile balances the same way as a
-- full transaction edit (e.g. completed -> failed returns held/settled funds).
create or replace function public.admin_update_transaction_status(
  p_token  text,
  p_tx_id  uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  return public.admin_update_transaction(
    p_token,
    p_tx_id,
    jsonb_build_object('status', p_status)
  );
end;
$$;

revoke all on function public.admin_update_transaction_status(text, uuid, text) from public;
grant execute on function public.admin_update_transaction_status(text, uuid, text) to anon, authenticated;
grant execute on function public.admin_update_transaction_status(text, uuid, text) to service_role;

-- ===========================================================================
-- 6. Admin: edit user account creation date
-- ===========================================================================
create or replace function public.admin_set_user_created_at(
  p_token      text,
  p_user_id    uuid,
  p_created_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_old     jsonb;
  v_profile public.profiles%rowtype;
begin
  if not public.admin_can(p_token, 'users.manage') then
    raise exception 'FORBIDDEN';
  end if;
  if p_created_at is null then
    raise exception 'INVALID_DATE';
  end if;
  if p_created_at > now() + interval '5 minutes' then
    raise exception 'INVALID_DATE';
  end if;
  if p_created_at < timestamp with time zone '1900-01-01 00:00:00+00' then
    raise exception 'INVALID_DATE';
  end if;

  select to_jsonb(p) into v_old from public.profiles p where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  update public.profiles
     set created_at = p_created_at,
         updated_at = now()
   where id = p_user_id
  returning * into v_profile;

  perform public.log_audit(p_token, 'UPDATE_CREATED_AT', 'user', p_user_id::text, v_old,
    jsonb_build_object('created_at', v_profile.created_at));

  return to_jsonb(v_profile);
end;
$$;

revoke all on function public.admin_set_user_created_at(text, uuid, timestamptz) from public;
grant execute on function public.admin_set_user_created_at(text, uuid, timestamptz) to anon, authenticated;
grant execute on function public.admin_set_user_created_at(text, uuid, timestamptz) to service_role;

-- ===========================================================================
-- 7. Prevent customers editing admin-managed profile columns directly
-- ===========================================================================
create or replace function public.protect_profile_admin_fields()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Security-definer admin RPCs run as their owner (postgres), and service_role
  -- bypasses this guard. Direct customer updates run as authenticated/anon.
  if current_user in ('postgres', 'service_role', 'supabase_admin') then
    return new;
  end if;

  if new.created_at is distinct from old.created_at
     or new.status is distinct from old.status
     or new.kyc_status is distinct from old.kyc_status
     or new.display_currency is distinct from old.display_currency
     or new.outgoing_transfers_enabled is distinct from old.outgoing_transfers_enabled
     or new.outgoing_transfers_disabled_reason is distinct from old.outgoing_transfers_disabled_reason
     or new.email is distinct from old.email
     or new.id is distinct from old.id then
    raise exception 'FORBIDDEN';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_profile_admin_fields on public.profiles;
create trigger trg_protect_profile_admin_fields
  before update on public.profiles
  for each row execute function public.protect_profile_admin_fields();

-- ===========================================================================
-- 8. Harden admin_send_email recipient validation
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

  if v_profile.email is null
     or trim(v_profile.email) = ''
     or trim(v_profile.email) !~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' then
    raise exception 'INVALID_EMAIL';
  end if;

  if p_subject is null or trim(p_subject) = '' then
    raise exception 'SUBJECT_REQUIRED';
  end if;
  if length(trim(p_subject)) > 200 then
    raise exception 'SUBJECT_TOO_LONG';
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
    p_user_id, trim(v_profile.email), v_profile.full_name,
    v_admin.id, v_admin.full_name,
    v_subject, v_body, p_template_id, 'pending', now()
  ) returning id into v_outbound_id;

  perform public.log_audit(p_token, 'SEND_EMAIL', 'email_outbound', v_outbound_id::text,
    null, jsonb_build_object('user_email', v_profile.email, 'subject', v_subject));

  return jsonb_build_object(
    'id', v_outbound_id,
    'user_email', trim(v_profile.email),
    'user_name', v_profile.full_name,
    'subject', v_subject,
    'status', 'pending'
  );
end;
$$;

-- Ask PostgREST to refresh cached signatures.
notify pgrst, 'reload schema';
