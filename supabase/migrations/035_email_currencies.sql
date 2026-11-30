-- MeridianTrustRegion - Migration 035
-- Email management system + expanded currencies + signup currency selection
--
--  1. email_templates     — pre-designed, professionally branded email templates
--  2. email_outbound       — outbound email log (history/delivery tracking)
--  3. Admin RPCs for email management
--  4. Seed 50+ world currencies (ISO 4217) for the signup selector
--  5. Update handle_new_user/handle_new_profile to support display_currency
--  6. Grant permissions
-- ===========================================================================

-- ===========================================================================
-- 1. Email Templates
-- ===========================================================================
create table if not exists public.email_templates (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  category    text not null default 'general'
              check (category in ('general','welcome','transaction','security','announcement','account','notification')),
  subject     text not null,
  heading     text not null,
  body_html   text not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Add unique constraint on name so on conflict (name) works
-- Using do nothing / if not exists approach so it's idempotent
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.email_templates'::regclass
    and conname = 'email_templates_name_key'
  ) then
    alter table public.email_templates add constraint email_templates_name_key unique (name);
  end if;
end;
$$;

-- ===========================================================================
-- 2. Email Outbound (history / log)
-- ===========================================================================
create table if not exists public.email_outbound (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid references public.profiles (id) on delete set null,
  user_email    text not null,
  user_name     text,
  admin_id      uuid references public.admin_users (id) on delete set null,
  admin_name    text,
  subject       text not null,
  body_html     text not null,
  template_id   uuid references public.email_templates (id) on delete set null,
  status        text not null default 'pending'
                check (status in ('pending','sent','delivered','failed','bounced')),
  error_message text,
  message_id    text,
  sent_at       timestamptz,
  created_at    timestamptz not null default now()
);

create index if not exists idx_email_outbound_user on public.email_outbound (user_id);
create index if not exists idx_email_outbound_created on public.email_outbound (created_at desc);
create index if not exists idx_email_outbound_status on public.email_outbound (status);

-- ===========================================================================
-- 3. Seed email templates (professionally designed, responsive, branded)
-- ===========================================================================
insert into public.email_templates (name, category, subject, heading, body_html) values

('Welcome to MeridianTrustRegion', 'welcome',
 'Welcome to MeridianTrustRegion, {{name}}',
 'Welcome to MeridianTrustRegion',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:22px;font-weight:700}.header p{color:#a8b9d6;margin:0;font-size:14px}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>Welcome to MeridianTrustRegion</h1><p>Your account is ready</p></div><div class="body"><p>Dear {{name}},</p><p>Welcome to <strong>MeridianTrustRegion</strong>. Your account has been successfully created and is ready to use.</p><p>You now have access to:</p><ul><li>Multi-currency checking and savings accounts</li><li>Secure local and international transfers</li><li>Virtual and physical debit cards</li><li>Certificates of deposit and savings goals</li><li>Mortgage services and loan products</li></ul><p>To get started, log in to your dashboard and explore the full range of banking services available to you.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Account Notification', 'account',
 'Important Account Notification — MeridianTrustRegion',
 'Account Notification',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.body .highlight{background:#f0f4ff;padding:16px;border-radius:10px;border-left:4px solid #1a5cff}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><div class="highlight">{{message}}</div><p>If you have any questions, please contact our support team. We are here to help 24/7.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Transaction Alert', 'transaction',
 'Transaction Alert — MeridianTrustRegion',
 'Transaction Alert',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.amount{font-size:26px;font-weight:700;color:#1a5cff;text-align:center;padding:16px;background:#f0f4ff;border-radius:10px;margin:16px 0}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><p>{{message}}</p><p>If you did not authorize this transaction, please contact our support team immediately.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('Security Alert', 'security',
 'Security Alert — MeridianTrustRegion',
 'Security Alert',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#b91c1c,#7f1d1d);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.body .alert-box{background:#fef2f2;padding:16px;border-radius:10px;border-left:4px solid #dc2626}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p><div class="alert-box">{{message}}</div><p>If this was not you, please contact our support team immediately so we can secure your account.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('General Announcement', 'announcement',
 'MeridianTrustRegion — {{heading}}',
 '{{heading}}',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:22px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p>{{message}}<br><p style="margin-top:16px">Thank you for banking with MeridianTrustRegion.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>'),

('General Notification', 'notification',
 'MeridianTrustRegion — {{heading}}',
 '{{heading}}',
 '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}.header h1{color:#fff;margin:0 0 6px;font-size:20px;font-weight:700}.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}.body p{margin:0 0 16px}.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}.btn{display:inline-block;background:#1a5cff;color:#fff!important;text-decoration:none;padding:12px 28px;border-radius:8px;font-weight:600;font-size:15px}</style></head><body><div class="wrapper"><div class="card"><div class="header"><h1>{{heading}}</h1></div><div class="body"><p>Dear {{name}},</p>{{message}}<p>If you have any questions, please do not hesitate to contact our support team.</p></div><div class="footer"><p>MeridianTrustRegion — Secure, global banking</p><p>support@meridiantrustregion.com</p></div></div></div></body></html>')

on conflict (name) do nothing;

-- ===========================================================================
-- 4. Expand supported currencies (worldwide, ISO 4217)
-- ===========================================================================
insert into public.currencies (code, name, symbol, is_base, enabled) values
  ('AED', 'UAE Dirham', 'د.إ', false, true),
  ('AFN', 'Afghan Afghani', '؋', false, true),
  ('ALL', 'Albanian Lek', 'L', false, true),
  ('AMD', 'Armenian Dram', '֏', false, true),
  ('ANG', 'Netherlands Antillean Guilder', 'ƒ', false, true),
  ('AOA', 'Angolan Kwanza', 'Kz', false, true),
  ('ARS', 'Argentine Peso', '$', false, true),
  ('AUD', 'Australian Dollar', 'A$', false, true),
  ('AWG', 'Aruban Florin', 'ƒ', false, true),
  ('AZN', 'Azerbaijani Manat', '₼', false, true),
  ('BAM', 'Bosnia-Herzegovina Convertible Mark', 'KM', false, true),
  ('BBD', 'Barbadian Dollar', 'Bds$', false, true),
  ('BDT', 'Bangladeshi Taka', '৳', false, true),
  ('BGN', 'Bulgarian Lev', 'лв', false, true),
  ('BHD', 'Bahraini Dinar', '.د.ب', false, true),
  ('BIF', 'Burundian Franc', 'FBu', false, true),
  ('BMD', 'Bermudian Dollar', '$', false, true),
  ('BND', 'Brunei Dollar', 'B$', false, true),
  ('BOB', 'Bolivian Boliviano', 'Bs.', false, true),
  ('BRL', 'Brazilian Real', 'R$', false, true),
  ('BSD', 'Bahamian Dollar', 'B$', false, true),
  ('BTN', 'Bhutanese Ngultrum', 'Nu.', false, true),
  ('BWP', 'Botswana Pula', 'P', false, true),
  ('BYN', 'Belarusian Ruble', 'Br', false, true),
  ('BZD', 'Belize Dollar', 'BZ$', false, true),
  ('CDF', 'Congolese Franc', 'FC', false, true),
  ('CHF', 'Swiss Franc', 'CHF', false, true),
  ('CLP', 'Chilean Peso', '$', false, true),
  ('CNY', 'Chinese Yuan', '¥', false, true),
  ('COP', 'Colombian Peso', '$', false, true),
  ('CRC', 'Costa Rican Colón', '₡', false, true),
  ('CUP', 'Cuban Peso', '$', false, true),
  ('CVE', 'Cape Verdean Escudo', 'Esc', false, true),
  ('CZK', 'Czech Koruna', 'Kč', false, true),
  ('DJF', 'Djiboutian Franc', 'Fdj', false, true),
  ('DKK', 'Danish Krone', 'kr', false, true),
  ('DOP', 'Dominican Peso', 'RD$', false, true),
  ('DZD', 'Algerian Dinar', 'د.ج', false, true),
  ('EGP', 'Egyptian Pound', 'E£', false, true),
  ('ERN', 'Eritrean Nakfa', 'Nfk', false, true),
  ('ETB', 'Ethiopian Birr', 'Br', false, true),
  ('EUR', 'Euro', '€', false, true),
  ('FJD', 'Fijian Dollar', 'FJ$', false, true),
  ('FKP', 'Falkland Islands Pound', '£', false, true),
  ('FOK', 'Faroese Króna', 'kr', false, true),
  ('GBP', 'British Pound', '£', false, true),
  ('GEL', 'Georgian Lari', '₾', false, true),
  ('GGP', 'Guernsey Pound', '£', false, true),
  ('GHS', 'Ghanaian Cedi', '₵', false, true),
  ('GIP', 'Gibraltar Pound', '£', false, true),
  ('GMD', 'Gambian Dalasi', 'D', false, true),
  ('GNF', 'Guinean Franc', 'FG', false, true),
  ('GTQ', 'Guatemalan Quetzal', 'Q', false, true),
  ('GYD', 'Guyanese Dollar', 'G$', false, true),
  ('HKD', 'Hong Kong Dollar', 'HK$', false, true),
  ('HNL', 'Honduran Lempira', 'L', false, true),
  ('HRK', 'Croatian Kuna', 'kn', false, true),
  ('HTG', 'Haitian Gourde', 'G', false, true),
  ('HUF', 'Hungarian Forint', 'Ft', false, true),
  ('IDR', 'Indonesian Rupiah', 'Rp', false, true),
  ('ILS', 'Israeli New Shekel', '₪', false, true),
  ('IMP', 'Isle of Man Pound', '£', false, true),
  ('INR', 'Indian Rupee', '₹', false, true),
  ('IQD', 'Iraqi Dinar', 'ع.د', false, true),
  ('IRR', 'Iranian Rial', '﷼', false, true),
  ('ISK', 'Icelandic Króna', 'kr', false, true),
  ('JEP', 'Jersey Pound', '£', false, true),
  ('JMD', 'Jamaican Dollar', 'J$', false, true),
  ('JOD', 'Jordanian Dinar', 'د.ا', false, true),
  ('JPY', 'Japanese Yen', '¥', false, true),
  ('KES', 'Kenyan Shilling', 'KSh', false, true),
  ('KGS', 'Kyrgyzstani Som', 'сом', false, true),
  ('KHR', 'Cambodian Riel', '៛', false, true),
  ('KID', 'Kiribati Dollar', '$', false, true),
  ('KMF', 'Comorian Franc', 'CF', false, true),
  ('KRW', 'South Korean Won', '₩', false, true),
  ('KWD', 'Kuwaiti Dinar', 'د.ك', false, true),
  ('KYD', 'Cayman Islands Dollar', 'CI$', false, true),
  ('KZT', 'Kazakhstani Tenge', '₸', false, true),
  ('LAK', 'Lao Kip', '₭', false, true),
  ('LBP', 'Lebanese Pound', 'ل.ل', false, true),
  ('LKR', 'Sri Lankan Rupee', 'Rs', false, true),
  ('LRD', 'Liberian Dollar', 'L$', false, true),
  ('LSL', 'Lesotho Loti', 'L', false, true),
  ('LYD', 'Libyan Dinar', 'ل.د', false, true),
  ('MAD', 'Moroccan Dirham', 'د.م.', false, true),
  ('MDL', 'Moldovan Leu', 'L', false, true),
  ('MGA', 'Malagasy Ariary', 'Ar', false, true),
  ('MKD', 'Macedonian Denar', 'ден', false, true),
  ('MMK', 'Myanmar Kyat', 'K', false, true),
  ('MNT', 'Mongolian Tögrög', '₮', false, true),
  ('MOP', 'Macanese Pataca', 'MOP$', false, true),
  ('MRU', 'Mauritanian Ouguiya', 'UM', false, true),
  ('MUR', 'Mauritian Rupee', '₨', false, true),
  ('MVR', 'Maldivian Rufiyaa', 'Rf', false, true),
  ('MWK', 'Malawian Kwacha', 'MK', false, true),
  ('MXN', 'Mexican Peso', '$', false, true),
  ('MYR', 'Malaysian Ringgit', 'RM', false, true),
  ('MZN', 'Mozambican Metical', 'MT', false, true),
  ('NAD', 'Namibian Dollar', 'N$', false, true),
  ('NGN', 'Nigerian Naira', '₦', false, true),
  ('NIO', 'Nicaraguan Córdoba', 'C$', false, true),
  ('NOK', 'Norwegian Krone', 'kr', false, true),
  ('NPR', 'Nepalese Rupee', '₨', false, true),
  ('NZD', 'New Zealand Dollar', 'NZ$', false, true),
  ('OMR', 'Omani Rial', 'ر.ع.', false, true),
  ('PAB', 'Panamanian Balboa', 'B/.', false, true),
  ('PEN', 'Peruvian Sol', 'S/', false, true),
  ('PGK', 'Papua New Guinean Kina', 'K', false, true),
  ('PHP', 'Philippine Peso', '₱', false, true),
  ('PKR', 'Pakistani Rupee', '₨', false, true),
  ('PLN', 'Polish Złoty', 'zł', false, true),
  ('PYG', 'Paraguayan Guaraní', '₲', false, true),
  ('QAR', 'Qatari Riyal', 'ر.ق', false, true),
  ('RON', 'Romanian Leu', 'lei', false, true),
  ('RSD', 'Serbian Dinar', 'дин', false, true),
  ('RUB', 'Russian Ruble', '₽', false, true),
  ('RWF', 'Rwandan Franc', 'FRw', false, true),
  ('SAR', 'Saudi Riyal', '﷼', false, true),
  ('SBD', 'Solomon Islands Dollar', 'SI$', false, true),
  ('SCR', 'Seychellois Rupee', '₨', false, true),
  ('SDG', 'Sudanese Pound', 'ج.س.', false, true),
  ('SEK', 'Swedish Krona', 'kr', false, true),
  ('SGD', 'Singapore Dollar', 'S$', false, true),
  ('SHP', 'Saint Helena Pound', '£', false, true),
  ('SLL', 'Sierra Leonean Leone', 'Le', false, true),
  ('SOS', 'Somali Shilling', 'Sh', false, true),
  ('SRD', 'Surinamese Dollar', '$', false, true),
  ('SSP', 'South Sudanese Pound', '£', false, true),
  ('STN', 'São Tomé and Príncipe Dobra', 'Db', false, true),
  ('SYP', 'Syrian Pound', '£', false, true),
  ('SZL', 'Eswatini Lilangeni', 'E', false, true),
  ('THB', 'Thai Baht', '฿', false, true),
  ('TJS', 'Tajikistani Somoni', 'ЅМ', false, true),
  ('TMT', 'Turkmenistani Manat', 'm', false, true),
  ('TND', 'Tunisian Dinar', 'د.ت', false, true),
  ('TOP', 'Tongan Paʻanga', 'T$', false, true),
  ('TRY', 'Turkish Lira', '₺', false, true),
  ('TTD', 'Trinidad and Tobago Dollar', 'TT$', false, true),
  ('TVD', 'Tuvaluan Dollar', '$', false, true),
  ('TWD', 'New Taiwan Dollar', 'NT$', false, true),
  ('TZS', 'Tanzanian Shilling', 'TSh', false, true),
  ('UAH', 'Ukrainian Hryvnia', '₴', false, true),
  ('UGX', 'Ugandan Shilling', 'USh', false, true),
  ('USD', 'US Dollar', '$', true,  true),
  ('UYU', 'Uruguayan Peso', '$U', false, true),
  ('UZS', 'Uzbekistani Som', 'сўм', false, true),
  ('VES', 'Venezuelan Bolívar', 'Bs.', false, true),
  ('VND', 'Vietnamese Đồng', '₫', false, true),
  ('VUV', 'Vanuatu Vatu', 'VT', false, true),
  ('WST', 'Samoan Tālā', 'WS$', false, true),
  ('XAF', 'Central African CFA Franc', 'FCFA', false, true),
  ('XCD', 'East Caribbean Dollar', 'EC$', false, true),
  ('XDR', 'Special Drawing Rights', 'SDR', false, true),
  ('XOF', 'West African CFA Franc', 'F.CFA', false, true),
  ('XPF', 'CFP Franc', '₣', false, true),
  ('YER', 'Yemeni Rial', '﷼', false, true),
  ('ZAR', 'South African Rand', 'R', false, true),
  ('ZMW', 'Zambian Kwacha', 'ZK', false, true),
  ('ZWL', 'Zimbabwean Dollar', 'Z$', false, true)
on conflict (code) do nothing;

-- ===========================================================================
-- 5. Update handle_new_user to store display_currency from registration
-- ===========================================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin text := new.raw_user_meta_data ->> 'pin';
  v_display_currency text := new.raw_user_meta_data ->> 'display_currency';
begin
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;

  -- Set display_currency if provided
  if v_display_currency is not null and v_display_currency ~ '^[A-Z]{3}$' then
    update public.profiles
      set display_currency = upper(v_display_currency)
    where id = new.id and display_currency is distinct from upper(v_display_currency);
  end if;

  if v_pin is not null and v_pin ~ '^[0-9]{4}$' then
    insert into public.customer_pins (user_id, pin_hash, updated_at)
    values (new.id, public.hash_customer_pin(v_pin), now())
    on conflict (user_id) do update
      set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, updated_at = now();
  end if;

  return new;
end;
$$;

-- Update handle_new_profile to create the default account in the user's
-- selected currency instead of always the base currency
create or replace function public.handle_new_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_account_id uuid;
  v_cur text;
  v_card_number text;
  v_card_brand text;
  v_masked text;
  v_holder text;
  v_exp_month int;
  v_exp_year int;
begin
  -- Use the user's display_currency if available, otherwise fall back to base currency
  select coalesce(nullif(new.display_currency, ''), code)
    into v_cur
    from public.currencies
    where is_base = true
    order by code
    limit 1;
  if v_cur is null then v_cur := 'USD'; end if;

  insert into public.accounts (user_id, account_number, account_name, account_type, currency)
  values (
    new.id,
    '48' || lpad(floor(random() * 100000000000000000)::bigint::text, 14, '0'),
    new.full_name, 'checking', v_cur
  )
  on conflict do nothing
  returning id into v_account_id;

  if found then
    insert into public.account_balances (account_id, available_balance, ledger_balance, currency)
    values (v_account_id, 0, 0, v_cur)
    on conflict (account_id) do nothing;

    v_card_brand := 'mastercard';
    v_card_number := public.generate_card_number(v_card_brand);
    v_masked := substr(v_card_number, 1, 4) || ' •••• •••• ' || substr(v_card_number, 13, 4);
    v_holder := coalesce(nullif(new.full_name, ''), 'Card Holder');
    v_exp_month := extract(month from now())::int;
    v_exp_year := (extract(year from now())::int) + 4;

    insert into public.cards (user_id, account_id, card_number, masked_number, card_holder, card_type,
      card_brand, expiry_month, expiry_year, cvv, spending_limit, status)
    values (new.id, v_account_id, v_card_number, v_masked, v_holder, 'debit', v_card_brand,
      v_exp_month, v_exp_year, lpad(floor(random() * 900 + 100)::int::text, 3, '0'), 10000, 'active');

    perform public.notify_user(new.id, 'Your card is ready',
      'A debit ' || v_card_brand || ' card ending in ' || substr(v_card_number, 13, 4) || ' was issued to your account.', 'card');
    perform public.notify_user(new.id, 'Welcome to MeridianTrustRegion',
      'Your account has been created. Explore your dashboard to get started.', 'account');
  end if;
  return new;
end;
$$;

-- ===========================================================================
-- 6. Admin RPCs — email templates
-- ===========================================================================
create or replace function public.admin_list_email_templates(
  p_token     text,
  p_category  text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(t) order by t.name), '[]')
  from (
    select id, name, category, subject, heading, substring(body_html, 1, 200) as body_preview, is_active, created_at, updated_at
    from public.email_templates
    where (p_category is null or category = p_category)
    order by name
  ) t into v_rows;
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;

create or replace function public.admin_get_email_template(
  p_token      text,
  p_template_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row jsonb;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select to_jsonb(t) into v_row
  from public.email_templates t
  where t.id = p_template_id;
  if v_row is null then
    raise exception 'TEMPLATE_NOT_FOUND';
  end if;
  return v_row;
end;
$$;

-- ===========================================================================
-- 7. Admin RPC — send email (creates outbound log record; Vercel API sends it)
-- ===========================================================================
create or replace function public.admin_send_email(
  p_token     text,
  p_user_id   uuid,
  p_subject   text,
  p_body_html text,
  p_template_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users;
  v_profile public.profiles%rowtype;
  v_outbound_id uuid;
  v_subject text;
  v_body text;
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;

  v_admin := public.admin_from_token(p_token);
  if v_admin is null then
    raise exception 'UNAUTHORIZED';
  end if;

  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  if p_subject is null or trim(p_subject) = '' then
    raise exception 'SUBJECT_REQUIRED';
  end if;
  if p_body_html is null or length(trim(p_body_html)) < 10 then
    raise exception 'BODY_REQUIRED';
  end if;

  v_subject := replace(replace(p_subject, '{{name}}', coalesce(v_profile.full_name, 'Valued Customer')), '{{heading}}', coalesce(p_subject, ''));
  v_body := replace(replace(p_body_html, '{{name}}', coalesce(v_profile.full_name, 'Valued Customer')), '{{heading}}', coalesce(p_subject, ''));

  insert into public.email_outbound (
    user_id, user_email, user_name, admin_id, admin_name,
    subject, body_html, template_id, status, created_at
  ) values (
    p_user_id, v_profile.email, v_profile.full_name,
    v_admin.id, v_admin.full_name,
    v_subject, v_body, p_template_id, 'pending', now()
  ) returning id into v_outbound_id;

  perform public.log_audit(p_token, 'SEND_EMAIL', 'email_outbound', v_outbound_id::text,
    null, jsonb_build_object('user_email', v_profile.email, 'subject', v_subject));

  return jsonb_build_object(
    'id', v_outbound_id,
    'user_email', v_profile.email,
    'user_name', v_profile.full_name,
    'subject', v_subject,
    'status', 'pending'
  );
end;
$$;

-- ===========================================================================
-- 8. Admin RPC — list email outbound history
-- ===========================================================================
create or replace function public.admin_list_email_outbound(
  p_token   text,
  p_search  text default '',
  p_status  text default null,
  p_limit   int default 50,
  p_offset  int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
  v_total int;
begin
  if not public.admin_can(p_token, 'notifications.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc), '[]'),
         count(*)::int
  from (
    select eo.id, eo.user_email, eo.user_name, eo.admin_name, eo.subject,
           eo.status, eo.error_message, eo.sent_at, eo.created_at,
           et.name as template_name
    from public.email_outbound eo
    left join public.email_templates et on et.id = eo.template_id
    where (p_search = '' or eo.user_email ilike '%' || p_search || '%' or eo.user_name ilike '%' || p_search || '%' or eo.subject ilike '%' || p_search || '%')
      and (p_status is null or eo.status = p_status)
    order by eo.created_at desc
    limit p_limit offset p_offset
  ) e into v_rows, v_total;
  return jsonb_build_object('rows', v_rows, 'total', v_total);
end;
$$;

-- ===========================================================================
-- 9. Admin RPC — update email delivery status (called by Vercel API)
-- ===========================================================================
create or replace function public.admin_update_email_status(
  p_token       text,
  p_outbound_id uuid,
  p_status      text,
  p_error_message text default null,
  p_message_id  text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.admin_can(p_token, 'notifications.manage') then
    raise exception 'FORBIDDEN';
  end if;
  update public.email_outbound
    set status = p_status,
        error_message = coalesce(p_error_message, error_message),
        message_id = coalesce(p_message_id, message_id),
        sent_at = case when p_status in ('sent','delivered') and sent_at is null then now() else sent_at end
  where id = p_outbound_id;
end;
$$;

-- Allow service_role to update email status without admin token
create or replace function public.sys_update_email_status(
  p_outbound_id  uuid,
  p_status       text,
  p_error_message text default null,
  p_message_id   text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.email_outbound
    set status = p_status,
        error_message = coalesce(p_error_message, error_message),
        message_id = coalesce(p_message_id, message_id),
        sent_at = case when p_status in ('sent','delivered') and sent_at is null then now() else sent_at end
  where id = p_outbound_id;
end;
$$;

-- ===========================================================================
-- 10. Admin list users — ensure display_currency and filter by currency
-- ===========================================================================
-- Remove the legacy 5-argument overload so PostgREST can resolve calls
-- unambiguously (otherwise "function is not unique" breaks admin lookups).
drop function if exists public.admin_list_users(text, text, text, integer, integer);
create or replace function public.admin_list_users(
  p_token     text,
  p_search    text default '',
  p_status    text default null,
  p_currency  text default null,
  p_limit     int default 100,
  p_offset    int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_rows jsonb;
  v_total int;
begin
  if not public.admin_can(p_token, 'users.view') then
    raise exception 'FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(to_jsonb(u)), '[]'), count(*)::int
  from (
    select p.*,
      (select count(*) from public.accounts a where a.user_id = p.id) as account_count,
      (select coalesce(sum(b.ledger_balance), 0) from public.account_balances b
        join public.accounts a on a.id = b.account_id where a.user_id = p.id) as total_balance
    from public.profiles p
    where (p_search = '' or p.full_name ilike '%' || p_search || '%' or p.email ilike '%' || p_search || '%')
      and (p_status is null or p.status = p_status)
      and (p_currency is null or upper(p.display_currency) = upper(p_currency))
    order by p.created_at desc
    limit p_limit offset p_offset
  ) u into v_rows, v_total;
  return jsonb_build_object('rows', v_rows, 'total', v_total);
end;
$$;

-- ===========================================================================
-- 11. Grants
-- ===========================================================================
grant execute on function public.admin_list_email_templates(text, text) to anon, authenticated;
grant execute on function public.admin_get_email_template(text, uuid) to anon, authenticated;
grant execute on function public.admin_send_email(text, uuid, text, text, uuid) to anon, authenticated;
grant execute on function public.admin_list_email_outbound(text, text, text, int, int) to anon, authenticated;
grant execute on function public.admin_update_email_status(text, uuid, text, text, text) to anon, authenticated;
grant execute on function public.sys_update_email_status(uuid, text, text, text) to anon, authenticated;
