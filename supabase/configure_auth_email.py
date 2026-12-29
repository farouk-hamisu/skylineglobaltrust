#!/usr/bin/env python3
"""Configure Supabase Auth email delivery through Resend.

Applies SMTP settings, sender identity, redirect URLs, and branded auth/security
email templates to the hosted Supabase project via the Management API.

Required environment variables:
  SUPABASE_ACCESS_TOKEN  Supabase personal access token
  RESEND_API_KEY         Resend API key for the account that verified the domain

Optional:
  PROJECT_REF            Supabase project ref (default: tqiemcuikhkqaikamrud)

Usage:
  SUPABASE_ACCESS_TOKEN=... RESEND_API_KEY=... python3 supabase/configure_auth_email.py
"""
import json
import os
import sys
import urllib.error
import urllib.request

PROJECT_REF = os.environ.get('PROJECT_REF', 'tqiemcuikhkqaikamrud')
BASE = f'https://api.supabase.com/v1/projects/{PROJECT_REF}/config/auth'
SUPPORT = 'support@skylineglobaltrust.top'
BRAND = 'skylineglobaltrust'
SITE_URL = 'https://www.skylineglobaltrust.top'
URI_ALLOW_LIST = ','.join([
    'https://skylineglobaltrust.top/**',
    'https://www.skylineglobaltrust.top/**',
    'http://localhost:3000/**',
])


def _html(title, subtitle, body, button_text=None, button_url=None, code=None, preheader=''):
    btn = ''
    if button_text and button_url:
        btn = (
            '<table role="presentation" cellpadding="0" cellspacing="0" style="margin:24px 0">'
            '<tr><td style="border-radius:8px;background:#1a5cff">'
            f'<a href="{button_url}" style="display:inline-block;padding:13px 28px;'
            "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;"
            'font-size:15px;font-weight:600;color:#ffffff;text-decoration:none;border-radius:8px">'
            f'{button_text}</a></td></tr></table>'
        )
    codebox = ''
    if code:
        codebox = (
            '<div style="margin:20px 0;padding:18px;background:#f0f4ff;border:1px solid #dbe5ff;'
            "border-radius:10px;text-align:center;font-family:'SFMono-Regular',Consolas,monospace;"
            f'font-size:28px;font-weight:700;letter-spacing:8px;color:#0b1a33">{code}</div>'
        )
    return f'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
</head>
<body style="margin:0;padding:0;background:#f4f6fb;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">{preheader or title}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f6fb;margin:0;padding:30px 16px;">
<tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08);font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;">
<tr><td style="background:#0b1a33;background-image:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center;">
<h1 style="margin:0 0 6px;font-size:22px;font-weight:700;color:#ffffff;">{BRAND}</h1>
<p style="margin:0;font-size:14px;color:#a8b9d6;">{subtitle}</p>
</td></tr>
<tr><td style="padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px;">
<h2 style="margin:0 0 16px;font-size:20px;color:#0b1a33;">{title}</h2>
{body}
{codebox}
{btn}
</td></tr>
<tr><td style="background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5;">
<p style="margin:0 0 4px;font-size:13px;color:#8698b8;">{BRAND} — Secure, global banking</p>
<p style="margin:0;font-size:13px;color:#8698b8;">Need help? <a href="mailto:{SUPPORT}" style="color:#1a5cff;text-decoration:none;">{SUPPORT}</a></p>
<p style="margin:8px 0 0;font-size:12px;color:#a0b0cc;">This is an automated message. Please do not reply directly to this email.</p>
</td></tr>
</table>
</td></tr>
</table>
</body>
</html>'''


def p(text):
    return f'<p style="margin:0 0 16px;color:#1a2332;line-height:1.6;font-size:15px;">{text}</p>'


def muted(text):
    return f'<p style="margin:0 0 16px;color:#6b7c99;line-height:1.6;font-size:13px;">{text}</p>'


TEMPLATES = {
    'confirmation': _html(
        'Confirm your email address', 'Your account is almost ready',
        p('Welcome to <strong>skylineglobaltrust</strong>. Please confirm your email address to activate your account and access your online banking dashboard.')
        + p('Click the button below to verify your email address.'),
        'Confirm email address', '{{ .ConfirmationURL }}',
        preheader='Confirm your email address to activate your skylineglobaltrust account.'),
    'recovery': _html(
        'Reset your password', 'Account security',
        p('We received a request to reset the password for your <strong>skylineglobaltrust</strong> account.')
        + p('Click the button below to choose a new password. This link is time-limited and can only be used once.')
        + muted("If you didn't request a password reset, you can safely ignore this email. Your password will not change."),
        'Reset password', '{{ .ConfirmationURL }}',
        preheader='Reset your skylineglobaltrust account password.'),
    'magic_link': _html(
        'Your sign-in link', 'Secure sign in',
        p('Use the button below to sign in to your <strong>skylineglobaltrust</strong> account.')
        + p('This link expires shortly and can only be used once.')
        + muted("If you didn't request this sign-in link, you can safely ignore this email."),
        'Sign in to your account', '{{ .ConfirmationURL }}',
        preheader='Your skylineglobaltrust sign-in link.'),
    'email_change': _html(
        'Confirm your new email address', 'Account settings',
        p('We received a request to change the email address on your <strong>skylineglobaltrust</strong> account to <strong>{{ .NewEmail }}</strong>.')
        + p('Click the button below to confirm this change.')
        + muted("If you didn't request this change, you can safely ignore this email."),
        'Confirm new email address', '{{ .ConfirmationURL }}',
        preheader='Confirm your new email address for skylineglobaltrust.'),
    'invite': _html(
        "You've been invited", 'Welcome to skylineglobaltrust',
        p("You've been invited to create a <strong>skylineglobaltrust</strong> account.")
        + p('Click the button below to accept your invitation and set up your account.'),
        'Accept invitation', '{{ .ConfirmationURL }}',
        preheader="You've been invited to join skylineglobaltrust."),
    'reauthentication': _html(
        'Your verification code', 'Identity verification',
        p('Use the verification code below to confirm your identity. This code expires shortly and should never be shared with anyone.'),
        code='{{ .Token }}',
        preheader='Your skylineglobaltrust verification code.'),
    'password_changed_notification': _html(
        'Your password was changed', 'Account security',
        p('The password for your <strong>skylineglobaltrust</strong> account was recently changed.')
        + p("If you didn't make this change, reset your password immediately and contact our support team."),
        preheader='Your skylineglobaltrust password was changed.'),
    'email_changed_notification': _html(
        'Your email address was changed', 'Account security',
        p('The email address for your <strong>skylineglobaltrust</strong> account was changed from <strong>{{ .OldEmail }}</strong> to <strong>{{ .Email }}</strong>.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='Your skylineglobaltrust email address was changed.'),
    'phone_changed_notification': _html(
        'Your phone number was changed', 'Account security',
        p('The phone number for your <strong>skylineglobaltrust</strong> account was changed from <strong>{{ .OldPhone }}</strong> to <strong>{{ .Phone }}</strong>.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='Your skylineglobaltrust phone number was changed.'),
    'mfa_factor_enrolled_notification': _html(
        'A new verification method was added', 'Account security',
        p('Sign-in verification method <strong>{{ .FactorType }}</strong> was added to your <strong>skylineglobaltrust</strong> account.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='A new verification method was added to your skylineglobaltrust account.'),
    'mfa_factor_unenrolled_notification': _html(
        'A verification method was removed', 'Account security',
        p('Sign-in verification method <strong>{{ .FactorType }}</strong> was removed from your <strong>skylineglobaltrust</strong> account.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='A verification method was removed from your skylineglobaltrust account.'),
    'identity_linked_notification': _html(
        'A new sign-in method was linked', 'Account security',
        p('Your <strong>{{ .Provider }}</strong> account was linked as a new sign-in method for <strong>{{ .Email }}</strong>.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='A new sign-in method was linked to your skylineglobaltrust account.'),
    'identity_unlinked_notification': _html(
        'A sign-in method was removed', 'Account security',
        p('Your <strong>{{ .Provider }}</strong> account was removed as a sign-in method for <strong>{{ .Email }}</strong>.')
        + p("If you didn't make this change, contact our support team immediately."),
        preheader='A sign-in method was removed from your skylineglobaltrust account.'),
}

SUBJECTS = {
    'confirmation': 'Confirm your email address — skylineglobaltrust',
    'recovery': 'Reset your password — skylineglobaltrust',
    'magic_link': 'Your sign-in link — skylineglobaltrust',
    'email_change': 'Confirm your new email address — skylineglobaltrust',
    'invite': "You've been invited to skylineglobaltrust",
    'reauthentication': '{{ .Token }} is your skylineglobaltrust verification code',
    'password_changed_notification': 'Your password was changed — skylineglobaltrust',
    'email_changed_notification': 'Your email address was changed — skylineglobaltrust',
    'phone_changed_notification': 'Your phone number was changed — skylineglobaltrust',
    'mfa_factor_enrolled_notification': 'A new verification method was added — skylineglobaltrust',
    'mfa_factor_unenrolled_notification': 'A verification method was removed — skylineglobaltrust',
    'identity_linked_notification': 'A new sign-in method was linked — skylineglobaltrust',
    'identity_unlinked_notification': 'A sign-in method was removed — skylineglobaltrust',
}


def build_payload(access_token, resend_api_key):
    if not access_token:
        raise SystemExit('SUPABASE_ACCESS_TOKEN is required.')
    if not resend_api_key:
        raise SystemExit('RESEND_API_KEY is required (the key for the Resend account where skylineglobaltrust.top is verified).')

    payload = {
        'site_url': SITE_URL,
        'uri_allow_list': URI_ALLOW_LIST,
        'smtp_host': 'smtp.resend.com',
        'smtp_port': '465',
        'smtp_user': 'resend',
        'smtp_pass': resend_api_key,
        'smtp_admin_email': SUPPORT,
        'smtp_sender_name': BRAND,
        'rate_limit_email_sent': 30,
        'mailer_autoconfirm': False,
    }
    for key, content in TEMPLATES.items():
        payload[f'mailer_templates_{key}_content'] = content
        payload[f'mailer_subjects_{key}'] = SUBJECTS[key]
        payload[f'mailer_notifications_{key}_enabled'] = True
    return payload


def request(method, token, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(
        BASE, data=data, method=method,
        headers={'Authorization': f'Bearer {token}', 'Content-Type': 'application/json'},
    )
    try:
        with urllib.request.urlopen(req) as resp:
            return json.loads(resp.read())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode()
        raise SystemExit(f'{method} {BASE} failed ({exc.code}): {detail}')


def main():
    access_token = os.environ.get('SUPABASE_ACCESS_TOKEN', '')
    resend_api_key = os.environ.get('RESEND_API_KEY', '')
    payload = build_payload(access_token, resend_api_key)
    result = request('PATCH', access_token, payload)

    print('Auth email configuration applied:')
    for key in ('site_url', 'uri_allow_list', 'smtp_host', 'smtp_port', 'smtp_user',
                'smtp_admin_email', 'smtp_sender_name', 'rate_limit_email_sent',
                'mailer_autoconfirm'):
        print(f'  {key} = {result.get(key)!r}')
    print(f"  smtp_pass = {'<set>' if result.get('smtp_pass') else '<missing>'}")
    for key in SUBJECTS:
        subject = result.get(f'mailer_subjects_{key}')
        has_content = bool(result.get(f'mailer_templates_{key}_content'))
        print(f'  template[{key}]: subject={subject!r} content={has_content}')


if __name__ == '__main__':
    main()
