-- MeridianTrustRegion - Migration 037
-- Remove auto-email-confirm trigger (migration 022 workaround)
--
-- Migration 022 added an after-insert trigger that automatically confirmed
-- every new user's email to work around Supabase's unreliable built-in email
-- delivery. Now that custom SMTP (Resend) is configured, new users MUST
-- verify their email before they can sign in.
--
-- The login page already shows an "Email not confirmed" notice with a
-- resend button, and the register page shows a "Confirm your email" step
-- after signup. Removing the trigger restores the proper verification flow.
-- ===========================================================================

-- Drop the trigger (idempotent)
drop trigger if exists on_auth_user_created_confirm on auth.users;

-- Drop the trigger function (idempotent)
drop function if exists public.mark_auth_email_confirmed();
