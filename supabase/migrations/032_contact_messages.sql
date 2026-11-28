-- MeridianTrustRegion - Migration 032
-- Adds a real, working contact form backend and aligns the stored bank name.
--
--   * public.contact_messages stores messages submitted from contact.html.
--   * RLS: anyone (anon/authenticated) may INSERT a message, but only staff
--     (service role / admin) can read them. This makes the public form work
--     without exposing submitted messages to other visitors.
--   * Basic server-side validation is enforced by CHECK constraints and a
--     trigger that trims/normalises input.
--   * Updates the system_settings 'bank_name' to the new brand.
--
-- Idempotent: safe to re-run.

-- ===========================================================================
-- 1. contact_messages
-- ===========================================================================
create table if not exists public.contact_messages (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 120),
  email       text not null check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$'),
  subject     text check (subject is null or char_length(subject) <= 200),
  message     text not null check (char_length(message) between 1 and 5000),
  status      text not null default 'new' check (status in ('new', 'in_progress', 'resolved')),
  ip_hash     text,
  created_at  timestamptz not null default now()
);

create index if not exists contact_messages_created_at_idx
  on public.contact_messages (created_at desc);
create index if not exists contact_messages_status_idx
  on public.contact_messages (status);

alter table public.contact_messages enable row level security;

-- Public can submit a message...
drop policy if exists "contact_messages_public_insert" on public.contact_messages;
create policy "contact_messages_public_insert"
  on public.contact_messages
  for insert
  to anon, authenticated
  with check (
    status = 'new'
    and char_length(name) between 1 and 120
    and char_length(message) between 1 and 5000
  );

-- ...but cannot read, update, or delete messages (staff use the service role).
drop policy if exists "contact_messages_no_public_select" on public.contact_messages;
create policy "contact_messages_no_public_select"
  on public.contact_messages
  for select
  to anon, authenticated
  using (false);

-- ===========================================================================
-- 2. Trim/normalise input before insert
-- ===========================================================================
create or replace function public.contact_messages_normalise()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.name    := trim(coalesce(new.name, ''));
  new.email   := lower(trim(coalesce(new.email, '')));
  new.subject := nullif(trim(coalesce(new.subject, '')), '');
  new.message := trim(coalesce(new.message, ''));
  if new.name = '' or new.message = '' or new.email = '' then
    raise exception 'INVALID_CONTACT_MESSAGE';
  end if;
  return new;
end;
$$;

drop trigger if exists contact_messages_normalise_trg on public.contact_messages;
create trigger contact_messages_normalise_trg
  before insert on public.contact_messages
  for each row execute function public.contact_messages_normalise();

grant insert on public.contact_messages to anon, authenticated;
revoke select, update, delete on public.contact_messages from anon, authenticated;

-- ===========================================================================
-- 3. Align stored bank name with the rebrand
-- ===========================================================================
insert into public.system_settings (key, value)
values ('bank_name', '"MeridianTrustRegion"'::jsonb)
on conflict (key) do update set value = excluded.value;