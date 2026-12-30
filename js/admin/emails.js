// skylineglobaltrust — Admin Email Management
(async function () {
  const admin = await AdminAuth.requireAuth();
  if (!admin) return;
  if (!AdminAuth.can('notifications.manage')) {
    document.getElementById('page-root').innerHTML = '<div class="card"><div class="empty-state"><div class="empty-icon">' + ICONS.lock + '</div><h3>You do not have permission to manage emails.</h3></div></div>';
    PageLoader.hide();
    return;
  }
  const headers = { icon: 'mail', label: 'Email Management', href: 'emails.html' };
  renderAdminShell('Email Management');

  const PAGE = 15;
  let historyPage = 1;
  let historyTotal = 0;
  let selectedCustomer = null;
  let selectedTemplate = null;
  let templates = [];
  let composerOpen = false;

  // ---------- Customer search ----------
  const customerSearch = document.getElementById('customer-search');
  const customerResults = document.getElementById('customer-results');
  const selectedCustomerEl = document.getElementById('selected-customer');
  let searchTimeout = null;

  customerSearch.addEventListener('input', function () {
    clearTimeout(searchTimeout);
    const q = this.value.trim();
    if (q.length < 2) { customerResults.innerHTML = '<div class="text-sm text-muted" style="padding:8px">Type at least 2 characters to search...</div>'; return; }
    searchTimeout = setTimeout(function () { searchCustomers(q); }, 300);
  });

  async function searchCustomers(q) {
    try {
      const res = await adminApi('admin_list_users', { p_search: q, p_limit: 20, p_offset: 0 });
      const rows = res.rows || [];
      if (!rows.length) { customerResults.innerHTML = '<div class="text-sm text-muted" style="padding:8px">No customers found.</div>'; return; }
      customerResults.innerHTML = rows.map(function (u) {
        return '<div class="template-card" data-cust-id="' + u.id + '" data-cust=\'' + JSON.stringify(u).replace(/'/g, '&#39;') + '\'>' +
          '<div style="display:flex;align-items:center;gap:8px">' +
            UI.avatar(u) +
            '<div><div style="font-weight:600;font-size:14px">' + UI.escapeHtml(u.full_name || '—') + '</div>' +
            '<div class="text-sm text-muted">' + UI.escapeHtml(u.email) + ' · ' + (u.display_currency || 'USD') + '</div></div>' +
          '</div></div>';
      }).join('');
      customerResults.querySelectorAll('[data-cust-id]').forEach(function (el) {
        el.addEventListener('click', function () {
          const id = el.getAttribute('data-cust-id');
          const raw = el.getAttribute('data-cust');
          const u = JSON.parse(raw.replace(/&#39;/g, "'"));
          selectCustomer(u);
        });
      });
    } catch (e) {
      customerResults.innerHTML = '<div class="text-sm text-muted" style="padding:8px;color:var(--danger)">Search failed.</div>';
    }
  }

  function selectCustomer(u) {
    selectedCustomer = u;
    customerResults.innerHTML = '';
    customerSearch.value = u.full_name ? (u.full_name + ' (' + u.email + ')') : u.email;
    selectedCustomerEl.style.display = 'block';
    selectedCustomerEl.innerHTML =
      '<div class="template-card active" style="cursor:default;display:flex;align-items:center;gap:10px">' +
        UI.avatar(u) +
        '<div class="grow"><div style="font-weight:600">' + UI.escapeHtml(u.full_name || u.email || 'Customer') + '</div>' +
        '<div class="text-sm text-muted">' + UI.escapeHtml(u.email) + '</div></div>' +
        '<button class="btn btn-ghost btn-xs" id="clear-customer">&times;</button>' +
      '</div>';
    document.getElementById('clear-customer').addEventListener('click', function () {
      selectedCustomer = null;
      selectedCustomerEl.style.display = 'none';
      customerSearch.value = '';
      updateSendState();
    });
    updateSendState();
  }

  // ---------- Templates ----------
  async function loadTemplates() {
    const grid = document.getElementById('template-grid');
    try {
      const res = await adminApi('admin_list_email_templates', {});
      templates = res.rows || [];
      if (!templates.length) {
        grid.innerHTML = '<div class="text-sm text-muted">No templates available.</div>';
        return;
      }
      grid.innerHTML = templates.map(function (t) {
        return '<div class="template-card" data-tpl-id="' + t.id + '" data-category="' + t.category + '">' +
          '<div style="font-weight:600;font-size:13px">' + UI.escapeHtml(t.name) + '</div>' +
          '<div class="text-xs text-muted" style="margin-top:2px">' + UI.escapeHtml(t.category) + ' · ' + UI.escapeHtml(t.subject.substring(0, 50)) + '</div>' +
        '</div>';
      }).join('');
      grid.querySelectorAll('[data-tpl-id]').forEach(function (el) {
        el.addEventListener('click', function () {
          const id = el.getAttribute('data-tpl-id');
          grid.querySelectorAll('.template-card').forEach(function (c) { c.classList.remove('active'); });
          el.classList.add('active');
          loadTemplate(id);
        });
      });
    } catch (e) {
      grid.innerHTML = '<div class="text-sm text-muted" style="color:var(--danger)">Could not load templates.</div>';
    }
  }

  function openComposer() {
    composerOpen = true;
    document.getElementById('composer-card').style.display = 'block';
  }

  async function loadTemplate(id) {
    try {
      const tpl = await adminApi('admin_get_email_template', { p_template_id: id });
      selectedTemplate = tpl;
      document.getElementById('email-subject').value = tpl.subject || '';
      document.getElementById('email-heading').value = tpl.heading || '';
      document.getElementById('email-body').value = tpl.body_html || '';
      openComposer();
      updatePreview();
      updateSendState();
    } catch (e) {
      UI.toast('Could not load template.', 'error');
    }
  }

  document.getElementById('btn-compose-new').addEventListener('click', function () {
    selectedTemplate = null;
    document.getElementById('template-grid').querySelectorAll('.template-card').forEach(function (c) { c.classList.remove('active'); });
    document.getElementById('email-subject').value = '';
    document.getElementById('email-heading').value = '';
    document.getElementById('email-body').value = '';
    openComposer();
    updatePreview();
    updateSendState();
  });

  // ---------- Format toolbar ----------
  document.querySelectorAll('[data-format]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      const fmt = btn.getAttribute('data-format');
      const textarea = document.getElementById('email-body');
      const start = textarea.selectionStart;
      const end = textarea.selectionEnd;
      const sel = textarea.value.substring(start, end);
      const tags = {
        bold: ['<strong>', '</strong>'],
        italic: ['<em>', '</em>'],
        underline: ['<u>', '</u>'],
        h2: ['<h2>', '</h2>'],
        p: ['<p>', '</p>'],
        link: ['<a href="https://">', '</a>'],
        ul: ['<ul><li>', '</li></ul>'],
        ol: ['<ol><li>', '</li></ol>']
      };
      const t = tags[fmt];
      if (!t) return;
      const wrapped = t[0] + (sel || 'text') + t[1];
      textarea.setRangeText(wrapped, start, end, 'end');
      textarea.focus();
    });
  });

  // ---------- Live preview + send-state ----------
  ['email-subject', 'email-heading', 'email-body'].forEach(function (id) {
    document.getElementById(id).addEventListener('input', function () {
      updatePreview();
      updateSendState();
    });
  });

  function updatePreview() {
    const subject = document.getElementById('email-subject').value.trim();
    const heading = document.getElementById('email-heading').value.trim();
    const body = document.getElementById('email-body').value.trim();
    const name = selectedCustomer ? (selectedCustomer.full_name || selectedCustomer.email || 'Valued Customer') : '{{name}}';

    if (!subject && !body) {
      document.getElementById('preview-card').style.display = 'none';
      return;
    }
    document.getElementById('preview-card').style.display = 'block';

    let html = body;
    if (!html.toLowerCase().includes('<!doctype') && !html.toLowerCase().includes('<html')) {
      html = '<div style="font-family:-apple-system,BlinkMacSystemFont,sans-serif;color:#1a2332;line-height:1.6;padding:16px">' +
        (heading ? '<h2 style="color:#0b1a33;margin:0 0 12px">' + heading.replace(/{{name}}/g, name) + '</h2>' : '') +
        '<p>' + (body.replace(/{{name}}/g, name).replace(/\n/g, '<br>')) + '</p></div>';
    } else {
      html = html.replace(/{{name}}/g, name).replace(/{{heading}}/g, heading || subject);
    }

    document.getElementById('email-preview').innerHTML = html;
  }

  // ---------- Send ----------
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  let isSending = false;

  document.getElementById('btn-send').addEventListener('click', sendEmail);

  function setSending(sending) {
    isSending = sending;
    const btn = document.getElementById('btn-send');
    if (sending) {
      btn.disabled = true;
      btn.innerHTML = '<span class="spinner" style="width:14px;height:14px;border-width:2px;vertical-align:-2px;margin-right:6px"></span>Sending...';
    } else {
      btn.innerHTML = '✉ Send Email';
      updateSendState();
    }
  }

  function emailErrorMessage(e) {
    const msg = (e && e.message) ? String(e.message).split('\n')[0].trim() : 'Failed to send email';
    // RPC errors arrive as bare uppercase codes (e.g. SUBJECT_REQUIRED); map
    // those to friendly text. Server/Resend messages are shown verbatim.
    if (/^[A-Z][A-Z0-9_]*$/.test(msg)) return UI.apiErrorMessage(e);
    return msg;
  }

  function resetComposer() {
    selectedCustomer = null;
    selectedTemplate = null;
    customerSearch.value = '';
    customerResults.innerHTML = '';
    selectedCustomerEl.style.display = 'none';
    document.querySelectorAll('#template-grid .template-card').forEach(function (c) { c.classList.remove('active'); });
    document.getElementById('email-subject').value = '';
    document.getElementById('email-heading').value = '';
    document.getElementById('email-body').value = '';
    composerOpen = false;
    document.getElementById('composer-card').style.display = 'none';
    document.getElementById('preview-card').style.display = 'none';
    document.getElementById('send-error').textContent = '';
    updateSendState();
  }

  async function sendEmail() {
    if (isSending) return;

    const errEl = document.getElementById('send-error');
    errEl.textContent = '';

    if (!selectedCustomer) { errEl.textContent = 'Please select a customer first.'; return; }
    const email = String(selectedCustomer.email || '').trim();
    if (!EMAIL_RE.test(email)) {
      errEl.textContent = 'The selected customer does not have a valid email address.';
      return;
    }

    const subject = document.getElementById('email-subject').value.trim();
    const heading = document.getElementById('email-heading').value.trim();
    const body = document.getElementById('email-body').value.trim();
    if (!subject) { errEl.textContent = 'Please enter an email subject.'; return; }
    if (subject.length > 200) { errEl.textContent = 'The subject is too long (maximum 200 characters).'; return; }
    if (body.length < 10) { errEl.textContent = 'Email body is too short. Please add more content.'; return; }

    // Resolve template placeholders with this customer's details so edited
    // templates and dynamic content render correctly.
    const name = selectedCustomer.full_name || 'Valued Customer';
    let headingValue = heading;
    if (!headingValue || headingValue.indexOf('{{heading}}') !== -1) {
      // If the admin left the placeholder untouched, fall back to the template
      // name, then to the subject with placeholders/separators stripped.
      if (selectedTemplate && selectedTemplate.name) {
        headingValue = selectedTemplate.name;
      } else {
        headingValue = subject
          .replace(/{{name}}/g, name)
          .replace(/{{heading}}/g, '')
          .replace(/[\s—–|-]+$/, '')
          .trim();
      }
      if (!headingValue) headingValue = 'Notification';
    }
    const resolvedSubject = subject
      .replace(/{{name}}/g, name)
      .replace(/{{heading}}/g, headingValue);
    const resolvedBody = body
      .replace(/{{name}}/g, name)
      .replace(/{{heading}}/g, headingValue);

    setSending(true);

    try {
      // 1. Create the outbound record via the admin RPC.
      const outbound = await adminApi('admin_send_email', {
        p_user_id: selectedCustomer.id,
        p_subject: resolvedSubject,
        p_body_html: resolvedBody,
        p_template_id: selectedTemplate ? selectedTemplate.id : null
      });

      if (!outbound || !outbound.id) {
        throw new Error('Could not create the email record. Please try again.');
      }

      // 2. Send through the Vercel API (which calls Resend).
      let sendRes;
      let sendData;
      try {
        sendRes = await fetch('/api/send-email', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            admin_token: AdminAuth.token,
            outbound_id: outbound.id,
            user_email: outbound.user_email,
            subject: outbound.subject,
            body_html: resolvedBody,
            user_name: outbound.user_name
          })
        });
        const text = await sendRes.text();
        try {
          sendData = text ? JSON.parse(text) : {};
        } catch (_) {
          sendData = { error: text || ('Email service returned HTTP ' + sendRes.status) };
        }
      } catch (netErr) {
        throw new Error('Could not reach the email service. Check your connection and try again.');
      }

      if (sendRes.ok && sendData && sendData.success) {
        UI.toast('Email sent to ' + outbound.user_email, 'success');
        resetComposer();
        historyPage = 1;
        loadHistory();
        return;
      }

      throw new Error((sendData && sendData.error) || ('Email sending failed (HTTP ' + sendRes.status + ')'));
    } catch (e) {
      const msg = emailErrorMessage(e);
      errEl.textContent = msg;
      UI.toast(msg, 'error');
    } finally {
      setSending(false);
    }
  }

  function updateSendState() {
    const sendCard = document.getElementById('send-card');

    // The send card stays visible whenever the composer is open, so admins can
    // always see the Send Email button (disabled until the form is valid).
    if (!composerOpen) {
      sendCard.style.display = 'none';
      return;
    }
    sendCard.style.display = 'block';

    const subject = document.getElementById('email-subject').value.trim();
    const body = document.getElementById('email-body').value.trim();
    const email = selectedCustomer ? String(selectedCustomer.email || '').trim() : '';
    const emailOk = EMAIL_RE.test(email);
    const ready = !!selectedCustomer && emailOk && subject.length > 0 && body.length >= 10;

    const label = document.getElementById('send-label');
    const details = document.getElementById('send-details');

    if (selectedCustomer) {
      label.textContent = 'Send to: ' + (selectedCustomer.full_name || email || 'customer');
      const bits = [];
      if (email) bits.push(email);
      if (subject) bits.push('"' + subject.substring(0, 60) + '"');
      details.textContent = bits.join(' · ');
    } else {
      label.textContent = 'Select a customer to send';
      details.textContent = 'Choose a recipient in section 1 above to enable sending.';
    }

    const btn = document.getElementById('btn-send');
    if (isSending) {
      btn.disabled = true;
    } else {
      btn.disabled = !ready;
      btn.innerHTML = '✉ Send Email';
    }
  }

  document.getElementById('btn-test-preview').addEventListener('click', function () {
    const preview = document.getElementById('email-preview');
    const w = window.open('', '_blank', 'width=700,height=600');
    w.document.write(
      '<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
      '<title>Email Preview</title>' +
      '<base target="_blank">' +
      '</head><body style="margin:0;background:#f4f6fb;padding:30px 16px;font-family:-apple-system,BlinkMacSystemFont,sans-serif">' +
      '<div style="max-width:600px;margin:0 auto">' +
      preview.innerHTML +
      '</div></body></html>'
    );
    w.document.close();
  });

  // ---------- History ----------
  async function loadHistory() {
    const el = document.getElementById('history-table');
    el.innerHTML = '<div class="loading-block"><div class="spinner"></div><span>Loading history...</span></div>';
    try {
      const search = document.getElementById('h-search').value.trim();
      const status = document.getElementById('h-status').value || null;
      const res = await adminApi('admin_list_email_outbound', {
        p_search: search, p_status: status, p_limit: PAGE, p_offset: (historyPage - 1) * PAGE
      });
      historyTotal = res.total || 0;
      renderHistory(res.rows || []);
      renderPagination();
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load history');
    }
  }

  function renderHistory(rows) {
    const el = document.getElementById('history-table');
    if (!rows.length) { el.innerHTML = UI.emptyState('No email history'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Recipient</th><th>Subject</th><th>Status</th><th>Sent By</th><th>Date</th></tr></thead><tbody>' +
      rows.map(function (e) {
        const dot = '<span class="status-dot ' + e.status + '"></span>';
        return '<tr><td data-label="Recipient"><div class="cell-main">' + UI.escapeHtml(e.user_name || '—') + '</div><div class="cell-sub">' + UI.escapeHtml(e.user_email) + '</div></td>' +
          '<td data-label="Subject">' + UI.escapeHtml(e.subject) + '</td>' +
          '<td data-label="Status">' + (e.status === 'failed' && e.error_message
            ? dot + UI.badge(e.status) + '<div class="text-xs text-muted" style="margin-top:2px">' + UI.escapeHtml(e.error_message.substring(0, 60)) + '</div>'
            : dot + UI.badge(e.status)) + '</td>' +
          '<td data-label="Sent By">' + UI.escapeHtml(e.admin_name || '—') + '</td>' +
          '<td data-label="Date">' + UI.formatDateTime(e.created_at) + '</td></tr>';
      }).join('') + '</tbody></table>';
  }

  function renderPagination() {
    const pages = Math.max(1, Math.ceil(historyTotal / PAGE));
    const el = document.getElementById('pagination');
    let html = '<button data-p="' + (historyPage - 1) + '" ' + (historyPage <= 1 ? 'disabled' : '') + '>‹</button>';
    for (let i = 1; i <= pages; i++) {
      html += '<button data-p="' + i + '" class="' + (i === historyPage ? 'active' : '') + '">' + i + '</button>';
    }
    html += '<button data-p="' + (historyPage + 1) + '" ' + (historyPage >= pages ? 'disabled' : '') + '>›</button>';
    el.innerHTML = html;
    el.querySelectorAll('button[data-p]').forEach(function (b) {
      b.addEventListener('click', function () { historyPage = Number(b.getAttribute('data-p')); loadHistory(); });
    });
  }

  // ---------- Category filter for templates ----------
  document.getElementById('f-category').addEventListener('change', function () {
    const cat = this.value;
    document.querySelectorAll('#template-grid .template-card').forEach(function (el) {
      if (!cat || el.getAttribute('data-category') === cat) {
        el.style.display = '';
      } else {
        el.style.display = 'none';
      }
    });
  });

  // ---------- History search ----------
  document.getElementById('h-search').addEventListener('input', function () { historyPage = 1; loadHistory(); });
  document.getElementById('h-status').addEventListener('change', function () { historyPage = 1; loadHistory(); });

  // ---------- Init ----------
  await Promise.all([loadTemplates(), loadHistory()]);
  // Show search hint and initial send-state
  customerResults.innerHTML = '<div class="text-sm text-muted" style="padding:8px">Type at least 2 characters to search for a customer...</div>';
  updateSendState();
  PageLoader.hide();
})();
