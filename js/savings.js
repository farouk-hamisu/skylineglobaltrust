// MeridianTrustRegion — Savings goals module
(async function () {
  await AppShell.init({ title: 'Savings' });
  const user = Auth.user;

  const state = { goals: [], accounts: [], balances: {}, currencies: [] };

  function accountFor(currency) {
    return state.accounts.find(function (a) { return a.currency === currency; });
  }

  function setCurrencyTag(currency) {
    const el = document.getElementById('sv-currency-tag');
    el.textContent = (APP_CONFIG.currencySymbols[currency] || currency);
  }

  function promptAmount(opts) {
    return new Promise(function (resolve, reject) {
      const modal = UI.openModal(
        '<div class="field"><label>' + UI.escapeHtml(opts.label || 'Amount') + '</label>' +
          '<div class="amount-field"><input type="number" class="input" id="pm-amount" min="0.01" step="0.01" placeholder="0.00">' +
          '<span class="currency-tag">' + UI.escapeHtml(APP_CONFIG.currencySymbols[opts.currency] || opts.currency) + '</span></div>' +
          '<div class="hint">' + UI.escapeHtml(opts.hint || '') + '</div>' +
        '</div>' +
        '<div class="form-error" id="pm-error"></div>',
        {
          title: opts.title || 'Enter amount',
          footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-ok>Continue</button>',
          dismissable: false
        }
      );
      const input = modal.body.querySelector('#pm-amount');
      const err = modal.body.querySelector('#pm-error');
      const ok = modal.footer.querySelector('[data-ok]');
      function submit() {
        const amount = Number(input.value);
        err.textContent = '';
        if (!amount || amount <= 0) { err.textContent = 'Enter a valid amount.'; return; }
        if (opts.max != null && amount > Number(opts.max)) { err.textContent = 'The maximum available is ' + UI.money(opts.max, opts.currency) + '.'; return; }
        modal.close();
        resolve(amount);
      }
      ok.addEventListener('click', submit);
      input.addEventListener('keydown', function (e) { if (e.key === 'Enter') submit(); });
      modal.footer.querySelector('[data-cancel]').addEventListener('click', function () {
        modal.close();
        reject(new Error('CANCELLED'));
      });
      setTimeout(function () { input.focus(); }, 60);
    });
  }

  async function loadAccounts() {
    const [accRes, curRes] = await Promise.all([
      SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active').order('created_at'),
      SB.from('currencies').select('code, symbol').order('code')
    ]);
    if (accRes.error) throw accRes.error;
    state.accounts = accRes.data || [];
    state.currencies = curRes.error ? [] : (curRes.data || []);

    const bal = await SB.from('account_balances').select('*').in('account_id', state.accounts.map(function (a) { return a.id; }));
    (bal.data || []).forEach(function (b) { state.balances[b.account_id] = b; });

    const curSel = document.getElementById('sv-currency');
    const codes = state.currencies.length
      ? state.currencies.map(function (c) { return c.code; })
      : Array.from(new Set(state.accounts.map(function (a) { return a.currency; })));
    curSel.innerHTML = codes.map(function (c) { return '<option value="' + c + '">' + c + '</option>'; }).join('');
    if (state.accounts[0]) curSel.value = state.accounts[0].currency;
    setCurrencyTag(curSel.value);
    curSel.addEventListener('change', function () { setCurrencyTag(this.value); });
  }

  async function loadGoals() {
    const res = await SB.from('savings_goals').select('*').eq('user_id', user.id).in('status', ['active', 'completed']).order('created_at', { ascending: false });
    if (res.error) throw res.error;
    state.goals = res.data || [];
    renderGoals();
    renderSummary();
  }

  function renderSummary() {
    const total = state.goals.reduce(function (s, g) { return s + Number(g.saved_amount || 0); }, 0);
    document.getElementById('sv-total').textContent = UI.money(total, 'USD');
    document.getElementById('sv-count').textContent = String(state.goals.filter(function (g) { return g.status === 'active'; }).length);
    document.getElementById('sv-completed').textContent = String(state.goals.filter(function (g) { return g.status === 'completed'; }).length);
  }

  function renderGoals() {
    const el = document.getElementById('sv-goals');
    if (!state.goals.length) { el.innerHTML = UI.emptyState('No savings goals yet. Create one above to start saving.'); return; }
    el.innerHTML = state.goals.map(function (g) {
      const pct = Math.min(100, Math.round((Number(g.saved_amount) / Number(g.target_amount)) * 100));
      const done = g.status === 'completed';
      return '<div class="goal-card">' +
        '<div class="goal-head">' +
          '<div><div class="goal-name">' + UI.escapeHtml(g.name) + '</div>' +
          '<div class="goal-sub">' + (done ? 'Goal reached' : (g.target_date ? 'Target ' + UI.formatDate(g.target_date) : 'No target date')) + '</div></div>' +
          '<div>' + UI.badge(g.status) + '</div>' +
        '</div>' +
        '<div class="goal-amounts"><span>' + UI.money(g.saved_amount, g.currency) + ' saved</span><span>' + pct + '% of ' + UI.money(g.target_amount, g.currency) + '</span></div>' +
        '<div class="goal-track"><span style="width:' + pct + '%"></span></div>' +
        '<div class="goal-actions">' +
          '<button class="btn btn-primary btn-sm" data-add="' + g.id + '">Add money</button>' +
          '<button class="btn btn-outline btn-sm" data-withdraw="' + g.id + '"' + (Number(g.saved_amount) > 0 ? '' : ' disabled') + '>Withdraw</button>' +
          '<button class="btn btn-ghost btn-sm" data-close="' + g.id + '">Close goal</button>' +
        '</div>' +
      '</div>';
    }).join('');

    el.querySelectorAll('[data-add]').forEach(function (b) {
      b.addEventListener('click', function () { contribute(findGoal(b.getAttribute('data-add'))); });
    });
    el.querySelectorAll('[data-withdraw]').forEach(function (b) {
      b.addEventListener('click', function () { withdraw(findGoal(b.getAttribute('data-withdraw'))); });
    });
    el.querySelectorAll('[data-close]').forEach(function (b) {
      b.addEventListener('click', function () { closeGoal(findGoal(b.getAttribute('data-close'))); });
    });
  }

  function findGoal(id) {
    return state.goals.find(function (g) { return g.id === id; });
  }

  async function contribute(goal) {
    if (!goal) return;
    const account = accountFor(goal.currency);
    if (!account) { UI.toast('No active ' + goal.currency + ' account to fund this goal.', 'warning'); return; }
    const bal = state.balances[account.id];
    try {
      const amount = await promptAmount({
        title: 'Add to ' + goal.name,
        label: 'Contribution amount',
        currency: goal.currency,
        max: bal ? Number(bal.available_balance) : null,
        hint: 'From ' + account.account_name + ' · available ' + UI.money(bal ? bal.available_balance : 0, goal.currency)
      });
      const pin = await UI.promptPin({
        title: 'Confirm Contribution',
        message: 'Enter your 4-digit security PIN to move ' + UI.money(amount, goal.currency) + ' into "' + goal.name + '".'
      });
      await UI.rpc('customer_savings_contribute', {
        p_user_id: user.id, p_goal_id: goal.id, p_from_account_id: account.id, p_amount: amount, p_pin: pin
      });
      UI.toast('Savings contribution added.', 'success');
      await loadAccounts();
      await loadGoals();
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  async function withdraw(goal) {
    if (!goal) return;
    const account = accountFor(goal.currency);
    if (!account) { UI.toast('No active ' + goal.currency + ' account to receive the funds.', 'warning'); return; }
    try {
      const amount = await promptAmount({
        title: 'Withdraw from ' + goal.name,
        label: 'Withdrawal amount',
        currency: goal.currency,
        max: Number(goal.saved_amount),
        hint: 'Available in goal: ' + UI.money(goal.saved_amount, goal.currency)
      });
      const pin = await UI.promptPin({
        title: 'Confirm Withdrawal',
        message: 'Enter your 4-digit security PIN to move ' + UI.money(amount, goal.currency) + ' back to ' + account.account_name + '.'
      });
      await UI.rpc('customer_savings_withdraw', {
        p_user_id: user.id, p_goal_id: goal.id, p_to_account_id: account.id, p_amount: amount, p_pin: pin
      });
      UI.toast('Savings withdrawal completed.', 'success');
      await loadAccounts();
      await loadGoals();
      loadHistory();
    } catch (e) {
      if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  function closeGoal(goal) {
    if (!goal) return;
    const account = accountFor(goal.currency);
    if (!account) { UI.toast('No active ' + goal.currency + ' account to receive the funds.', 'warning'); return; }
    UI.confirmDialog(
      'Close "' + goal.name + '"? ' + UI.money(goal.saved_amount, goal.currency) + ' will be returned to ' + account.account_name + '.',
      async function () {
        try {
          const pin = await UI.promptPin({
            title: 'Close Savings Goal',
            message: 'Enter your 4-digit security PIN to close this goal.'
          });
          await UI.rpc('customer_close_savings_goal', {
            p_user_id: user.id, p_goal_id: goal.id, p_to_account_id: account.id, p_pin: pin
          });
          UI.toast('Savings goal closed.', 'success');
          await loadAccounts();
          await loadGoals();
          loadHistory();
        } catch (e) {
          if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
        }
      }
    );
  }

  async function loadHistory() {
    const el = document.getElementById('sv-history');
    try {
      const res = await SB.from('transactions').select('*').eq('user_id', user.id)
        .in('type', ['savings_transfer', 'savings_withdrawal']).order('created_at', { ascending: false }).limit(100);
      if (res.error) throw res.error;
      const rows = res.data || [];
      if (!rows.length) { el.innerHTML = UI.emptyState('No savings activity yet'); return; }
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
      el.innerHTML = UI.emptyState('Could not load savings activity');
    }
  }

  document.getElementById('sv-create').addEventListener('click', async function () {
    const btn = this;
    const err = document.getElementById('sv-error');
    err.textContent = '';
    const name = document.getElementById('sv-name').value.trim();
    const target = Number(document.getElementById('sv-target').value);
    const currency = document.getElementById('sv-currency').value;
    const targetDate = document.getElementById('sv-date').value || null;
    if (!name) { err.textContent = 'Enter a goal name.'; return; }
    if (!target || target <= 0) { err.textContent = 'Enter a valid target amount.'; return; }
    btn.disabled = true;
    try {
      await UI.rpc('customer_create_savings_goal', {
        p_user_id: user.id, p_name: name, p_target_amount: target, p_currency: currency, p_target_date: targetDate
      });
      UI.toast('Savings goal created.', 'success');
      document.getElementById('sv-name').value = '';
      document.getElementById('sv-target').value = '';
      document.getElementById('sv-date').value = '';
      await loadGoals();
    } catch (e) {
      err.textContent = UI.apiErrorMessage(e);
    } finally {
      btn.disabled = false;
    }
  });

  try {
    await loadAccounts();
    await loadGoals();
    await loadHistory();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
