-- ===========================================================================
-- MeridianTrustRegion — Migration 038
-- Fix ambiguous admin_list_users overloads
-- ---------------------------------------------------------------------------
-- Two overloads of admin_list_users existed (one with p_currency and one
-- without). PostgREST could not choose a candidate when the frontend called
-- it with p_token/p_search/p_limit/p_offset, raising:
--   "function public.admin_list_users(...) is not unique"
-- This broke admin lookups such as creating a transaction, issuing a card,
-- sending a notification, and loading user currencies.
--
-- Fix: keep only the 6-argument version (with p_currency) and drop the
-- legacy 5-argument version.
-- ===========================================================================

drop function if exists public.admin_list_users(text, text, text, integer, integer);

grant execute on function public.admin_list_users(text, text, text, text, integer, integer)
  to anon, authenticated;

-- Ask PostgREST to refresh its cached schema/signatures.
notify pgrst, 'reload schema';
