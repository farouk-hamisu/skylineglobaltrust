// skylineglobaltrust — Admin transactions module
(async function () {
  const admin = await AdminAuth.requireAuth();
  if (!admin) return;
  renderAdminShell('Transactions');

  const PAGE = 12;
  let page = 1;

  const STATUSES = ['pending', 'awaiting_admin_verification', 'awaiting_imf_verification', 'processing', 'completed', 'failed', 'cancelled', 'rejected', 'reversed'];
  const TYPES = [
    'deposit', 'withdrawal', 'local_transfer', 'international_transfer', 'currency_swap',
    'loan_disbursement', 'loan_repayment', 'fee', 'interest', 'reversal', 'adjustment',
    'bill_payment', 'cd_deposit', 'cd_redemption', 'savings_transfer', 'savings_withdrawal',
    'mortgage_disbursement', 'mortgage_payment'
  ];

  let TRANSFER_CODES = [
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

  function fill() {
    document.getElementById('f-status').innerHTML = '<option value="">All statuses</option>' + STATUSES.map(function (s) { return '<option value="' + s + '">' + UI.typeLabel(s) + '</option>'; }).join('');
    document.getElementById('f-type').innerHTML = '<option value="">All types</option>' + TYPES.map(function (t) { return '<option value="' + t + '">' + UI.typeLabel(t) + '</option>'; }).join('');
  }

  async function loadTransferCodes() {
    try {
      const res = await adminApi('admin_list_transfer_codes', {});
      if (res && res.rows && res.rows.length) TRANSFER_CODES = res.rows;
    } catch (e) { /* fall back to built-in catalog */ }
  }

  function codeOptions(selected) {
    const cur = String(selected || '').toUpperCase();
    return '<option value="">None</option>' + TRANSFER_CODES.map(function (c) {
      return '<option value="' + UI.escapeHtml(c.code) + '"' + (c.code === cur ? ' selected' : '') + '>' +
        UI.escapeHtml(c.code) + ' — ' + UI.escapeHtml(c.name || c.code) + '</option>';
    }).join('');
  }

  function codeHint(code) {
    const item = TRANSFER_CODES.find(function (c) { return c.code === String(code || '').toUpperCase(); });
    return item ? (item.description || item.name || '') : 'Select a transfer/transaction code if one applies.';
  }

  function bindCodeHint(selectId, hintId) {
    const sel = document.getElementById(selectId);
    const hint = document.getElementById(hintId);
    if (!sel || !hint) return;
    const refresh = function () { hint.textContent = codeHint(sel.value); };
    sel.addEventListener('change', refresh);
    refresh();
  }

  async function load() {
    const el = document.getElementById('tx-table');
    el.innerHTML = '<div class="loading-block"><div class="spinner"></div><span>Loading transactions...</span></div>';
    try {
      const res = await adminApi('admin_list_transactions', {
        p_search: document.getElementById('f-search').value.trim(),
        p_status: document.getElementById('f-status').value || null,
        p_type: document.getElementById('f-type').value || null,
        p_currency: document.getElementById('f-currency').value || null,
        p_limit: PAGE, p_offset: (page - 1) * PAGE
      });
      render(res.rows || []);
      renderPagination(res.total || 0);
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load transactions');
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  function render(rows) {
    const el = document.getElementById('tx-table');
    if (!rows.length) { el.innerHTML = UI.emptyState('No transactions found'); return; }
    el.innerHTML = '<table class="table mobile-cards">' +
      '<thead><tr><th>Reference</th><th>User</th><th>Type</th><th>Code</th><th>Direction</th><th>Amount</th><th>Status</th><th>Date</th><th>Actions</th></tr></thead><tbody>' +
      rows.map(function (t) {
        const codeItem = TRANSFER_CODES.find(function (c) { return c.code === t.transfer_code; });
        return '<tr><td data-label="Reference"><span class="cell-main">' + UI.escapeHtml(t.reference) + '</span></td>' +
          '<td data-label="User">' + UI.escapeHtml(t.user_email || t.user_name || '—') + '</td>' +
          '<td data-label="Type">' + UI.typeLabel(t.type) + '</td>' +
          '<td data-label="Code">' + (t.transfer_code ? '<span class="badge badge-info" title="' + UI.escapeHtml(codeItem ? codeItem.description : '') + '">' + UI.escapeHtml(t.transfer_code) + '</span>' : '—') + '</td>' +
          '<td data-label="Direction">' + UI.escapeHtml(t.direction) + '</td>' +
          '<td data-label="Amount" class="' + (t.direction === 'credit' ? 'amount-credit' : 'amount-debit') + '">' + UI.money(t.amount, t.currency) + '</td>' +
          '<td data-label="Status">' + UI.badge(t.status) + '</td>' +
          '<td data-label="Date">' + UI.formatDateTime(t.created_at) + '</td>' +
          '<td data-label="Actions"><div class="row-actions">' +
            '<button class="row-action" data-view="' + t.id + '" title="View">' + ICONS.eye + '</button>' +
            '<button class="row-action" data-edit="' + t.id + '" title="Edit">' + ICONS.edit + '</button>' +
            (t.status === 'completed'
              ? '<button class="row-action danger" data-reverse="' + t.id + '" title="Reverse">' + ICONS.arrowDown + '</button>'
              : '<button class="row-action" data-status="' + t.id + '" title="Update status">' + ICONS.check + '</button>') +
          '</div></td></tr>';
      }).join('') +
      '</tbody></table>';

    el.querySelectorAll('[data-view]').forEach(function (b) {
      b.addEventListener('click', function () {
        const t = rows.find(function (x) { return x.id === b.getAttribute('data-view'); });
        const codeItem = TRANSFER_CODES.find(function (c) { return c.code === t.transfer_code; });
        UI.openModal(
          '<div class="detail-grid">' +
            '<div class="detail-item"><div class="k">Reference</div><div class="v">' + UI.escapeHtml(t.reference) + '</div></div>' +
            '<div class="detail-item"><div class="k">Status</div><div class="v">' + UI.badge(t.status) + '</div></div>' +
            '<div class="detail-item"><div class="k">User</div><div class="v">' + UI.escapeHtml(t.user_email || '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Type</div><div class="v">' + UI.typeLabel(t.type) + '</div></div>' +
            '<div class="detail-item"><div class="k">Transfer code</div><div class="v">' + (t.transfer_code ? UI.escapeHtml(t.transfer_code + ' — ' + (codeItem ? codeItem.name : t.transfer_code)) : '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Code description</div><div class="v">' + UI.escapeHtml(codeItem ? codeItem.description : '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Amount</div><div class="v">' + UI.money(t.amount, t.currency) + '</div></div>' +
            '<div class="detail-item"><div class="k">Fee</div><div class="v">' + UI.money(t.fee || 0, t.currency) + '</div></div>' +
            '<div class="detail-item"><div class="k">Sender</div><div class="v">' + UI.escapeHtml(t.sender || '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Recipient</div><div class="v">' + UI.escapeHtml(t.recipient || '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Description</div><div class="v">' + UI.escapeHtml(t.description || '—') + '</div></div>' +
            '<div class="detail-item"><div class="k">Created</div><div class="v">' + UI.formatDateTime(t.created_at) + '</div></div>' +
          '</div>',
          { title: 'Transaction Details' }
        );
      });
    });
    el.querySelectorAll('[data-edit]').forEach(function (b) {
      b.addEventListener('click', function () {
        const t = rows.find(function (x) { return x.id === b.getAttribute('data-edit'); });
        editTx(t);
      });
    });
    el.querySelectorAll('[data-status]').forEach(function (b) {
      b.addEventListener('click', function () {
        const t = rows.find(function (x) { return x.id === b.getAttribute('data-status'); });
        updateStatus(t);
      });
    });
    el.querySelectorAll('[data-reverse]').forEach(function (b) {
      b.addEventListener('click', function () {
        const id = b.getAttribute('data-reverse');
        UI.confirmDialog('Reverse this transaction? The funds will be returned to the customer\'s account and an audit entry created.', async function () {
          try {
            await adminApi('admin_reverse_transaction', { p_tx_id: id });
            UI.toast('Transaction reversed.', 'success');
            load();
          } catch (e) { UI.toast(UI.apiErrorMessage(e), 'error'); }
        }, 'Reverse');
      });
    });
  }

  function toLocalInput(iso) {
    const d = new Date(iso);
    if (isNaN(d.getTime())) return '';
    const p = function (n) { return (n < 10 ? '0' : '') + n; };
    return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + 'T' + p(d.getHours()) + ':' + p(d.getMinutes());
  }

  function editTx(t) {
    const currencies = ['USD', 'EUR', 'GBP', 'NGN', 'CAD'];
    if (t.currency && currencies.indexOf(t.currency) === -1) currencies.push(t.currency);
    const typeList = TYPES.slice();
    if (t.type && typeList.indexOf(t.type) === -1) typeList.push(t.type);
    const statusList = STATUSES.slice();
    if (t.status && statusList.indexOf(t.status) === -1) statusList.push(t.status);
    const modal = UI.openModal(
      '<div class="field"><label>Reference</label><input class="input" id="e-ref" value="' + UI.escapeHtml(t.reference) + '"></div>' +
      '<div class="field"><label>Type</label><select class="select" id="e-type">' +
        typeList.map(function (x) { return '<option value="' + x + '"' + (x === t.type ? ' selected' : '') + '>' + UI.typeLabel(x) + '</option>'; }).join('') +
      '</select></div>' +
      '<div class="field"><label>Direction</label><select class="select" id="e-direction">' +
        '<option value="credit"' + (t.direction === 'credit' ? ' selected' : '') + '>Credit</option>' +
        '<option value="debit"' + (t.direction === 'debit' ? ' selected' : '') + '>Debit</option>' +
      '</select></div>' +
      '<div class="field"><label>Transfer / transaction code</label><select class="select" id="e-code">' + codeOptions(t.transfer_code) + '</select>' +
        '<div class="hint" id="e-code-hint" style="margin-top:4px"></div></div>' +
      '<div class="field"><label>Amount</label><input type="number" class="input" id="e-amount" min="0.01" step="0.01" value="' + t.amount + '"></div>' +
      '<div class="field"><label>Currency</label><select class="select" id="e-currency">' +
        currencies.map(function (c) { return '<option value="' + c + '"' + (c === t.currency ? ' selected' : '') + '>' + c + '</option>'; }).join('') +
      '</select></div>' +
      '<div class="field"><label>Fee</label><input type="number" class="input" id="e-fee" min="0" step="0.01" value="' + (t.fee || 0) + '"></div>' +
      '<div class="field"><label>Status</label><select class="select" id="e-status">' +
        statusList.map(function (s) { return '<option value="' + s + '"' + (s === t.status ? ' selected' : '') + '>' + UI.typeLabel(s) + '</option>'; }).join('') +
      '</select></div>' +
      '<div class="field"><label>Transaction date &amp; time</label><input type="datetime-local" class="input" id="e-time" value="' + toLocalInput(t.created_at) + '"></div>' +
      '<div class="field"><label>Sender</label><input class="input" id="e-sender" value="' + UI.escapeHtml(t.sender || '') + '"></div>' +
      '<div class="field"><label>Recipient</label><input class="input" id="e-recipient" value="' + UI.escapeHtml(t.recipient || '') + '"></div>' +
      '<div class="field"><label>Purpose / description</label><input class="input" id="e-desc" value="' + UI.escapeHtml(t.description || '') + '"></div>' +
      '<div class="form-error" id="e-error"></div>',
      { title: 'Edit Transaction — ' + UI.escapeHtml(t.reference), footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-save>Save changes</button>' }
    );
    bindCodeHint('e-code', 'e-code-hint');
    modal.footer.querySelector('[data-cancel]').addEventListener('click', modal.close);
    modal.footer.querySelector('[data-save]').addEventListener('click', async function () {
      const saveBtn = this;
      if (saveBtn.disabled) return;
      const err = document.getElementById('e-error');
      err.textContent = '';
      const reference = document.getElementById('e-ref').value.trim();
      const amount = Number(document.getElementById('e-amount').value);
      const fee = Number(document.getElementById('e-fee').value);
      const time = document.getElementById('e-time').value;
      if (!reference) { err.textContent = 'Reference is required.'; return; }
      if (!amount || amount <= 0) { err.textContent = 'Enter a valid amount.'; return; }
      if (isNaN(fee) || fee < 0) { err.textContent = 'Fee cannot be negative.'; return; }
      if (!time) { err.textContent = 'Transaction date and time is required.'; return; }
      const when = new Date(time);
      if (isNaN(when.getTime())) { err.textContent = 'Enter a valid date and time.'; return; }
      saveBtn.disabled = true;
      saveBtn.textContent = 'Saving...';
      try {
        await adminApi('admin_update_transaction', {
          p_tx_id: t.id,
          p_fields: {
            reference: reference,
            type: document.getElementById('e-type').value,
            direction: document.getElementById('e-direction').value,
            transfer_code: document.getElementById('e-code').value || null,
            amount: amount,
            currency: document.getElementById('e-currency').value,
            fee: fee,
            status: document.getElementById('e-status').value,
            created_at: when.toISOString(),
            sender: document.getElementById('e-sender').value.trim() || null,
            recipient: document.getElementById('e-recipient').value.trim() || null,
            description: document.getElementById('e-desc').value.trim() || null
          }
        });
        UI.toast('Transaction updated.', 'success');
        modal.close();
        load();
      } catch (e) {
        saveBtn.disabled = false;
        saveBtn.textContent = 'Save changes';
        err.textContent = UI.apiErrorMessage(e);
      }
    });
  }

  function updateStatus(t) {
    const modal = UI.openModal(
      '<div class="field"><label>New status</label><select class="select" id="st-status">' +
        STATUSES.map(function (s) { return '<option value="' + s + '"' + (s === t.status ? ' selected' : '') + '>' + UI.typeLabel(s) + '</option>'; }).join('') +
      '</select></div><div class="form-error" id="st-error"></div>',
      { title: 'Update Status — ' + t.reference, footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-save>Update</button>' }
    );
    modal.footer.querySelector('[data-cancel]').addEventListener('click', modal.close);
    modal.footer.querySelector('[data-save]').addEventListener('click', async function () {
      const btn = this;
      if (btn.disabled) return;
      btn.disabled = true;
      try {
        await adminApi('admin_update_transaction_status', { p_tx_id: t.id, p_status: document.getElementById('st-status').value });
        UI.toast('Status updated.', 'success');
        modal.close();
        load();
      } catch (e) {
        btn.disabled = false;
        document.getElementById('st-error').textContent = UI.apiErrorMessage(e);
      }
    });
  }

  function renderPagination(total) {
    const pages = Math.max(1, Math.ceil(total / PAGE));
    const el = document.getElementById('pagination');
    let html = '<button data-p="' + (page - 1) + '" ' + (page <= 1 ? 'disabled' : '') + '>‹</button>';
    for (let i = 1; i <= pages; i++) html += '<button data-p="' + i + '" class="' + (i === page ? 'active' : '') + '">' + i + '</button>';
    html += '<button data-p="' + (page + 1) + '" ' + (page >= pages ? 'disabled' : '') + '>›</button>';
    el.innerHTML = html;
    el.querySelectorAll('button[data-p]').forEach(function (b) {
      b.addEventListener('click', function () { page = Number(b.getAttribute('data-p')); load(); });
    });
  }

  document.getElementById('btn-create').addEventListener('click', function () {
    const modal = UI.openModal(
      '<div class="field"><label>Customer email</label><input type="email" class="input" id="t-email" placeholder="customer@example.com"></div>' +
      '<div class="field"><label>Type</label><select class="select" id="t-type">' + TYPES.map(function (t) { return '<option value="' + t + '">' + UI.typeLabel(t) + '</option>'; }).join('') + '</select></div>' +
      '<div class="field"><label>Direction</label><select class="select" id="t-direction"><option value="credit">Credit</option><option value="debit">Debit</option></select></div>' +
      '<div class="field"><label>Transfer / transaction code</label><select class="select" id="t-code">' + codeOptions('') + '</select>' +
        '<div class="hint" id="t-code-hint" style="margin-top:4px"></div></div>' +
      '<div class="field"><label>Amount</label><input type="number" class="input" id="t-amount" min="0.01" step="0.01"></div>' +
      '<div class="field"><label>Description</label><input type="text" class="input" id="t-desc"></div>' +
      '<div class="form-error" id="t-error"></div>',
      { title: 'Create Transaction', footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-save>Create</button>' }
    );
    bindCodeHint('t-code', 't-code-hint');
    modal.footer.querySelector('[data-cancel]').addEventListener('click', modal.close);
    modal.footer.querySelector('[data-save]').addEventListener('click', async function () {
      const saveBtn = this;
      if (saveBtn.disabled) return;
      const err = document.getElementById('t-error');
      err.textContent = '';
      const email = document.getElementById('t-email').value.trim();
      const amount = Number(document.getElementById('t-amount').value);
      if (!email) { err.textContent = 'Customer email is required.'; return; }
      if (!amount || amount <= 0) { err.textContent = 'Enter a valid amount.'; return; }
      saveBtn.disabled = true;
      saveBtn.textContent = 'Creating...';
      try {
        const user = await adminApi('admin_list_users', { p_search: email, p_limit: 1, p_offset: 0 });
        if (!user.rows.length) { throw new Error('No customer found.'); }
        const uid = user.rows[0].id;
        // Auto-detect user's default account (first active account) to determine currency
        const acc = await adminApi('admin_list_accounts', { p_search: email, p_status: 'active', p_limit: 1, p_offset: 0 });
        if (!acc.rows.length) { throw new Error('No active account found for this customer.'); }
        await adminApi('admin_create_transaction', {
          p_user_id: uid,
          p_account_id: acc.rows[0].id,
          p_type: document.getElementById('t-type').value,
          p_direction: document.getElementById('t-direction').value,
          p_amount: amount,
          p_currency: acc.rows[0].currency,
          p_transfer_code: document.getElementById('t-code').value || null,
          p_description: document.getElementById('t-desc').value.trim() || null
        });
        UI.toast('Transaction created.', 'success');
        modal.close();
        load();
      } catch (e) {
        saveBtn.disabled = false;
        saveBtn.textContent = 'Create';
        err.textContent = UI.apiErrorMessage(e);
      }
    });
  });

  ['f-search', 'f-status', 'f-type', 'f-currency'].forEach(function (id) {
    const el = document.getElementById(id);
    el.addEventListener('input', function () { page = 1; load(); });
    el.addEventListener('change', function () { page = 1; load(); });
  });

  fill();
  await loadTransferCodes();
  await load();
  PageLoader.hide();
})();
