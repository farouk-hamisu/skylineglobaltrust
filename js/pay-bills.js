// MeridianTrustRegion — Pay Bills module
(async function () {
  await AppShell.init({ title: 'Pay Bills' });
  const user = Auth.user;

  const state = { accounts: [], balances: {}, payees: [] };

  function setCurrencyTag(currency) {
    const el = document.getElementById('bp-currency-tag');
    el.textContent = (APP_CONFIG.currencySymbols[currency] || currency);
    el.dataset.cur = currency;
  }

  function currentAccount() {
    const id = document.getElementById('bp-account').value;
    return state.accounts.find(function (a) { return a.id === id; });
  }

  async function loadAccounts() {
    const { data, error } = await SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active').order('created_at');
    if (error) throw error;
    state.accounts = data || [];
    const sel = document.getElementById('bp-account');
    sel.innerHTML = state.accounts.map(function (a) {
      return '<option value="' + a.id + '">' + UI.escapeHtml(a.account_name) + ' · ' + UI.escapeHtml(a.account_number) + ' (' + UI.escapeHtml(a.currency) + ')</option>';
    }).join('');
    if (state.accounts.length) {
      const bal = await SB.from('account_balances').select('*').in('account_id', state.accounts.map(function (a) { return a.id; }));
      (bal.data || []).forEach(function (b) { state.balances[b.account_id] = b; });
      setCurrencyTag(state.accounts[0].currency);
      updateBalance();
    }
  }

  function updateBalance() {
    const acc = currentAccount();
    const b = acc ? state.balances[acc.id] : null;
    document.getElementById('bp-balance').textContent = acc && b
      ? 'Available balance: ' + UI.money(b.available_balance, acc.currency)
      : 'Available balance: —';
    if (acc) setCurrencyTag(acc.currency);
  }

  async function loadPayees() {
    const { data, error } = await SB.from('bill_payees').select('*').eq('user_id', user.id).order('created_at', { ascending: false });
    if (error) throw error;
    state.payees = data || [];

    const sel = document.getElementById('bp-payee');
    sel.innerHTML = '<option value="">Enter a new payee</option>' + state.payees.map(function (p) {
      return '<option value="' + p.id + '">' + UI.escapeHtml(p.name) + ' · ' + UI.escapeHtml(UI.typeLabel(p.category)) + '</option>';
    }).join('');

    const list = document.getElementById('bp-payees');
    if (!state.payees.length) { list.innerHTML = UI.emptyState('No saved payees yet'); return; }
    list.innerHTML = '<div class="tx-list">' + state.payees.map(function (p) {
      return '<div class="tx-item">' +
        '<div class="tx-icon">' + ICONS.deposits + '</div>' +
        '<div class="tx-info" style="min-width:0"><div class="tx-title">' + UI.escapeHtml(p.name) + '</div>' +
        '<div class="tx-sub">' + UI.escapeHtml(UI.typeLabel(p.category)) + (p.account_number ? ' · ' + UI.escapeHtml(p.account_number) : '') + '</div></div>' +
        '<button class="row-action danger" data-del-payee="' + p.id + '" title="Remove payee">' + ICONS.trash + '</button>' +
      '</div>';
    }).join('') + '</div>';

    list.querySelectorAll('[data-del-payee]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        const id = btn.getAttribute('data-del-payee');
        UI.confirmDialog('Remove this saved payee?', async function () {
          const res = await SB.from('bill_payees').delete().eq('id', id).eq('user_id', user.id);
          if (res.error) { UI.toast(UI.apiErrorMessage(res.error), 'error'); return; }
          UI.toast('Payee removed.', 'success');
          loadPayees();
        });
      });
    });
  }

  async function loadHistory() {
    const el = document.getElementById('bp-history');
    try {
      const { data, error } = await SB.from('bill_payments').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(100);
      if (error) throw error;
      if (!data.length) { el.innerHTML = UI.emptyState('No bill payments yet'); return; }
      el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Payee</th><th>Category</th><th>Amount</th><th>Status</th><th>Date</th></tr></thead><tbody>' +
        data.map(function (p) {
          return '<tr><td data-label="Reference"><span class="cell-main">' + UI.escapeHtml(p.reference) + '</span></td>' +
            '<td data-label="Payee">' + UI.escapeHtml(p.payee_name) + '</td>' +
            '<td data-label="Category">' + UI.escapeHtml(UI.typeLabel(p.category)) + '</td>' +
            '<td data-label="Amount">' + UI.money(p.amount, p.currency) + '</td>' +
            '<td data-label="Status">' + UI.badge(p.status) + '</td>' +
            '<td data-label="Date">' + UI.formatDateTime(p.created_at) + '</td></tr>';
        }).join('') + '</tbody></table>';
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load bill payments');
    }
  }

  document.getElementById('bp-account').addEventListener('change', updateBalance);

  document.getElementById('bp-payee').addEventListener('change', function () {
    const p = state.payees.find(function (x) { return x.id === this.value; }, this);
    if (p) {
      document.getElementById('bp-payee-name').value = p.name;
      document.getElementById('bp-category').value = p.category;
    }
  });

  document.getElementById('bp-add-payee').addEventListener('click', async function () {
    const err = document.getElementById('bp-payee-error');
    err.textContent = '';
    const name = document.getElementById('bp-new-name').value.trim();
    if (!name) { err.textContent = 'Enter the payee name.'; return; }
    const btn = this;
    btn.disabled = true;
    try {
      await UI.rpc('customer_save_bill_payee', {
        p_user_id: user.id,
        p_name: name,
        p_category: document.getElementById('bp-new-category').value,
        p_account_number: document.getElementById('bp-new-account').value.trim() || null,
        p_bank_name: document.getElementById('bp-new-bank').value.trim() || null
      });
      UI.toast('Payee saved.', 'success');
      document.getElementById('bp-new-name').value = '';
      document.getElementById('bp-new-account').value = '';
      document.getElementById('bp-new-bank').value = '';
      await loadPayees();
    } catch (e) {
      err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
    }
  });

  document.getElementById('bp-submit').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('bp-error');
    err.textContent = '';
    const acc = currentAccount();
    const payeeName = document.getElementById('bp-payee-name').value.trim();
    const category = document.getElementById('bp-category').value;
    const amount = Number(document.getElementById('bp-amount').value);
    const note = document.getElementById('bp-note').value.trim();
    const payeeId = document.getElementById('bp-payee').value || null;

    if (!acc) { err.textContent = 'Select an account to pay from.'; return; }
    if (!payeeName) { err.textContent = 'Enter or select a payee.'; return; }
    if (!amount || amount <= 0) { err.textContent = 'Enter a valid amount.'; return; }
    const bal = state.balances[acc.id];
    if (bal && amount > Number(bal.available_balance)) { err.textContent = 'Insufficient funds for this payment.'; return; }

    try {
      const pin = await UI.promptPin({
        title: 'Confirm Bill Payment',
        message: 'Enter your 4-digit security PIN to pay ' + UI.money(amount, acc.currency) + ' to ' + payeeName + '.'
      });
      btn.disabled = true;
      btn.textContent = 'Processing...';
      const res = await UI.rpc('customer_create_bill_payment', {
        p_user_id: user.id,
        p_from_account_id: acc.id,
        p_payee_name: payeeName,
        p_category: category,
        p_amount: amount,
        p_payee_id: payeeId,
        p_note: note || null,
        p_pin: pin
      });
      UI.toast('Bill payment completed. Reference: ' + res.reference, 'success');
      document.getElementById('bp-amount').value = '';
      document.getElementById('bp-note').value = '';
      await loadAccounts();
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Pay Bill';
    }
  });

  try {
    await loadAccounts();
    await loadPayees();
    await loadHistory();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
