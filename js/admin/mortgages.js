// MeridianTrustRegion — Admin mortgages module
(async function () {
  const admin = await AdminAuth.requireAuth();
  if (!admin) return;
  renderAdminShell('Mortgages');

  let rows = [];

  async function load() {
    const el = document.getElementById('mortgages-table');
    el.innerHTML = '<div class="loading-block"><div class="spinner"></div><span>Loading mortgages...</span></div>';
    try {
      const res = await adminApi('admin_list_mortgages', { p_status: document.getElementById('f-status').value || null });
      rows = (res && res.rows) || [];
      render();
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load mortgages');
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  function actionButtons(m) {
    const b = [];
    if (m.status === 'pending' || m.status === 'under_review') {
      b.push('<button class="btn btn-success btn-sm" data-act="approved" data-id="' + m.id + '">Approve</button>');
      b.push('<button class="btn btn-danger btn-sm" data-act="rejected" data-id="' + m.id + '">Reject</button>');
    }
    if (m.status === 'approved') {
      b.push('<button class="btn btn-primary btn-sm" data-act="active" data-id="' + m.id + '">Disburse</button>');
    }
    if (m.status === 'active') {
      b.push('<button class="btn btn-outline btn-sm" data-act="completed" data-id="' + m.id + '">Mark completed</button>');
    }
    if (m.status !== 'completed' && m.status !== 'rejected' && m.status !== 'cancelled') {
      b.push('<button class="btn btn-ghost btn-sm" data-act="cancelled" data-id="' + m.id + '">Cancel</button>');
    }
    return '<div class="row-actions">' + b.join('') + '</div>';
  }

  function render() {
    const el = document.getElementById('mortgages-table');
    const search = document.getElementById('f-search').value.trim().toLowerCase();
    const list = search ? rows.filter(function (m) {
      return [m.reference, m.user_name, m.user_email, m.property_address].join(' ').toLowerCase().indexOf(search) !== -1;
    }) : rows;

    if (!list.length) { el.innerHTML = UI.emptyState('No mortgage applications'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Customer</th><th>Property</th><th>Loan</th><th>Rate / term</th><th>Monthly</th><th>Outstanding</th><th>Status</th><th>Actions</th></tr></thead><tbody>' +
      list.map(function (m) {
        return '<tr>' +
          '<td data-label="Reference"><span class="cell-main">' + UI.escapeHtml(m.reference) + '</span><div class="cell-sub">' + UI.formatDate(m.created_at) + '</div></td>' +
          '<td data-label="Customer">' + UI.escapeHtml(m.user_name || '') + '<div class="cell-sub">' + UI.escapeHtml(m.user_email || '') + '</div></td>' +
          '<td data-label="Property">' + UI.escapeHtml(m.property_address) + '</td>' +
          '<td data-label="Loan">' + UI.money(m.loan_amount, m.currency) + '</td>' +
          '<td data-label="Rate / term">' + Number(m.interest_rate).toFixed(2) + '%<div class="cell-sub">' + m.term_months + ' months</div></td>' +
          '<td data-label="Monthly">' + UI.money(m.monthly_payment, m.currency) + '</td>' +
          '<td data-label="Outstanding">' + UI.money(m.outstanding_balance, m.currency) + '</td>' +
          '<td data-label="Status">' + UI.badge(m.status) + '</td>' +
          '<td data-label="Actions">' + actionButtons(m) + '</td>' +
        '</tr>';
      }).join('') + '</tbody></table>';

    el.querySelectorAll('[data-act]').forEach(function (b) {
      b.addEventListener('click', function () {
        const id = b.getAttribute('data-id');
        const status = b.getAttribute('data-act');
        const row = rows.find(function (m) { return m.id === id; });
        updateStatus(row, status);
      });
    });
  }

  function promptNote(title, label) {
    return new Promise(function (resolve, reject) {
      const modal = UI.openModal(
        '<div class="field"><label>' + UI.escapeHtml(label) + '</label><textarea class="textarea" id="note-text" rows="3" placeholder="Optional note shown to the customer"></textarea></div>',
        { title: title, footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-ok>Continue</button>', dismissable: false }
      );
      modal.footer.querySelector('[data-ok]').addEventListener('click', function () {
        const note = modal.body.querySelector('#note-text').value.trim();
        modal.close();
        resolve(note || null);
      });
      modal.footer.querySelector('[data-cancel]').addEventListener('click', function () {
        modal.close();
        reject(new Error('CANCELLED'));
      });
    });
  }

  async function updateStatus(row, status) {
    if (!row) return;
    const labels = {
      approved: 'Approve this mortgage application?',
      rejected: 'Reject this mortgage application?',
      active: 'Disburse this mortgage? The loan amount will be credited to the customer\'s account and the mortgage becomes active.',
      completed: 'Mark this mortgage as completed?',
      cancelled: 'Cancel this mortgage?'
    };
    let note = null;
    try {
      note = await promptNote(labels[status] || 'Update mortgage', 'Admin note');
    } catch (e) {
      return;
    }
    try {
      await adminApi('admin_update_mortgage', { p_mortgage_id: row.id, p_status: status, p_admin_note: note });
      UI.toast('Mortgage updated.', 'success');
      await load();
    } catch (e) {
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  document.getElementById('f-status').addEventListener('change', load);
  document.getElementById('f-search').addEventListener('input', render);
  document.getElementById('btn-refresh').addEventListener('click', load);

  await load();
  PageLoader.hide();
})();
