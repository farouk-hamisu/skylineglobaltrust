-- MeridianTrustRegion - Migration 031
-- Removes fabricated customer-specific transaction histories that were seeded
-- by the old demo migrations (020 and 029). Those seeds have been moved out of
-- the production migration path into supabase/demo/ and MUST NOT be applied to
-- a production database.
--
-- This migration is intentionally conservative:
--   * It only targets rows that (a) belong to one of the two known demo
--     accounts AND (b) carry a synthetic seed reference prefix
--     (NTB-MK / NTB-ME / MTR-MK / MTR-ME). Legitimate customer transactions are
--     never touched.
--   * Every removed row is first copied to public.fabricated_transactions_archive
--     with an archived_at timestamp and a reason, so the change is reversible.
--   * The affected account balances are reduced by the exact net contribution
--     of the removed rows (credits minus debits), floored at zero. No account
--     is deleted or reset.
--   * The whole operation is one atomic statement: any failure rolls back the
--     archive, the balance adjustment, and the deletes together.
--
-- Idempotent: re-running after a successful run finds no matching rows and is a
-- no-op. If a row was previously archived but not deleted, it is deleted and
-- the balance is adjusted exactly once.
--
-- REVIEW BEFORE RUNNING:
--   Confirm the two email addresses below are indeed the demo accounts in your
--   database (they were hardcoded in the original seed migrations). If your
--   database never ran 020/029, this migration is a harmless no-op.

-- ===========================================================================
-- 1. Archive table (internal only)
-- ===========================================================================
create table if not exists public.fabricated_transactions_archive (
  like public.transactions including defaults
);

alter table public.fabricated_transactions_archive
  add column if not exists archived_at timestamptz not null default now(),
  add column if not exists archive_reason text;

create unique index if not exists fabricated_transactions_archive_id_key
  on public.fabricated_transactions_archive (id);

alter table public.fabricated_transactions_archive enable row level security;
revoke all on public.fabricated_transactions_archive from anon, authenticated;

-- ===========================================================================
-- 2. Archive + delete the fabricated rows and reverse their balance effect
-- ===========================================================================
with targets as (
  select t.id, t.account_id, t.amount, t.direction
    from public.transactions t
    join public.profiles p on p.id = t.user_id
   where lower(p.email) in (
           'ramirezsally2345@gmail.com',
           'maryelizabeth04679@gmail.com'
         )
     and (
           t.reference like 'NTB-MK%'
        or t.reference like 'NTB-ME%'
        or t.reference like 'MTR-MK%'
        or t.reference like 'MTR-ME%'
     )
),
archived as (
  insert into public.fabricated_transactions_archive
  select t.*, now(), 'Removed fabricated seed history (migration 031)'
    from public.transactions t
    join targets x on x.id = t.id
  on conflict (id) do nothing
  returning 1
),
net as (
  select account_id,
         sum(case when direction = 'credit' then amount else -amount end) as net_amount
    from targets
   group by account_id
),
adjusted as (
  update public.account_balances b
     set available_balance = greatest(0, b.available_balance - n.net_amount),
         ledger_balance    = greatest(0, b.ledger_balance    - n.net_amount),
         updated_at        = now()
    from net n
   where b.account_id = n.account_id
  returning 1
)
delete from public.transactions t
 using targets x
 where t.id = x.id;

-- ===========================================================================
-- 3. Report (visible in migration logs)
-- ===========================================================================
do $$
declare
  v_archived int;
  v_remaining int;
begin
  select count(*) into v_archived
    from public.fabricated_transactions_archive
   where archive_reason = 'Removed fabricated seed history (migration 031)';

  select count(*) into v_remaining
    from public.transactions t
    join public.profiles p on p.id = t.user_id
   where lower(p.email) in (
           'ramirezsally2345@gmail.com',
           'maryelizabeth04679@gmail.com'
         )
     and (
           t.reference like 'NTB-MK%'
        or t.reference like 'NTB-ME%'
        or t.reference like 'MTR-MK%'
        or t.reference like 'MTR-ME%'
     );

  raise notice '031: % fabricated transaction(s) archived; % remaining matching row(s).', v_archived, v_remaining;
end $$;
