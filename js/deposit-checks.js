// MeridianTrustRegion — Deposit Checks module
(async function () {
  await AppShell.init({ title: 'Deposit Checks' });
  const user = Auth.user;

  let accounts = [];

  function setCurrencyTag(currency) {
    const el = document.getElementById('dc-currency-tag');
    el.textContent = (APP_CONFIG.currencySymbols[currency] || currency);
    el.dataset.cur = currency;
  }

  async function loadAccounts() {
    const { data, error } = await SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active').order('created_at');
    if (error) throw error;
    accounts = data || [];
    const sel = document.getElementById('dc-account');
    sel.innerHTML = accounts.map(function (a) {
      return '<option value="' + a.id + '">' + UI.escapeHtml(a.account_name) + ' · ' + UI.escapeHtml(a.account_number) + ' (' + UI.escapeHtml(a.currency) + ')</option>';
    }).join('');
    if (accounts[0]) setCurrencyTag(accounts[0].currency);
  }

  async function loadHistory() {
    const el = document.getElementById('dc-history');
    try {
      const { data, error } = await SB.from('deposits').select('*').eq('user_id', user.id).eq('method', 'cheque').order('created_at', { ascending: false }).limit(100);
      if (error) throw error;
      if (!data.length) { el.innerHTML = UI.emptyState('No check deposits yet'); return; }
      el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Check #</th><th>Payer</th><th>Amount</th><th>Status</th><th>Submitted</th></tr></thead><tbody>' +
        data.map(function (d) {
          return '<tr><td data-label="Reference"><span class="cell-main">' + UI.escapeHtml(d.reference) + '</span></td>' +
            '<td data-label="Check #">' + UI.escapeHtml(d.check_number || '—') + '</td>' +
            '<td data-label="Payer">' + UI.escapeHtml(d.payer_name || '—') + '</td>' +
            '<td data-label="Amount">' + UI.money(d.amount, d.currency) + '</td>' +
            '<td data-label="Status">' + UI.badge(d.status) + '</td>' +
            '<td data-label="Submitted">' + UI.formatDateTime(d.created_at) + '</td></tr>';
        }).join('') + '</tbody></table>';
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load check deposits');
    }
  }

  document.getElementById('dc-account').addEventListener('change', function () {
    const acc = accounts.find(function (a) { return a.id === this.value; }, this);
    if (acc) setCurrencyTag(acc.currency);
  });

  document.getElementById('dc-submit').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('dc-error');
    err.textContent = '';
    const accountId = document.getElementById('dc-account').value;
    const acc = accounts.find(function (a) { return a.id === accountId; });
    const amount = Number(document.getElementById('dc-amount').value);
    const checkNumber = document.getElementById('dc-check-number').value.trim();
    const payer = document.getElementById('dc-payer').value.trim();
    const note = document.getElementById('dc-note').value.trim();

    if (!acc) { err.textContent = 'Select an account.'; return; }
    if (!amount || amount <= 0) { err.textContent = 'Enter a valid check amount.'; return; }
    if (!checkNumber) { err.textContent = 'Enter the check number.'; return; }

    try {
      const pin = await UI.promptPin({
        title: 'Confirm Check Deposit',
        message: 'Enter your 4-digit security PIN to deposit a check of ' + UI.money(amount, acc.currency) + '.'
      });
      btn.disabled = true;
      btn.textContent = 'Submitting...';
      const res = await UI.rpc('customer_deposit_check', {
        p_user_id: user.id,
        p_account_id: accountId,
        p_amount: amount,
        p_check_number: checkNumber,
        p_payer_name: payer || null,
        p_note: note || null,
        p_pin: pin
      });
      UI.toast('Check deposit submitted. Reference: ' + res.reference, 'success');
      document.getElementById('dc-amount').value = '';
      document.getElementById('dc-check-number').value = '';
      document.getElementById('dc-payer').value = '';
      document.getElementById('dc-note').value = '';
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Submit Check Deposit';
    }
  });

  try {
    await loadAccounts();
    await loadHistory();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
