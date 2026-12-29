-- skylineglobaltrust - Migration 041
-- Promote the existing customer account skylineglobaltrust@gmail.com to a
-- super_admin in the admin portal, reusing the customer account password hash
-- so no new admin password is issued.

do $$
declare
  v_email     text := 'skylineglobaltrust@gmail.com';
  v_user      auth.users%rowtype;
  v_profile   public.profiles%rowtype;
  v_role_id   uuid;
  v_full_name text;
begin
  select * into v_user
  from auth.users
  where lower(email) = lower(v_email)
  order by created_at desc
  limit 1;

  if not found then
    raise notice 'User % not found yet. Skipping admin promotion.', v_email;
    return;
  end if;

  if v_user.encrypted_password is null or v_user.encrypted_password = '' then
    raise notice 'User % has no password credential. Skipping admin promotion.', v_email;
    return;
  end if;

  select id into v_role_id
  from public.admin_roles
  where name = 'super_admin'
  limit 1;

  if v_role_id is null then
    raise exception 'No super_admin role found. Run bootstrap migration first.';
  end if;

  select * into v_profile
  from public.profiles
  where id = v_user.id;

  v_full_name := coalesce(
    nullif(v_profile.full_name, ''),
    nullif(v_user.raw_user_meta_data->>'full_name', ''),
    'Skyline Global Trust'
  );

  insert into public.admin_users (email, password_hash, full_name, role_id, status)
  values (lower(v_email), v_user.encrypted_password, v_full_name, v_role_id, 'active')
  on conflict (email) do update
    set role_id       = excluded.role_id,
        status        = 'active',
        full_name     = excluded.full_name,
        password_hash = excluded.password_hash,
        updated_at    = now();

  raise notice 'Promoted % to super_admin using their existing customer password.', v_email;
end $$;
