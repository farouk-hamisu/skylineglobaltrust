-- ===========================================================================
-- skylineglobaltrust — Make a customer an admin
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
  where lower(email) = lower('skylineglobaltrust@gmail.com');

  if not found then
    raise notice 'User with email skylineglobaltrust@gmail.com not found yet. Skipping admin promotion.';
    return;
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
    lower('skylineglobaltrust@gmail.com'),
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
