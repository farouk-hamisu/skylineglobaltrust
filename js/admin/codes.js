// skylineglobaltrust — Admin verification & transaction codes
(async function () {
  const admin = await AdminAuth.requireAuth();
  if (!admin) return;
  renderAdminShell('Verification Codes');

  let users = [];
  let codes = [];
  let codeTypes = [];
  let searchTimer = null;

  const FALLBACK_CODE_TYPES = [
    { code: 'AAF', name: 'Account administration fee', description: 'A recurring or one-time account-level administration fee charged to the customer.' },
    { code: 'ACF', name: 'Account fee collected', description: 'An account-level fee that has been debited or collected from the customer.' },
    { code: 'ASF', name: 'Asset fee', description: 'A fee based on the value of assets held, often a percentage-based management charge.' },
    { code: 'PAF', name: 'Payment amount fee', description: 'A fee calculated on or tied to a payment amount.' },
    { code: 'PCF', name: 'Cash advance fee', description: 'A fee charged for a cash advance on a credit or charge card.' },
    { code: 'COT', name: 'Cost of Transfer', description: 'A fee charged for processing or completing a transfer.' },
    { code: 'IMF', name: 'International Money Financial Code', description: 'The final verification code required to complete an international transfer or withdrawal.' },
    { code: 'ITP', name: 'Internal Transfer Preliminary Code', description: 'The preliminary verification code required to initiate a transfer or withdrawal.' },
    { code: 'CTO', name: 'Cost of Transaction', description: 'A charge associated with processing or completing a transaction.' }
  ];

  function codeMeta(type) {
    const key = String(type || '').toUpperCase();
    return codeTypes.find(function (c) { return String(c.code).toUpperCase() === key; }) ||
      FALLBACK_CODE_TYPES.find(function (c) { return c.code === key; }) ||
      { code: key || 'CODE', name: key || 'Code', description: '' };
  }

  function codeTypeBadge(type) {
    const key = String(type || '').toLowerCase();
    const cls = key === 'itp' ? 'badge-info' : key === 'imf' ? 'badge-purple' : 'badge-pending';
    return '<span class="badge ' + cls + '">' + UI.escapeHtml(String(type || '').toUpperCase()) + '</span>';
  }

  async function loadCodeTypes() {
    try {
      const res = await adminApi('admin_list_transfer_codes', {});
      const rows = (res && res.rows) || [];
      codeTypes = rows.length ? rows : FALLBACK_CODE_TYPES.slice();
    } catch (e) {
      codeTypes = FALLBACK_CODE_TYPES.slice();
    }
    populateCodeTypeSelects();
  }

  function populateCodeTypeSelects() {
    const issueSel = document.getElementById('issue-type');
    const filterSel = document.getElementById('f-type');
    const issuedPrev = issueSel.value;
    const filterPrev = filterSel.value;

    issueSel.innerHTML = codeTypes.map(function (c) {
      return '<option value="' + UI.escapeHtml(String(c.code).toLowerCase()) + '">' +
        UI.escapeHtml(c.code) + ' — ' + UI.escapeHtml(c.name || c.code) + '</option>';
    }).join('');
    if (issuedPrev && codeTypes.some(function (c) { return String(c.code).toLowerCase() === issuedPrev; })) {
      issueSel.value = issuedPrev;
    }

    filterSel.innerHTML = '<option value="">All types</option>' + codeTypes.map(function (c) {
      return '<option value="' + UI.escapeHtml(String(c.code).toLowerCase()) + '">' +
        UI.escapeHtml(c.code) + ' — ' + UI.escapeHtml(c.name || c.code) + '</option>';
    }).join('');
    if (filterPrev && codeTypes.some(function (c) { return String(c.code).toLowerCase() === filterPrev; })) {
      filterSel.value = filterPrev;
    }
    updateTypeHint();
  }

  function updateTypeHint() {
    const hint = document.getElementById('issue-type-hint');
    const sel = document.getElementById('issue-type');
    if (!hint || !sel) return;
    const meta = codeMeta(sel.value);
    hint.textContent = meta.description || '';
  }

  // ---------- customers ----------
  async function loadUsers(search) {
    const sel = document.getElementById('issue-user');
    try {
      const res = await adminApi('admin_list_users', { p_search: search || '', p_limit: 100, p_offset: 0 });
      users = (res && res.rows) || [];
      const previous = sel.value;
      sel.innerHTML = '<option value="">Select a customer...</option>' + users.map(function (u) {
        return '<option value="' + u.id + '">' + UI.escapeHtml(u.full_name || u.email) + ' · ' + UI.escapeHtml(u.email) + '</option>';
      }).join('');
      if (previous && users.some(function (u) { return u.id === previous; })) sel.value = previous;
    } catch (e) {
      sel.innerHTML = '<option value="">Could not load customers</option>';
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  document.getElementById('issue-search').addEventListener('input', function () {
    const value = this.value;
    clearTimeout(searchTimer);
    searchTimer = setTimeout(function () { loadUsers(value); }, 350);
  });

  // ---------- issue ----------
  function showIssuedCode(res) {
    const meta = codeMeta(res.code_type);
    const typeLabel = String(res.code_type || meta.code || '').toUpperCase();
    const name = res.code_name || meta.name || '';
    const modal = UI.openModal(
      '<div class="text-center">' +
        '<div class="xflow-icon is-success">✓</div>' +
        '<h3 style="margin:0 0 6px">' + UI.escapeHtml(typeLabel) + ' code issued</h3>' +
        (name ? '<div class="text-sm text-muted" style="margin-bottom:6px">' + UI.escapeHtml(name) + '</div>' : '') +
        '<p class="text-muted" style="margin:0 0 12px">Share this code securely with the customer. It will not be shown again.</p>' +
        '<div class="xflow-codebox" style="justify-content:center">' +
          '<input type="text" class="input" id="issued-code" readonly value="' + UI.escapeHtml(res.code) + '" ' +
            'style="text-align:center;letter-spacing:5px;font-family:ui-monospace,monospace;font-size:22px;font-weight:700">' +
        '</div>' +
        '<div class="detail-grid" style="text-align:left;margin-top:16px">' +
          '<div class="detail-item"><div class="k">Customer</div><div class="v">' + UI.escapeHtml(res.user_email || '') + '</div></div>' +
          '<div class="detail-item"><div class="k">Code type</div><div class="v">' + UI.escapeHtml(typeLabel + ' — ' + name) + '</div></div>' +
          '<div class="detail-item"><div class="k">Expires</div><div class="v">' + UI.formatDateTime(res.expires_at) + '</div></div>' +
        '</div>' +
      '</div>',
      {
        title: 'Code issued',
        footer: '<button class="btn btn-outline" data-copy>Copy code</button><button class="btn btn-primary" data-done>Done</button>',
        dismissable: false
      }
    );
    modal.footer.querySelector('[data-copy]').addEventListener('click', async function () {
      const ok = await UI.copyText(res.code);
      UI.toast(ok ? 'Code copied.' : 'Could not copy automatically — select it manually.', ok ? 'success' : 'warning');
    });
    modal.footer.querySelector('[data-done]').addEventListener('click', function () {
      modal.close();
    });
  }

  document.getElementById('btn-issue').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('issue-error');
    err.textContent = '';
    const userId = document.getElementById('issue-user').value;
    const type = document.getElementById('issue-type').value;
    const ttl = Number(document.getElementById('issue-ttl').value);
    const attempts = Number(document.getElementById('issue-attempts').value);
    const uses = Number(document.getElementById('issue-uses').value);
    if (!userId) { err.textContent = 'Select a customer.'; return; }
    if (!ttl || ttl < 1) { err.textContent = 'Enter a valid expiry in minutes.'; return; }
    if (!attempts || attempts < 1) { err.textContent = 'Enter a valid number of attempts.'; return; }
    if (!uses || uses < 1) { err.textContent = 'Enter a valid number of uses.'; return; }

    btn.disabled = true;
    btn.textContent = 'Generating...';
    try {
      const res = await adminApi('admin_issue_transaction_code', {
        p_user_id: userId,
        p_code_type: type,
        p_ttl_minutes: ttl,
        p_max_attempts: attempts,
        p_max_uses: uses
      });
      showIssuedCode(res);
      UI.toast('Code issued.', 'success');
      await loadCodes();
    } catch (e) {
      err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Generate & Issue Code';
    }
  });

  // ---------- codes table ----------
  function codeStatus(row) {
    if (row.status === 'active' && row.is_expired) return 'expired';
    return row.status;
  }

  async function loadCodes() {
    const el = document.getElementById('codes-table');
    el.innerHTML = '<div class="loading-block"><div class="spinner"></div><span>Loading codes...</span></div>';
    try {
      const res = await adminApi('admin_list_transaction_codes', {
        p_code_type: document.getElementById('f-type').value || null,
        p_status: document.getElementById('f-status').value || null,
        p_search: document.getElementById('f-search').value.trim()
      });
      codes = (res && res.rows) || [];
      renderCodes();
      renderItp();
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load codes');
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  function renderCodes() {
    const el = document.getElementById('codes-table');
    if (!codes.length) { el.innerHTML = UI.emptyState('No codes issued yet'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Customer</th><th>Type</th><th>Code</th><th>Status</th><th>Attempts</th><th>Uses</th><th>Expires</th><th>Issued</th><th>Actions</th></tr></thead><tbody>' +
      codes.map(function (c) {
        const st = codeStatus(c);
        return '<tr>' +
          '<td data-label="Customer"><span class="cell-main">' + UI.escapeHtml(c.user_name || '') + '</span><div class="cell-sub">' + UI.escapeHtml(c.user_email || '') + '</div></td>' +
          '<td data-label="Type">' + codeTypeBadge(c.code_type) + '<div class="cell-sub">' + UI.escapeHtml(c.code_name || codeMeta(c.code_type).name || '') + '</div></td>' +
          '<td data-label="Code">' + UI.escapeHtml(c.code_prefix || '') + '</td>' +
          '<td data-label="Status">' + UI.badge(st) + '</td>' +
          '<td data-label="Attempts">' + c.attempts + ' / ' + c.max_attempts + '</td>' +
          '<td data-label="Uses">' + c.uses + ' / ' + c.max_uses + '</td>' +
          '<td data-label="Expires">' + UI.formatDateTime(c.expires_at) + '</td>' +
          '<td data-label="Issued">' + UI.formatDateTime(c.created_at) + '</td>' +
          '<td data-label="Actions"><div class="row-actions">' +
            (c.status === 'active' ? '<button class="row-action danger" data-revoke="' + c.id + '" title="Revoke">' + ICONS.close + '</button>' : '') +
            '<button class="row-action" data-regen="' + c.id + '" title="Regenerate">' + ICONS.swap + '</button>' +
          '</div></td>' +
        '</tr>';
      }).join('') + '</tbody></table>';

    el.querySelectorAll('[data-revoke]').forEach(function (b) {
      b.addEventListener('click', function () {
        const id = b.getAttribute('data-revoke');
        UI.confirmDialog('Revoke this code? The customer will no longer be able to use it.', async function () {
          try {
            await adminApi('admin_revoke_transaction_code', { p_code_id: id });
            UI.toast('Code revoked.', 'success');
            await loadCodes();
          } catch (e) { UI.toast(UI.apiErrorMessage(e), 'error'); }
        }, 'Revoke');
      });
    });

    el.querySelectorAll('[data-regen]').forEach(function (b) {
      b.addEventListener('click', function () {
        const id = b.getAttribute('data-regen');
        const row = codes.find(function (c) { return c.id === id; });
        if (!row) return;
        UI.confirmDialog('Generate a new ' + row.code_type.toUpperCase() + ' code for ' + (row.user_email || 'this customer') + '? The previous active code will be revoked.', async function () {
          try {
            const res = await adminApi('admin_issue_transaction_code', {
              p_user_id: row.user_id,
              p_code_type: row.code_type,
              p_ttl_minutes: 60,
              p_max_attempts: row.max_attempts || 5,
              p_max_uses: row.max_uses || 1
            });
            showIssuedCode(res);
            await loadCodes();
          } catch (e) { UI.toast(UI.apiErrorMessage(e), 'error'); }
        }, 'Regenerate');
      });
    });
  }

  function renderItp() {
    const el = document.getElementById('itp-table');
    const rows = codes.filter(function (c) {
      return c.code_type === 'itp' && c.status === 'active' && !c.is_expired;
    });
    if (!rows.length) { el.innerHTML = UI.emptyState('No active ITP codes'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Customer</th><th>Code</th><th>Stage</th><th>Expires</th></tr></thead><tbody>' +
      rows.map(function (c) {
        const validated = c.validated_at && c.validation_expires_at && new Date(c.validation_expires_at) > new Date();
        return '<tr>' +
          '<td data-label="Customer"><span class="cell-main">' + UI.escapeHtml(c.user_name || '') + '</span><div class="cell-sub">' + UI.escapeHtml(c.user_email || '') + '</div></td>' +
          '<td data-label="Code">' + UI.escapeHtml(c.code_prefix || '') + '</td>' +
          '<td data-label="Stage">' + (validated
            ? '<span class="badge badge-success">ITP verified</span><div class="cell-sub">Awaiting transfer submission</div>'
            : '<span class="badge badge-pending">Awaiting ITP entry</span>') + '</td>' +
          '<td data-label="Expires">' + UI.formatDateTime(c.expires_at) + '</td>' +
        '</tr>';
      }).join('') + '</tbody></table>';
  }

  // ---------- awaiting IMF ----------
  async function loadImfPending() {
    const el = document.getElementById('imf-table');
    el.innerHTML = '<div class="loading-block"><div class="spinner"></div><span>Loading held transfers...</span></div>';
    try {
      const res = await adminApi('admin_list_imf_pending');
      const rows = (res && res.rows) || [];
      if (!rows.length) { el.innerHTML = UI.emptyState('No transfers awaiting IMF'); return; }
      const TYPE = { local_transfer: 'Local transfer', withdrawal: 'Transfer', international_transfer: 'International', crypto_withdrawal: 'Crypto' };
      el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Customer</th><th>Type</th><th>Amount</th><th>Created</th></tr></thead><tbody>' +
        rows.map(function (r) {
          return '<tr>' +
            '<td data-label="Reference"><span class="cell-main">' + UI.escapeHtml(r.reference) + '</span></td>' +
            '<td data-label="Customer">' + UI.escapeHtml(r.user_name || '') + '<div class="cell-sub">' + UI.escapeHtml(r.user_email || '') + '</div></td>' +
            '<td data-label="Type">' + UI.escapeHtml(TYPE[r.transfer_type] || r.transfer_type) + '</td>' +
            '<td data-label="Amount">' + UI.money(r.amount, r.currency) + '</td>' +
            '<td data-label="Created">' + UI.formatDateTime(r.created_at) + '</td>' +
          '</tr>';
        }).join('') + '</tbody></table>';
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load held transfers');
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  // ---------- wiring ----------
  document.getElementById('f-search').addEventListener('input', function () {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(loadCodes, 300);
  });
  document.getElementById('issue-type').addEventListener('change', updateTypeHint);
  document.getElementById('f-type').addEventListener('change', loadCodes);
  document.getElementById('f-status').addEventListener('change', loadCodes);
  document.getElementById('btn-refresh').addEventListener('click', function () {
    loadCodes();
    loadImfPending();
  });

  await Promise.all([loadCodeTypes(), loadUsers('')]);
  await loadCodes();
  await loadImfPending();
  PageLoader.hide();
})();
