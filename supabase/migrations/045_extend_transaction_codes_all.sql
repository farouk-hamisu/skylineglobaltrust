-- skylineglobaltrust — Migration 045
-- Allow the admin verification-code system to issue every transfer /
-- transaction code in the catalog, not just ITP and IMF.
--
-- Existing ITP/IMF transfer-security behaviour is unchanged. Additional
-- catalog codes (AAF, ACF, ASF, PAF, PCF, COT, CTO) can now be generated,
-- issued, listed, revoked and regenerated through the admin Codes page.

-- ===========================================================================
-- 1. Broaden code_type vocabulary to the full transfer-code catalog
-- ===========================================================================
alter table public.transaction_codes drop constraint if exists transaction_codes_code_type_check;
alter table public.transaction_codes
  add constraint transaction_codes_code_type_check
  check (code_type in (
    'aaf', 'acf', 'asf', 'paf', 'pcf', 'cot', 'imf', 'itp', 'cto'
  ));

-- ===========================================================================
-- 2. Admin: issue any active catalog code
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
  v_type text;
  v_code_name text;
  v_code_description text;
begin
  if not public.admin_can(p_token, 'verifications.manage') then
    raise exception 'FORBIDDEN';
  end if;

  v_type := lower(trim(coalesce(p_code_type, '')));
  select tc.name, tc.description
    into v_code_name, v_code_description
    from public.transfer_codes tc
   where upper(tc.code) = upper(v_type)
     and tc.is_active;
  if not found then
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
  where user_id = p_user_id and code_type = v_type and status = 'active';

  v_code := public.generate_verification_code();
  v_hash := public.hash_verification_code(v_code);
  v_prefix := '••••-' || right(v_code, 4);
  v_expires := now() + (v_ttl * interval '1 minute');

  insert into public.transaction_codes (
    user_id, code_type, code_hash, code_prefix, expires_at, max_attempts, attempts, max_uses, uses, status, created_by
  ) values (
    p_user_id, v_type, v_hash, v_prefix, v_expires, v_max, 0, p_max_uses, 0, 'active', v_admin.id
  ) returning id into v_id;

  insert into public.transaction_code_logs (code_id, user_id, code_type, event, details)
  values (v_id, p_user_id, v_type, 'issued',
          jsonb_build_object('ttl_minutes', v_ttl, 'max_attempts', v_max, 'max_uses', p_max_uses, 'prefix', v_prefix));

  perform public.log_audit(p_token, 'ISSUE_' || upper(v_type) || '_CODE', 'transaction_code', v_id::text, null,
    jsonb_build_object('user_email', v_email, 'code_prefix', v_prefix, 'code_type', v_type, 'expires_at', v_expires));

  return jsonb_build_object(
    'id', v_id, 'code', v_code, 'code_prefix', v_prefix, 'code_type', v_type,
    'code_name', v_code_name, 'code_description', v_code_description,
    'expires_at', v_expires, 'user_email', v_email
  );
end;
$$;

-- ===========================================================================
-- 3. Admin: list codes for all types, with catalog labels
-- ===========================================================================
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
  v_type text;
begin
  if not public.admin_can(p_token, 'verifications.view') then
    raise exception 'FORBIDDEN';
  end if;

  v_type := nullif(lower(trim(coalesce(p_code_type, ''))), '');

  select coalesce(jsonb_agg(to_jsonb(c) order by c.created_at desc), '[]') into v_rows
  from (
    select tc.id, tc.user_id, tc.code_type, tc.code_prefix, tc.status, tc.attempts, tc.max_attempts,
           tc.uses, tc.max_uses, tc.expires_at, tc.validated_at, tc.validation_expires_at,
           tc.used_at, tc.created_at, p.full_name as user_name, p.email as user_email,
           au.email as created_by_email,
           tcode.name as code_name, tcode.description as code_description,
           (tc.expires_at <= now() and tc.status = 'active') as is_expired
    from public.transaction_codes tc
    join public.profiles p on p.id = tc.user_id
    left join public.admin_users au on au.id = tc.created_by
    left join public.transfer_codes tcode on upper(tcode.code) = upper(tc.code_type)
    where (v_type is null or lower(tc.code_type) = v_type)
      and (p_status is null or
           (p_status = 'expired' and (tc.status = 'expired' or (tc.status = 'active' and tc.expires_at <= now())))
           or (p_status <> 'expired' and tc.status = p_status))
      and (coalesce(p_search, '') = ''
           or p.email ilike '%' || p_search || '%'
           or p.full_name ilike '%' || p_search || '%'
           or tc.code_prefix ilike '%' || p_search || '%'
           or tc.code_type ilike '%' || p_search || '%'
           or coalesce(tcode.name, '') ilike '%' || p_search || '%')
  ) c;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

-- ===========================================================================
-- 4. Allow the Codes page to load the catalog with verification permissions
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
          or public.admin_can(p_token, 'transactions.manage')
          or public.admin_can(p_token, 'verifications.view')
          or public.admin_can(p_token, 'verifications.manage')) then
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

-- Grants (replacements keep the existing signature/permissions).
revoke all on function public.admin_issue_transaction_code(text, uuid, text, int, int, int) from public;
grant execute on function public.admin_issue_transaction_code(text, uuid, text, int, int, int) to anon, authenticated, service_role;

revoke all on function public.admin_list_transaction_codes(text, text, text, text) from public;
grant execute on function public.admin_list_transaction_codes(text, text, text, text) to anon, authenticated, service_role;

revoke all on function public.admin_list_transfer_codes(text) from public;
grant execute on function public.admin_list_transfer_codes(text) to anon, authenticated, service_role;

notify pgrst, 'reload schema';
