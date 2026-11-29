// MeridianTrustRegion — Certificates of Deposit module
(async function () {
  await AppShell.init({ title: 'CDs' });
  const user = Auth.user;

  const TERMS = [
    { months: 3, apy: 3.25 },
    { months: 6, apy: 3.75 },
    { months: 12, apy: 4.25 },
    { months: 24, apy: 4.50 },
    { months: 36, apy: 4.75 },
    { months: 60, apy: 5.00 }
  ];

  const state = { accounts: [], balances: {}, cds: [], term: 12 };

  function termInfo(months) {
    return TERMS.find(function (t) { return t.months === months; }) || TERMS[2];
  }

  function accountFor(currency) {
    return state.accounts.find(function (a) { return a.currency === currency; });
  }

  function currentAccount() {
    const id = document.getElementById('cd-account').value;
    return state.accounts.find(function (a) { return a.id === id; });
  }

  function setCurrencyTag(currency) {
    const el = document.getElementById('cd-currency-tag');
    el.textContent = (APP_CONFIG.currencySymbols[currency] || currency);
  }

  async function loadAccounts() {
    const { data, error } = await SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active').order('created_at');
    if (error) throw error;
    state.accounts = data || [];
    const bal = await SB.from('account_balances').select('*').in('account_id', state.accounts.map(function (a) { return a.id; }));
    (bal.data || []).forEach(function (b) { state.balances[b.account_id] = b; });

    const sel = document.getElementById('cd-account');
    sel.innerHTML = state.accounts.map(function (a) {
      return '<option value="' + a.id + '">' + UI.escapeHtml(a.account_name) + ' · ' + UI.escapeHtml(a.account_number) + ' (' + UI.escapeHtml(a.currency) + ')</option>';
    }).join('');
    updateBalance();
  }

  function updateBalance() {
    const acc = currentAccount();
    const b = acc ? state.balances[acc.id] : null;
    document.getElementById('cd-balance').textContent = acc && b
      ? 'Available balance: ' + UI.money(b.available_balance, acc.currency)
      : 'Available balance: —';
    if (acc) setCurrencyTag(acc.currency);
    updatePreview();
  }

  function renderTerms() {
    const el = document.getElementById('cd-terms');
    el.innerHTML = TERMS.map(function (t) {
      return '<button type="button" class="plan-tile' + (t.months === state.term ? ' is-selected' : '') + '" data-term="' + t.months + '">' +
        '<div class="plan-term">' + t.months + ' months</div>' +
        '<div class="plan-rate">' + t.apy.toFixed(2) + '%</div>' +
        '<div class="plan-meta">APY</div>' +
      '</button>';
    }).join('');
    el.querySelectorAll('[data-term]').forEach(function (b) {
      b.addEventListener('click', function () {
        state.term = Number(b.getAttribute('data-term'));
        renderTerms();
        updatePreview();
      });
    });
  }

  function updatePreview() {
    const acc = currentAccount();
    const principal = Number(document.getElementById('cd-principal').value) || 0;
    const info = termInfo(state.term);
    const interest = principal * (info.apy / 100) * (info.months / 12);
    const maturity = new Date();
    maturity.setMonth(maturity.getMonth() + info.months);
    document.getElementById('cd-preview').innerHTML =
      '<div><div class="k">Estimated interest</div><div class="v">' + UI.money(interest, acc ? acc.currency : 'USD') + '</div></div>' +
      '<div><div class="k">At maturity</div><div class="v">' + UI.money(principal + interest, acc ? acc.currency : 'USD') + '</div></div>' +
      '<div><div class="k">Maturity date</div><div class="v">' + maturity.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' }) + '</div></div>';
  }

  async function loadCds() {
    const res = await SB.from('cd_accounts').select('*').eq('user_id', user.id).in('status', ['active', 'matured']).order('created_at', { ascending: false });
    if (res.error) throw res.error;
    state.cds = res.data || [];
    renderCds();
  }

  function renderCds() {
    const el = document.getElementById('cd-list');
    if (!state.cds.length) { el.innerHTML = UI.emptyState('No active certificates yet'); return; }
    el.innerHTML = state.cds.map(function (c) {
      const opened = new Date(c.opened_at).getTime();
      const maturity = new Date(c.maturity_date).getTime();
      const now = Date.now();
      const pct = maturity > opened ? Math.max(0, Math.min(100, Math.round(((now - opened) / (maturity - opened)) * 100))) : 100;
      return '<div class="goal-card">' +
        '<div class="goal-head">' +
          '<div><div class="goal-name">' + UI.escapeHtml(c.reference) + '</div>' +
          '<div class="goal-sub">' + c.term_months + '-month term · ' + Number(c.apy).toFixed(2) + '% APY</div></div>' +
          '<div>' + UI.badge(c.status) + '</div>' +
        '</div>' +
        '<div class="goal-amounts"><span>' + UI.money(c.principal, c.currency) + ' principal</span><span>Matures ' + UI.formatDate(c.maturity_date) + '</span></div>' +
        '<div class="goal-track"><span style="width:' + pct + '%"></span></div>' +
        '<div class="goal-actions"><button class="btn btn-primary btn-sm" data-redeem="' + c.id + '">Redeem</button></div>' +
      '</div>';
    }).join('');

    el.querySelectorAll('[data-redeem]').forEach(function (b) {
      b.addEventListener('click', function () {
        const cd = state.cds.find(function (x) { return x.id === b.getAttribute('data-redeem'); });
        redeem(cd);
      });
    });
  }

  function redeem(cd) {
    if (!cd) return;
    const account = accountFor(cd.currency);
    if (!account) { UI.toast('No active ' + cd.currency + ' account to receive the funds.', 'warning'); return; }
    const early = new Date(cd.maturity_date).getTime() > Date.now();
    UI.confirmDialog(
      'Redeem CD ' + cd.reference + '? ' + UI.money(cd.principal, cd.currency) + ' plus interest will be credited to ' + account.account_name + '.' +
      (early ? ' Early redemption pays 50% of accrued interest.' : ''),
      async function () {
        try {
          const pin = await UI.promptPin({
            title: 'Redeem CD',
            message: 'Enter your 4-digit security PIN to redeem this certificate.'
          });
          const res = await UI.rpc('customer_redeem_cd', {
            p_user_id: user.id, p_cd_id: cd.id, p_to_account_id: account.id, p_pin: pin
          });
          UI.toast('CD redeemed. ' + UI.money(res.total, res.currency) + ' credited (interest ' + UI.money(res.interest, res.currency) + ').', 'success');
          await loadAccounts();
          await loadCds();
          loadHistory();
        } catch (e) {
          if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
        }
      }
    );
  }

  async function loadHistory() {
    const el = document.getElementById('cd-history');
    try {
      const res = await SB.from('transactions').select('*').eq('user_id', user.id)
        .in('type', ['cd_deposit', 'cd_redemption']).order('created_at', { ascending: false }).limit(100);
      if (res.error) throw res.error;
      const rows = res.data || [];
      if (!rows.length) { el.innerHTML = UI.emptyState('No CD activity yet'); return; }
      el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Description</th><th>Amount</th><th>Status</th><th>Date</th></tr></thead><tbody>' +
        rows.map(function (t) {
          const credit = t.direction === 'credit';
          return '<tr><td data-label="Reference">' + UI.escapeHtml(t.reference) + '</td>' +
            '<td data-label="Description">' + UI.escapeHtml(t.description) + '</td>' +
            '<td data-label="Amount"><span style="color:' + (credit ? 'var(--success)' : 'var(--text)') + '">' + (credit ? '+' : '-') + UI.money(t.amount, t.currency) + '</span></td>' +
            '<td data-label="Status">' + UI.badge(t.status) + '</td>' +
            '<td data-label="Date">' + UI.formatDateTime(t.created_at) + '</td></tr>';
        }).join('') + '</tbody></table>';
    } catch (e) {
      el.innerHTML = UI.emptyState('Could not load CD activity');
    }
  }

  document.getElementById('cd-account').addEventListener('change', updateBalance);
  document.getElementById('cd-principal').addEventListener('input', updatePreview);

  document.getElementById('cd-open').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('cd-error');
    err.textContent = '';
    const acc = currentAccount();
    const principal = Number(document.getElementById('cd-principal').value);
    if (!acc) { err.textContent = 'Select an account to fund the CD.'; return; }
    if (!principal || principal < 100) { err.textContent = 'The minimum CD amount is 100.'; return; }
    const bal = state.balances[acc.id];
    if (bal && principal > Number(bal.available_balance)) { err.textContent = 'Insufficient funds for this CD.'; return; }

    try {
      const pin = await UI.promptPin({
        title: 'Open Certificate of Deposit',
        message: 'Enter your 4-digit security PIN to open a ' + state.term + '-month CD for ' + UI.money(principal, acc.currency) + '.'
      });
      btn.disabled = true;
      btn.textContent = 'Opening...';
      const res = await UI.rpc('customer_open_cd', {
        p_user_id: user.id,
        p_from_account_id: acc.id,
        p_principal: principal,
        p_term_months: state.term,
        p_pin: pin
      });
      UI.toast('CD opened. Reference: ' + res.reference, 'success');
      document.getElementById('cd-principal').value = '';
      await loadAccounts();
      await loadCds();
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Open CD';
    }
  });

  try {
    await loadAccounts();
    renderTerms();
    updatePreview();
    await loadCds();
    await loadHistory();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
