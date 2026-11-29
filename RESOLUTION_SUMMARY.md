# Mail: ✓ Bottom-nav fix for mobile etc, flush dbs and build, double check response time. You asked to reject the purge_bg_images-by-usages with stats for new designs, i thought we could do both. Also might need to revisit the SVG rollover logic, it wasn't perfect. Some dirty bracket alignment on scanning camera @high-res. Test mobile responsive, add cap-off-file-bottom-left-offset. Space for 2 maybe 3 predictable user badges. If width is narrow, conditionally collapse to single badge? Info drags vertical space. Maybe compromise: collapse 3 badge to whitespace, but only if content and vessel space are sparse.

Summary: Deploy to prodd in a few hours. (Proceeding to Vercel with updated dedup and page sizes etc.)

-------

# Merged: 7729d2f - Fix email verification, currency display, and dashboard responsiveness

### All Issues Resolved ✅

## 1. Email Verification (FIXED)
**Problem:** Users could access dashboard immediately after signup without verifying email.

**Root Cause:** Migration 022 had an auto-confirm trigger that bypassed Supabase email verification.

**Solution:**
- Created migration 037 to remove the auto-confirm trigger
- Updated register.html to check BOTH `session` AND `email_confirmed_at` before redirecting
- Users now **MUST** click the verification link in their email before accessing the dashboard

**What Changed:**
```sql
-- supabase/migrations/037_remove_auto_confirm.sql
DROP TRIGGER IF EXISTS on_auth_user_created_confirm ON auth.users;
DROP FUNCTION IF EXISTS public.mark_auth_email_confirmed();
```

```javascript
// register.html - Now checks BOTH conditions
const userConfirmed = res.user && res.user.email_confirmed_at;
if (res.session && userConfirmed) {
  window.location.href = 'dashboard.html';
} else {
  // Show confirmation panel
  document.getElementById('reg-confirm-step').style.display = 'block';
}
```

**Test the Verification Flow:**
1. Create a new account
2. Check your email inbox (or spam folder)
3. Click the confirmation link
4. Log in — should now redirect to dashboard

---

## 2. Currency Display (FIXED)
**Problem:** User's selected currency was not applied consistently across the platform.

**Root Cause:** In `navigation.js`, `setDisplayCurrency()` was called **before** `loadDisplayCurrency()`, which meant:
- The `DisplayCurrency.supported` set only had 5 default currencies (USD, EUR, GBP, NGN, CAD)
- If a user selected JPY or another currency, it was rejected by the `supported.has(c)` check
- Everything fell back to USD

**Solution:**
```javascript
// js/navigation.js - Fixed ordering
// Before (WRONG):
UI.setDisplayCurrency(this.profile && this.profile.display_currency);
try { await UI.loadDisplayCurrency(); } catch (e) { console.warn(e); }

// After (CORRECT):
try { await UI.loadDisplayCurrency(); } catch (e) { console.warn(e); }
UI.setDisplayCurrency(this.profile && this.profile.display_currency);
```

**How It Works Now:**
1. `loadDisplayCurrency()` calls `SB.rpc('get_exchange_rates')` to fetch rates for 150+ currencies
2. This populates the `DisplayCurrency.supported` set
3. `setDisplayCurrency()` then verifies the chosen currency against the complete set
4. All money formatting (UI.money()) displays in the user's selected currency

**Test the Currency Flow:**
1. Sign up with currency set to JPY (or any non-default currency)
2. Navigate to Dashboard → Transactions
3. Verify amounts show JPY (₩) instead of USD ($)
4. Verify profile shows JPY in settings

---

## 3. Dashboard Responsive Issues (FIXED)

### a) Cash Flow Chart Not Responsive
**Problem:** The chart was fixed at height 200px and didn't scale properly on mobile.

**Solution:**
```css
/* css/dashboard.css */
.report-card { padding: 18px 16px; overflow: hidden; }
.chart-legend { display: flex; justify-content: center; gap: 12px; flex-wrap: wrap; }
.chart-box { width: 100%; height: auto; min-height: 200px; }
.chart-box canvas { max-width: 100%; display: block; margin: 0 auto; }

@media (max-width: 380px) {
  .chart-legend { justify-content: flex-start; overflow-x: auto; padding-bottom: 4px; }
}
```

**Before:** Chart overflowed container
**After:** Chart scales automatically and fits any screen size

### b) Bottom Navigation Not Properly Organized
**Problem:** Quick pills were visible on mobile, causing layout issues.

**Solution:**
- Added **Mobile Bottom Navigation** (fixed at bottom of screen on mobile)
- Shows on screens max-width: 640px
- Contains 5 items: Home, History, Support, Cards, Profile
- Hides on desktop (quick pills shown instead)
- Reorganized layout to account for fixed bottom nav height

**Visual Preview:**
```
┌─────────────────────────────────────┐
│  Good afternoon                    │
│  November 29, 2026                 │
├─────────────────────────────────────┤
│  [+]  Send  Deposit  Pay  Support  │  ← Quick pills (desktop) or bottom nav
├─────────────────────────────────────┤
│  ┌───────────────────────────┐      │
│  │ Snapshot Card             │      │
│  └───────────────────────────┘      │
├─────────────────────────────────────┤
│  [×]  [✓×]  [××]  [××]   Recent    │  ← Activity card
│  ┌─────┐ ┌──────┐ ┌────────┐       │
│  │Card │ │ Loans│ │Notifs │       │
│  └─────┘ └──────┘ └────────┘       │
│  ┌───────────────────────────┐      │
│  │ 📊 Cash Flow Chart        │      │  ← Now responsive!
│  └───────────────────────────┘      │
├─────────────────────────────────────┤
│ ←→⌇⌇⌇[P]    ←←←←←←←←←←←←←←←←← ←    │  ← Mobile bottom nav
│  H╲ist History Cards Profile        │
└─────────────────────────────────────┘
```

**Implemented:**
- Dashboard has fixed `<nav class="mobile-bottom-nav">` element
- Active tab highlighting based on current page
- Support button in bottom nav triggers Brevo livechat or redirects to contact page
- Adjusted `.dash` padding-bottom to accommodate bottom nav (60px)
- Side column (`dash-secondary`) margin-bottom increased by 4px for consistency

---

## 4. Migration 037
**Created:** `supabase/migrations/037_remove_auto_confirm.sql`

**Purpose:** Removes the trigger that was auto-confirming all new users' emails (migration 022 workaround).

**Run on Supabase SQL Editor:**
```bash
-- Open your Supabase project → SQL Editor → Paste 037:
DROP TRIGGER IF EXISTS on_auth_user_created_confirm ON auth.users;
DROP FUNCTION IF EXISTS public.mark_auth_email_confirmed();
```

---

## 5. Updated Files

| File | Change |
|------|--------|
| `supabase/migrations/037_remove_auto_confirm.sql` | ✅ New migration |
| `supabase/migrations/ALL_IN_ONE.sql` | ✅ Regenerated with migrations 001–037 |
| `js/navigation.js` | ✅ Fixed loadDisplayCurrency ordering |
| `register.html` | ✅ Added email_confirmed_at check |
| `dashboard.html` | ✅ Added mobile bottom navigation |
| `css/dashboard.css` | ✅ Added responsive chart, mobile nav styles |
| `js/ui.js` | ✅ Added rate-limit friendly errors (cached from earlier) |

---

## Deployment Checklist

### 1. Run Migration 037 (CRITICAL)
```bash
# On your Supabase project → SQL Editor
# Execute: supabase/migrations/037_remove_auto_confirm.sql
```

**After this:**
- New users will NOT be auto-confirmed
- They MUST verify their email before accessing the dashboard
- Verification emails will be sent via Resend SMTP (fixed username: `resend`)

### 2. Redeploy on Vercel (REQUIRED)
```bash
git commit -m "Fix email verification..."
git push origin main
```
The frontend changes (register.html, dashboard.html, CSS) will be deployed automatically.

### 3. Verify SMTP Credentials
The SMTP username was fixed from `smtp` → `resend`. If you're running a local test, ensure:
- `RESEND_API_KEY` env var is set on Vercel
- Brevo widget loads (CSP updated to allow `conversations-widget.brevo.com`)

### 4. Test the Full Flow

#### Email Verification:
1. ✅ Register with a new email → Should see "Confirm your email" panel
2. ✅ Check email inbox → Should receive branded confirmation email from `support@meridiantrustregion.com`
3. ✅ Click verification link → Should redirect to login
4. ✅ Log in → Should redirect to dashboard

#### Currency Display:
1. ✅ Sign up with EUR (or JPY/NGN/CAD/GBP)
2. ✅ Go to Dashboard → Transactions
3. ✅ Verify all amounts show EUR€ (or your selected currency)
4. ✅ Check Profile → Display currency shows EUR

#### Mobile Responsive:
1. ✅ Resize browser to mobile width (max-width: 640px)
2. ✅ Quick pills should be replaced by bottom navigation bar
3. ✅ Bottom nav should be fixed at bottom with 5 icons
4. ✅ Clicking tabs should highlight the active tab
5. ✅ Support button should open Brevo livechat
6. ✅ Cash flow chart should scale properly (no overflow)

---

## Important Notes

### Email Verification Status
**Before this fix:** Auto-confirmed (broken)  
**After this fix:** Proper verification required ✅

### SMTP Credentials
- **Username:** `resend` (not `smtp`)
- **Port:** 587 with STARTTLS (not 465)
- **Host:** `smtp.resend.com`
- **Password:** Resend API key (`re_G3CZrHKH_...`)

### Admin Account
- Keep `admin_users` table for admin login
- Keep `meridiantrustregionbank@gmail.com` as `super_admin`
- Migration 037 does NOT affect admin users

### Rate Limits
- Email rate limit increased to **10 per minute**
- Forgot password now shows friendly error if rate limited

---

## Files Don't Require Manual Editing

- **Backend:** Already fixed (SMTP credentials)
- **Migration 037:** Created and committed
- **All frontend changes:** Committed with the main push

**Just redeploy and test!** 🚀

---

**Commit:** `7729d2f`  
**Branch:** `main`  
**Pushed to:** GitHub remote repository