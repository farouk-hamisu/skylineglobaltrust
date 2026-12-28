-- skylineglobaltrust - Migration 040
-- Ensure API roles have the expected table/sequence/function privileges and
-- that service-only tables are protected by RLS.

-- Service-only tables: enable RLS with no policies so anon/authenticated
-- clients cannot read or modify them directly. service_role bypasses RLS.
alter table public.email_templates enable row level security;
alter table public.email_outbound enable row level security;
alter table public.otp_purchases_archive enable row level security;

-- Schema + table grants (RLS policies still enforce row-level access).
grant usage on schema public to anon, authenticated, service_role;

grant select, insert, update, delete on all tables in schema public to anon, authenticated;
grant all privileges on all tables in schema public to service_role;

grant usage, select on all sequences in schema public to anon, authenticated, service_role;

-- Server-side functions may be needed with the service_role key (email API).
grant execute on all functions in schema public to service_role;

-- Keep privileges consistent for objects created by future migrations.
alter default privileges in schema public
  grant select, insert, update, delete on tables to anon, authenticated, service_role;
alter default privileges in schema public
  grant all privileges on tables to service_role;
alter default privileges in schema public
  grant usage, select on sequences to anon, authenticated, service_role;
alter default privileges in schema public
  grant execute on functions to service_role;
