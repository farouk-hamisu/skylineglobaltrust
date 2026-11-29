// MeridianTrustRegion — Vercel API: Send email via Resend
//
// Called from the admin Emails page. Validates admin token via Supabase,
// sends the email through Resend's API, and logs the result.
//
// Environment variables (set in Vercel):
//   SUPABASE_URL         — Supabase project URL
//   SUPABASE_SERVICE_ROLE_KEY  — Supabase service_role key (server-side only)
//   RESEND_API_KEY       — Resend API key (REDACTED)
//
// POST /api/send-email
// Body: { admin_token, outbound_id, user_email, subject, body_html }

const RESEND_API = 'https://api.resend.com/emails';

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

  const { admin_token, outbound_id, user_email, subject, body_html, user_name } = req.body || {};

  if (!admin_token || !outbound_id || !user_email || !subject || !body_html) {
    res.status(400).json({ error: 'Missing required fields' });
    return;
  }

  const SUPABASE_URL = process.env.SUPABASE_URL || process.env.NEXT_PUBLIC_SUPABASE_URL;
  const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const RESEND_KEY = process.env.RESEND_API_KEY;

  if (!SERVICE_KEY || !RESEND_KEY) {
    console.error('Missing SUPABASE_SERVICE_ROLE_KEY or RESEND_API_KEY');
    res.status(500).json({ error: 'Server configuration error' });
    return;
  }

  try {
    // 1. Validate admin token via Supabase
    const validateRes = await fetch(SUPABASE_URL + '/rest/v1/rpc/admin_validate', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'apikey': SERVICE_KEY,
        'Authorization': 'Bearer ' + SERVICE_KEY
      },
      body: JSON.stringify({ p_token: admin_token })
    });

    if (!validateRes.ok) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outbound_id, 'failed', 'Admin validation failed');
      res.status(401).json({ error: 'Invalid admin token' });
      return;
    }

    const adminData = await validateRes.json();
    if (!adminData || adminData.id === undefined) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outbound_id, 'failed', 'Admin validation failed');
      res.status(401).json({ error: 'Invalid admin session' });
      return;
    }

    // 2. Build the email HTML with proper wrapper
    const emailHtml = buildEmailHtml(subject, body_html, user_name);

    // 3. Send via Resend
    const resendRes = await fetch(RESEND_API, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + RESEND_KEY
      },
      body: JSON.stringify({
        from: 'MeridianTrustRegion <support@meridiantrustregion.com>',
        to: [user_email],
        subject: subject,
        html: emailHtml
      })
    });

    const resendData = await resendRes.json();

    if (resendRes.ok) {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outbound_id, 'sent', null, resendData.id);
      res.status(200).json({ success: true, message_id: resendData.id });
    } else {
      const errMsg = (resendData.error && resendData.error.message) || resendData.message || 'Resend API error';
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outbound_id, 'failed', errMsg);
      res.status(500).json({ error: errMsg });
    }
  } catch (err) {
    console.error('send-email error:', err);
    try {
      await updateStatus(SUPABASE_URL, SERVICE_KEY, outbound_id, 'failed', err.message || 'Unknown error');
    } catch (_) { /* ignore cleanup error */ }
    res.status(500).json({ error: err.message || 'Internal server error' });
  }
};

async function updateStatus(supabaseUrl, serviceKey, outboundId, status, errorMessage, messageId) {
  var body = { p_outbound_id: outboundId, p_status: status };
  if (errorMessage) body.p_error_message = errorMessage;
  if (messageId) body.p_message_id = messageId;

  await fetch(supabaseUrl + '/rest/v1/rpc/sys_update_email_status', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'apikey': serviceKey,
      'Authorization': 'Bearer ' + serviceKey
    },
    body: JSON.stringify(body)
  });
}

function buildEmailHtml(subject, bodyHtml, userName) {
  var name = userName || 'Valued Customer';
  bodyHtml = (bodyHtml || '').replace(/{{name}}/g, name).replace(/{{heading}}/g, subject);
  
  // If the body already contains a full HTML document, use it as-is
  var trimmed = bodyHtml.trim();
  if (trimmed.startsWith('<!DOCTYPE') || trimmed.startsWith('<html') || trimmed.startsWith('<style')) {
    return bodyHtml;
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
    + bodyHtml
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
