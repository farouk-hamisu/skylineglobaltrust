// MeridianTrustRegion — Vercel API: Send email via Resend
//
// Called from the admin Emails page. Validates the admin token via Supabase,
// loads the pending outbound record, sends it through Resend, and records the
// delivery result.
//
// Environment variables (set in Vercel):
//   SUPABASE_URL               — Supabase project URL (falls back to the public URL)
//   SUPABASE_SERVICE_ROLE_KEY  — Supabase service_role key (server-side only)
//   RESEND_API_KEY             — Resend API key (server-side only)
//   RESEND_FROM_EMAIL          — optional verified sender, e.g.
//                                "MeridianTrustRegion <support@meridiantrustregion.com>"
//
// POST /api/send-email
// Body: { admin_token, outbound_id, user_email, subject, body_html, user_name }
//
// The outbound row created by admin_send_email is the source of truth for the
// recipient/subject/body, so a compromised or stale client cannot redirect an
// email to a different address.

const RESEND_API = 'https://api.resend.com/emails';
const DEFAULT_SUPABASE_URL = 'https://vbmpagqjymlrrrumcsjs.supabase.co';
const DEFAULT_FROM = 'MeridianTrustRegion <support@meridiantrustregion.com>';
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_SUBJECT = 200;
const MIN_BODY = 10;

module.exports = async function handler(req, res) {
  // CORS headers
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    res.status(200).end();
    return;
  }

  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method not allowed' });
    return;
  }

  const body = req.body || {};
  const adminToken = body.admin_token;
  const outboundId = body.outbound_id ? String(body.outbound_id).trim() : '';
  const userEmail = body.user_email ? String(body.user_email).trim() : '';
  const subject = body.subject ? String(body.subject).trim() : '';
  const bodyHtml = body.body_html ? String(body.body_html) : '';
  const userName = body.user_name ? String(body.user_name).trim() : '';

  // ---- Basic request validation ----
  if (!adminToken || !outboundId) {
    res.status(400).json({ error: 'Missing admin session or email record.' });
    return;
  }
  if (!UUID_RE.test(outboundId)) {
    res.status(400).json({ error: 'Invalid email record identifier.' });
    return;
  }

  const SUPABASE_URL = (process.env.SUPABASE_URL
    || process.env.NEXT_PUBLIC_SUPABASE_URL
    || DEFAULT_SUPABASE_URL
  ).replace(/\/+$/, '');
  const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const RESEND_KEY = process.env.RESEND_API_KEY;
  const FROM = process.env.RESEND_FROM_EMAIL || DEFAULT_FROM;

  if (!SERVICE_KEY || !RESEND_KEY) {
    console.error('Missing SUPABASE_SERVICE_ROLE_KEY or RESEND_API_KEY');
    // If we can still talk to Supabase, mark the record failed so the admin
    // history reflects reality instead of a row stuck in "pending".
    if (SERVICE_KEY) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Server email configuration is incomplete');
    }
    res.status(500).json({ error: 'Email service is not configured. Please contact the administrator.' });
    return;
  }

  try {
    // 1. Validate the admin token. Supabase raises UNAUTHORIZED for bad tokens,
    // so treat any validation failure as an expired/invalid session.
    let admin;
    try {
      admin = await supabaseRpc(SUPABASE_URL, SERVICE_KEY, 'admin_validate', { p_token: adminToken });
    } catch (validateErr) {
      console.error('admin_validate failed:', validateErr.message);
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Admin validation failed');
      res.status(401).json({ error: 'Your admin session is invalid or has expired. Please log in again.' });
      return;
    }
    if (!admin || !admin.id) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Admin validation failed');
      res.status(401).json({ error: 'Your admin session is invalid or has expired. Please log in again.' });
      return;
    }

    // 2. Load the authoritative outbound record.
    const record = await getOutbound(SUPABASE_URL, SERVICE_KEY, outboundId);
    if (!record) {
      res.status(404).json({ error: 'The email record no longer exists.' });
      return;
    }

    // Idempotency: never send the same pending record twice.
    const currentStatus = String(record.status || '').toLowerCase();
    if (currentStatus === 'sent' || currentStatus === 'delivered') {
      res.status(200).json({ success: true, message_id: record.message_id || null, already_sent: true });
      return;
    }

    const toEmail = String(record.user_email || userEmail || '').trim();
    const finalSubject = String(record.subject || subject || '').trim();
    const finalBody = String(record.body_html || bodyHtml || '');
    const finalName = record.user_name || userName || 'Valued Customer';

    if (!toEmail || !EMAIL_RE.test(toEmail)) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Invalid recipient email address');
      res.status(400).json({ error: 'The recipient email address is invalid.' });
      return;
    }
    if (!finalSubject) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Missing subject');
      res.status(400).json({ error: 'The email subject is missing.' });
      return;
    }
    if (finalSubject.length > MAX_SUBJECT) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Subject too long');
      res.status(400).json({ error: 'The email subject is too long (maximum ' + MAX_SUBJECT + ' characters).' });
      return;
    }
    if (finalBody.trim().length < MIN_BODY) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', 'Missing body');
      res.status(400).json({ error: 'The email content is missing.' });
      return;
    }

    // 3. Build the email HTML and hand it to Resend.
    const emailHtml = buildEmailHtml(finalSubject, finalBody, finalName);

    const resendRes = await fetch(RESEND_API, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + RESEND_KEY
      },
      body: JSON.stringify({
        from: FROM,
        to: [toEmail],
        subject: finalSubject,
        html: emailHtml
      })
    });

    const resendText = await resendRes.text();
    let resendData = {};
    try { resendData = resendText ? JSON.parse(resendText) : {}; } catch (_) { resendData = {}; }

    if (resendRes.ok && resendData.id) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'sent', null, resendData.id);
      res.status(200).json({ success: true, message_id: resendData.id });
      return;
    }

    const errMsg = extractResendError(resendData, resendText, resendRes.status);
    await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', errMsg);
    res.status(502).json({ error: 'Email delivery failed: ' + errMsg });
  } catch (err) {
    console.error('send-email error:', err);
    try {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outboundId, 'failed', err.message || 'Unknown error');
    } catch (_) { /* ignore cleanup error */ }
    res.status(500).json({ error: err.message || 'Internal server error while sending email.' });
  }
};

// ---- Supabase helpers -----------------------------------------------------

async function supabaseRpc(supabaseUrl, serviceKey, fn, params) {
  const res = await fetch(supabaseUrl + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'apikey': serviceKey,
      'Authorization': 'Bearer ' + serviceKey
    },
    body: JSON.stringify(params || {})
  });

  const text = await res.text();
  let data;
  try { data = text ? JSON.parse(text) : null; } catch (_) { data = text; }

  if (!res.ok) {
    const detail = typeof data === 'string' ? data : (data && (data.message || data.hint || JSON.stringify(data)));
    throw new Error('Supabase ' + fn + ' failed (' + res.status + '): ' + (detail || 'unknown error'));
  }
  return data;
}

async function getOutbound(supabaseUrl, serviceKey, outboundId) {
  const url = supabaseUrl + '/rest/v1/email_outbound'
    + '?id=eq.' + encodeURIComponent(outboundId)
    + '&select=id,user_email,user_name,subject,body_html,status,message_id'
    + '&limit=1';

  const res = await fetch(url, {
    headers: {
      'apikey': serviceKey,
      'Authorization': 'Bearer ' + serviceKey,
      'Accept': 'application/json'
    }
  });

  const text = await res.text();
  if (!res.ok) {
    throw new Error('Could not load email record (' + res.status + '): ' + (text || 'unknown error'));
  }

  let rows;
  try { rows = JSON.parse(text); } catch (_) { rows = []; }
  return Array.isArray(rows) && rows.length ? rows[0] : null;
}

async function updateStatus(supabaseUrl, serviceKey, outboundId, status, errorMessage, messageId) {
  const payload = { p_outbound_id: outboundId, p_status: status };
  if (errorMessage) payload.p_error_message = String(errorMessage).slice(0, 1000);
  if (messageId) payload.p_message_id = messageId;

  try {
    const res = await fetch(supabaseUrl + '/rest/v1/rpc/sys_update_email_status', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'apikey': serviceKey,
        'Authorization': 'Bearer ' + serviceKey
      },
      body: JSON.stringify(payload)
    });
    if (!res.ok) {
      const text = await res.text();
      console.error('sys_update_email_status failed', res.status, text);
      return false;
    }
    return true;
  } catch (e) {
    console.error('sys_update_email_status request failed', e.message);
    return false;
  }
}

function extractResendError(data, rawText, status) {
  if (data && data.error) {
    if (typeof data.error === 'string') return data.error;
    if (data.error.message) return data.error.message;
  }
  if (data && data.message) return data.message;
  if (rawText) return rawText.slice(0, 300);
  return 'Resend API error (HTTP ' + status + ')';
}

// ---- Email rendering ------------------------------------------------------

function buildEmailHtml(subject, bodyHtml, userName) {
  var name = userName || 'Valued Customer';
  var html = String(bodyHtml || '')
    .replace(/{{name}}/g, name)
    .replace(/{{heading}}/g, subject);

  // If the body already contains a full HTML document, use it as-is.
  var trimmed = html.trim();
  if (/^<!DOCTYPE/i.test(trimmed) || /^<html/i.test(trimmed) || /^<style/i.test(trimmed)) {
    return html;
  }

  return '<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width,initial-scale=1">\n<title>' + escapeHtml(subject) + '</title>\n<style>\n'
    + 'body{margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}\n'
    + '.wrapper{max-width:600px;margin:0 auto;padding:30px 16px}\n'
    + '.card{background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.08)}\n'
    + '.header{background:linear-gradient(135deg,#0b1a33,#162d50);padding:32px 24px;text-align:center}\n'
    + '.header h1{color:#fff;margin:0;font-size:22px;font-weight:700}\n'
    + '.body{padding:28px 24px;color:#1a2332;line-height:1.6;font-size:15px}\n'
    + '.body p{margin:0 0 16px}\n'
    + '.footer{background:#f8faff;padding:20px 24px;text-align:center;border-top:1px solid #e8edf5}\n'
    + '.footer p{color:#8698b8;margin:0 0 4px;font-size:13px}\n'
    + '</style>\n</head>\n<body>\n<div class="wrapper">\n<div class="card">\n<div class="header"><h1>' + escapeHtml(subject) + '</h1></div>\n'
    + '<div class="body">\n<p>Dear ' + escapeHtml(name) + ',</p>\n'
    + html
    + '\n<p>If you have any questions, please contact our support team.</p>\n</div>\n'
    + '<div class="footer">\n<p>MeridianTrustRegion — Secure, global banking</p>\n<p>support@meridiantrustregion.com</p>\n</div>\n</div>\n</div>\n</body>\n</html>';
}

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}
