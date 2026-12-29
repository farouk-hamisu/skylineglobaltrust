# skylineglobaltrust — Online Banking Platform

A full-featured online banking platform built with **vanilla HTML, CSS, and JavaScript** on the frontend and **Supabase** (PostgreSQL + Auth + Row Level Security) on the backend. No frontend frameworks, no build step.

## Features

- **Public website** — marketing pages: home, about, services, cards, loans, transfers, security, contact.
- **Customer portal**
  - Dashboard with balances, spend chart, cards, loans, notifications, and pending-transfer resume
  - Transactions, cards (freeze / limits / activity)
  - Local & international transfers with a verified 3-step admin approval flow
  - Crypto withdrawals, deposits, currency swaps, loans
  - **ITP / IMF transfer security** — admin-issued, per-customer, single-use, expiring codes; transfers and withdrawals stay locked until a valid ITP unlocks them, then complete only after a valid IMF code
  - **Everyday banking** — pay bills, deposit checks (mobile cheque capture), savings goals, certificates of deposit (CDs), and mortgage applications with repayment
  - Profile (avatar upload/remove, KYC status, personal details), settings, notification center
  - Security PIN required for money movement
- **Admin portal** — separate token-based auth; full CRUD for users, accounts, transactions, transfers, deposits, cards, currencies & exchange rates, loan products & applications, notifications, admin users, audit logs, and system settings. Includes the transfer **verification workflow** (issue code, verify, approve, reject), **transaction-code management** (issue / view / revoke / regenerate ITP & IMF codes, monitor transfers awaiting IMF), and **mortgage review** (approve, reject, disburse).
- **Financial integrity** — all money movement (transfers, swaps, loan repayments, deposit approval, transaction creation/reversal) runs atomically inside PL/pgSQL functions; the frontend never updates balances directly.
- **Audit trail** — every admin action is recorded in `audit_logs`.

## Structure

```
├── *.html                     Customer portal + public pages (incl. pay-bills, deposit-checks,
│                              snapshots, savings, cds, mortgage)
├── admin/                     Admin portal (login, users, customer, accounts,
│                              transactions, transfers, verifications, deposits,
│                              cards, currencies, loans, mortgages, codes,
│                              notifications, audit-logs, settings)
├── js/                        Shared config, Supabase client, auth, UI helpers,
│                              txn-security (ITP/IMF flow), per-page modules
│                              (dashboard, transfers, savings, cds, mortgage, ...)
├── js/admin/                  Admin portal modules
├── css/                       Design system + all component styles
├── assets/logos/              Logo + favicon
└── supabase/
    ├── migrations/            001–034 (schema, RLS, functions, triggers, verification,
    │                              admin grant, portal password sync, transaction editing,
    │                              per-user display currency, signup/login auth fix,
    │                              unified transfers, user currency management, contact
    │                              messages, ITP/IMF transaction codes, dashboard features)
    │   │                          030_remove_otp_purchase.sql — removes the paid OTP/Bitcoin purchase flow (requires manual DB approval; run on existing DBs)
    │   │                          031_remove_fabricated_transactions.sql — archives/removes fabricated demo transaction history (requires manual DB approval; run on existing DBs)
    │   │                          032_contact_messages.sql — adds the working public contact form table + RLS
    │   │                          033_transaction_codes_itp_imf.sql — ITP/IMF code system + transfer/withdrawal integration (requires manual DB approval)
    │   │                          034_dashboard_features.sql — bills, cheque deposits, snapshots, savings, CDs, mortgages (requires manual DB approval)
    │   └── seed.sql               Demo data (development only)
    │   └── supabase/demo/             Fabricated demo seeds (020, 029) — NOT part of the production migration path
```

## Setup

1. Create a Supabase project at https://supabase.com.
2. Set your connection values in `js/config.js`:

```js
const APP_CONFIG = {
  supabaseUrl: 'https://YOUR-PROJECT.supabase.co',
  supabaseAnonKey: 'YOUR-ANON-KEY'
};
```

> Never expose the service-role key client-side. Only the anon key is used; RLS and SECURITY DEFINER functions enforce permissions.

3. Run the migrations in `supabase/migrations/` in order (SQL editor or `supabase db push`). They create the schema, RLS policies, triggers, and stored functions.

   **Note:** `010_bootstrap.sql` is non-idempotent — run it once on a fresh database only.

4. Run `supabase/seed.sql` to load demo data (currencies, accounts, transactions, demo users).

## Demo credentials

| Role | Email | Password |
|------|-------|----------|
| Customer | `demo@skylineglobaltrust.top` | `Demo@1234` |
| Admin | `admin@skylineglobaltrust.top` | `Admin@123` |

The seed creates a demo customer with checking/savings/EUR accounts, transactions, cards, deposits, swaps, loans, and notifications.

## Architecture notes

- **Auth** — customers use Supabase Auth (`js/auth.js`). Admin staff use a separate `admin_users` table with a server-issued session token; all admin data access happens through `SECURITY DEFINER` RPCs (`admin_*`) that validate the token, and RLS denies direct access to admin tables.
- **Transfers** — international and crypto transfers are created as `awaiting_admin_verification`, then move through an admin-issued verification code flow (`customer_transfer_verification_status`, `customer_verify_transfer`) before execution. Pending transfers can be resumed from the dashboard.
- **ITP / IMF security** — every transfer and withdrawal requires an admin-issued **ITP** (Internal Transfer Preliminary Code) to unlock, and an **IMF** (International Money Financial Code) to complete. `customer_unlock_with_itp` opens a 15-minute validated window; the create RPCs consume it, debit the funds, and hold the transfer as `awaiting_imf_verification`; `customer_verify_imf` finalises the transfer and credits any internal recipient. Codes are hashed at rest, single-use by default, attempt-limited, expiring, and revocable. Admins manage them under **Codes** and monitor held transfers there and from the dashboard. The shared client flow lives in `js/txn-security.js`.
- **Everyday banking** — bill payments (`bill_payments`), mobile cheque deposits (`deposits` with `method='cheque'`, reviewed by admins), savings goals (`savings_goals`), certificates of deposit (`cd_accounts`, fixed APY schedule, early redemption at half interest), and mortgages (`mortgages`, admin approve → disburse → customer repayments). All are PIN-protected and recorded atomically.
- **Currencies** — supported currencies live in `currencies`; conversion rates and swap fees in `exchange_rates`, managed from the admin portal.
- **Avatars** — profile pictures are stored in the `avatars` bucket; a centralized `UI.avatar()` helper renders the image (with cache-busting) or falls back to initials everywhere.

## Running locally

Serve the folder over HTTP and open the site:

```bash
python3 -m http.server 8000
```

Then visit `http://localhost:8000`. App shell pages require an authenticated Supabase session; the admin portal is at `/admin/login.html`.

## Security & Deployment

- **Static deployment** — no build step/`package.json`; deploy the folder as-is to Vercel.
- **`vercel.json`** — security headers: HSTS, `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, strict Referrer/Permissions-Policy, and a Content-Security-Policy that allows scripts only from `self` and the SRI-pinned Supabase CDN.
- **SRI / pinned deps** — every page loads `@supabase/supabase-js@2.46.1` from jsDelivr with a SHA-384 integrity hash (`crossorigin="anonymous"`).
- **`robots.txt`** / **`.well-known/security.txt`** — crawler rules and a security contact.
- **Contact form** — submits to `public.contact_messages` (insert-only for anon/authenticated; staff read via service role). Migration `032_contact_messages.sql` must be applied for it to work.
- **Email delivery** — Supabase Auth sends through Resend SMTP (`smtp.resend.com:465`, user `resend`, sender `skylineglobaltrust <support@skylineglobaltrust.top>`). Branded auth/security templates and SMTP settings can be re-applied with `SUPABASE_ACCESS_TOKEN=... RESEND_API_KEY=... python3 supabase/configure_auth_email.py`. The admin email API (`/api/send-email`) requires `SUPABASE_SERVICE_ROLE_KEY`, `RESEND_API_KEY`, and `RESEND_FROM_EMAIL` in Vercel.

## Manual DB approval / external verification

The following migrations modify data on **existing** databases and require manual review/approval before running:

- `030_remove_otp_purchase.sql` — archives then drops `otp_purchases`, removes OTP/MoonPay settings (including the historical Bitcoin wallet address), drops `withdrawals.otp_source`, and redefines transfer/withdrawal RPCs to PIN + admin-code verification only. Existing confirmed OTP codes stop working immediately.
- `031_remove_fabricated_transactions.sql` — archives then deletes fabricated seed history (prefixes NTB-MK/NTB-ME/MTR-MK/MTR-ME on the two demo accounts) and reverses the exact net balance effect, floored at zero. Idempotent and atomic.
- `032_contact_messages.sql` — additive only (new table + RLS); safe to run on any environment.
- `033_transaction_codes_itp_imf.sql` — introduces the ITP/IMF transaction-code system (hashed, single-use, expiring, revocable codes) and redefines every money-movement RPC so transfers/withdrawals are created in `awaiting_imf_verification` with funds held, then finalised only after a valid IMF code. Existing transfers are unaffected; new transfers require an admin-issued ITP then IMF. Additive schema plus function replacements; run on existing DBs after review.
- `034_dashboard_features.sql` — adds bill payments, mobile cheque deposits, snapshots, savings goals, certificates of deposit, and mortgages (tables, RLS, customer RPCs, admin mortgage review, notification-type extension, default mortgage rate). Additive only; safe to run on any environment.

**Disclosure:** skylineglobaltrust is a financial technology platform, not a chartered bank. Deposits are not FDIC- or NCUA-insured. Regulatory/insurance claims have been removed from the UI.

