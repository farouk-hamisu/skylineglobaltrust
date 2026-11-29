// MeridianTrustRegion — Mortgage module
(async function () {
  await AppShell.init({ title: 'Mortgage' });
  const user = Auth.user;

  const state = { accounts: [], currencies: [], mortgages: [], payments: [], rate: 6.5 };

  function accountFor(currency) {
    return state.accounts.find(function (a) { return a.currency === currency; });
  }

  function setCurrencyTags(currency) {
    const symbol = APP_CONFIG.currencySymbols[currency] || currency;
    ['mg-currency-tag', 'mg-currency-tag-2', 'mg-currency-tag-3'].forEach(function (id) {
      const el = document.getElementById(id);
      if (el) el.textContent = symbol;
    });
  }

  function currentCurrency() {
    return document.getElementById('mg-currency').value || 'USD';
  }

  function monthlyPayment(principal, annualRate, months) {
    if (!principal || principal <= 0 || !months) return 0;
    if (!annualRate) return principal / months;
    const r = annualRate / 100 / 12;
    return principal * r / (1 - Math.pow(1 + r, -months));
  }

  async function loadAccounts() {
    const [accRes, curRes, setRes] = await Promise.all([
      SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active').order('created_at'),
      SB.from('currencies').select('code, symbol').order('code'),
      SB.from('system_settings').select('value').eq('key', 'mortgage_rate').maybeSingle()
    ]);
    if (accRes.error) throw accRes.error;
    state.accounts = accRes.data || [];
    state.currencies = curRes.error ? [] : (curRes.data || []);
    if (setRes && !setRes.error && setRes.data && setRes.data.value != null) {
      const rate = Number(setRes.data.value);
      if (!isNaN(rate) && rate >= 0) state.rate = rate;
    }

    const curSel = document.getElementById('mg-currency');
    const codes = state.currencies.length
      ? state.currencies.map(function (c) { return c.code; })
      : Array.from(new Set(state.accounts.map(function (a) { return a.currency; })));
    curSel.innerHTML = codes.map(function (c) { return '<option value="' + c + '">' + c + '</option>'; }).join('');
    if (state.accounts[0]) curSel.value = state.accounts[0].currency;
    setCurrencyTags(curSel.value);
    curSel.addEventListener('change', function () { setCurrencyTags(this.value); updatePreview(); });
  }

  function updatePreview() {
    const currency = currentCurrency();
    const value = Number(document.getElementById('mg-value').value) || 0;
    const loan = Number(document.getElementById('mg-loan').value) || 0;
    const down = Number(document.getElementById('mg-down').value) || 0;
    const months = Number(document.getElementById('mg-term').value) || 360;
    const monthly = monthlyPayment(loan, state.rate, months);
    const ltv = value > 0 ? Math.round((loan / value) * 100) : 0;
    document.getElementById('mg-preview').innerHTML =
      '<div><div class="k">Estimated monthly</div><div class="v">' + UI.money(monthly, currency) + '</div></div>' +
      '<div><div class="k">Interest rate</div><div class="v">' + state.rate.toFixed(2) + '%</div></div>' +
      '<div><div class="k">Loan-to-value</div><div class="v">' + ltv + '%</div></div>' +
      '<div><div class="k">Down payment</div><div class="v">' + UI.money(down, currency) + '</div></div>';
  }

  async function loadMortgages() {
    const res = await SB.from('mortgages').select('*').eq('user_id', user.id).order('created_at', { ascending: false });
    if (res.error) throw res.error;
    state.mortgages = res.data || [];
    renderMortgages();
    renderSummary();
  }

  function renderSummary() {
    const active = state.mortgages.find(function (m) { return m.status === 'active'; });
    document.getElementById('mg-outstanding').textContent = active ? UI.money(active.outstanding_balance, active.currency) : '—';
    document.getElementById('mg-monthly').textContent = active ? UI.money(active.monthly_payment, active.currency) : '—';
    document.getElementById('mg-count').textContent = String(state.mortgages.length);
  }

  function renderMortgages() {
    const el = document.getElementById('mg-list');
    if (!state.mortgages.length) { el.innerHTML = UI.emptyState('No mortgage applications yet'); return; }
    el.innerHTML = state.mortgages.map(function (m) {
      const paid = Math.max(0, Number(m.loan_amount) - Number(m.outstanding_balance || 0));
      const pct = Number(m.loan_amount) > 0 ? Math.min(100, Math.round((paid / Number(m.loan_amount)) * 100)) : 0;
      const active = m.status === 'active';
      return '<div class="goal-card">' +
        '<div class="goal-head">' +
          '<div><div class="goal-name">' + UI.escapeHtml(m.reference) + ' · ' + UI.escapeHtml(m.property_address) + '</div>' +
          '<div class="goal-sub">' + UI.money(m.loan_amount, m.currency) + ' over ' + m.term_months + ' months at ' + Number(m.interest_rate).toFixed(2) + '%</div></div>' +
          '<div>' + UI.badge(m.status) + '</div>' +
        '</div>' +
        (active
          ? '<div class="goal-amounts"><span>' + UI.money(m.outstanding_balance, m.currency) + ' outstanding</span><span>' + UI.money(m.monthly_payment, m.currency) + ' / month</span></div>' +
            '<div class="goal-track"><span style="width:' + pct + '%"></span></div>' +
            '<div class="goal-actions"><button class="btn btn-primary btn-sm" data-pay="' + m.id + '">Make a payment</button></div>'
          : (m.admin_note ? '<div class="form-note" style="margin-top:12px">' + UI.escapeHtml(m.admin_note) + '</div>' : '')) +
      '</div>';
    }).join('');

    el.querySelectorAll('[data-pay]').forEach(function (b) {
      b.addEventListener('click', function () {
        const m = state.mortgages.find(function (x) { return x.id === b.getAttribute('data-pay'); });
        makePayment(m);
      });
    });
  }

  function promptAmount(defaultValue, currency, max) {
    return new Promise(function (resolve, reject) {
      const modal = UI.openModal(
        '<div class="field"><label>Payment amount</label>' +
          '<div class="amount-field"><input type="number" class="input" id="mp-amount" min="0.01" step="0.01" value="' + (defaultValue || '') + '">' +
          '<span class="currency-tag">' + UI.escapeHtml(APP_CONFIG.currencySymbols[currency] || currency) + '</span></div>' +
          '<div class="hint">Outstanding balance: ' + UI.money(max, currency) + '</div>' +
        '</div>' +
        '<div class="form-error" id="mp-error"></div>',
        { title: 'Mortgage Payment', footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-ok>Continue</button>', dismissable: false }
      );
      const input = modal.body.querySelector('#mp-amount');
      const err = modal.body.querySelector('#mp-error');
      function submit() {
        const amount = Number(input.value);
        err.textContent = '';
        if (!amount || amount <= 0) { err.textContent = 'Enter a valid amount.'; return; }
        if (amount > max) { err.textContent = 'The amount cannot exceed the outstanding balance.'; return; }
        modal.close();
        resolve(amount);
      }
      modal.footer.querySelector('[data-ok]').addEventListener('click', submit);
      input.addEventListener('keydown', function (e) { if (e.key === 'Enter') submit(); });
      modal.footer.querySelector('[data-cancel]').addEventListener('click', function () {
        modal.close();
        reject(new Error('CANCELLED'));
      });
      setTimeout(function () { input.focus(); input.select(); }, 60);
    });
  }

  async function makePayment(m) {
    if (!m) return;
    const account = accountFor(m.currency);
    if (!account) { UI.toast('No active ' + m.currency + ' account to pay from.', 'warning'); return; }
    try {
      const amount = await promptAmount(m.monthly_payment, m.currency, Number(m.outstanding_balance));
      const pin = await UI.promptPin({
        title: 'Confirm Mortgage Payment',
        message: 'Enter your 4-digit security PIN to pay ' + UI.money(amount, m.currency) + ' towards mortgage ' + m.reference + '.'
      });
      const res = await UI.rpc('customer_make_mortgage_payment', {
        p_user_id: user.id, p_mortgage_id: m.id, p_from_account_id: account.id, p_amount: amount, p_pin: pin
      });
      UI.toast('Payment applied. New balance: ' + UI.money(res.outstanding_balance, m.currency) + '.', 'success');
      await loadMortgages();
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  async function loadHistory() {
    const el = document.getElementById('mg-history');
    try {
      const res = await SB.from('mortgage_payments').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(100);
      if (res.error) throw res.error;
      const rows = res.data || [];
      if (!rows.length) { el.innerHTML = UI.emptyState('No mortgage payments yet'); return; }
      el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Date</th><th>Amount</th><th>Principal</th><th>Interest</th><th>Status</th></tr></thead><tbody>' +
        rows.map(function (p) {
          return '<tr><td data-label="Date">' + UI.formatDateTime(p.created_at) + '</td>' +
            '<td data-label="Amount">' + UI.money(p.amount, p.currency) + '</td>' +
            '<td data-label="Principal">' + UI.money(p.principal_portion, p.currency) + '</td>' +
            '<td data-label="Interest">' + UI.money(p.interest_portion, p.currency) + '</td>' +
            '<td data-label="Status">' + UI.badge(p.status) + '</td></tr>';
        }).join('') + '</tbody></table>';
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load mortgage payments');
    }
  }

  ['mg-value', 'mg-loan', 'mg-down', 'mg-term'].forEach(function (id) {
    document.getElementById(id).addEventListener('input', updatePreview);
    document.getElementById(id).addEventListener('change', updatePreview);
  });

  document.getElementById('mg-apply').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('mg-error');
    err.textContent = '';
    const address = document.getElementById('mg-address').value.trim();
    const value = Number(document.getElementById('mg-value').value);
    const loan = Number(document.getElementById('mg-loan').value);
    const down = Number(document.getElementById('mg-down').value) || 0;
    const currency = currentCurrency();
    const term = Number(document.getElementById('mg-term').value);
    const purpose = document.getElementById('mg-purpose').value.trim();

    if (!address) { err.textContent = 'Enter the property address.'; return; }
    if (!value || value <= 0) { err.textContent = 'Enter a valid property value.'; return; }
    if (!loan || loan <= 0) { err.textContent = 'Enter a valid loan amount.'; return; }
    if (loan > value) { err.textContent = 'The loan amount cannot exceed the property value.'; return; }
    if (down < 0) { err.textContent = 'Enter a valid down payment.'; return; }

    try {
      const pin = await UI.promptPin({
        title: 'Confirm Mortgage Application',
        message: 'Enter your 4-digit security PIN to submit a mortgage application for ' + UI.money(loan, currency) + '.'
      });
      btn.disabled = true;
      btn.textContent = 'Submitting...';
      const res = await UI.rpc('customer_apply_mortgage', {
        p_user_id: user.id,
        p_property_address: address,
        p_property_value: value,
        p_loan_amount: loan,
        p_down_payment: down,
        p_currency: currency,
        p_term_months: term,
        p_purpose: purpose || null,
        p_pin: pin
      });
      UI.toast('Mortgage application submitted. Reference: ' + res.reference, 'success');
      document.getElementById('mg-address').value = '';
      document.getElementById('mg-value').value = '';
      document.getElementById('mg-loan').value = '';
      document.getElementById('mg-down').value = '';
      document.getElementById('mg-purpose').value = '';
      await loadMortgages();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Submit Application';
    }
  });

  try {
    await loadAccounts();
    updatePreview();
    await loadMortgages();
    await loadHistory();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
