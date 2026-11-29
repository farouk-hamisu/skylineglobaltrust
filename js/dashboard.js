// MeridianTrustRegion — Customer dashboard module
(async function () {
  const profile = await AppShell.init({ title: 'Dashboard' });
  if (!profile) return;

  const user = Auth.user;
  const state = { accounts: [], balances: {}, cards: [], loans: [], repayments: [] };

  // ---------------- Load data ----------------
  async function loadData() {
    const now = new Date();
    const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
    const sixMonthsStart = new Date(now.getFullYear(), now.getMonth() - 5, 1);

    const [accountsRes, txRes, cardsRes, loansRes, repayRes, notifRes, monthRes, flowRes] = await Promise.all([
      SB.from('accounts').select('*').eq('user_id', user.id).order('created_at'),
      SB.from('transactions').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(6),
      SB.from('cards').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(3),
      SB.from('loan_applications').select('*').eq('user_id', user.id).order('created_at', { ascending: false }),
      SB.from('loan_repayments').select('*').eq('user_id', user.id),
      SB.from('notifications').select('*').or('user_id.eq.' + user.id + ',is_global.eq.true').order('created_at', { ascending: false }).limit(4),
      SB.from('transactions').select('amount,direction,currency,created_at').eq('user_id', user.id).gte('created_at', monthStart.toISOString()),
      SB.from('transactions').select('amount,direction,created_at').eq('user_id', user.id).gte('created_at', sixMonthsStart.toISOString())
    ]);

    state.accounts = accountsRes.error ? [] : (accountsRes.data || []);
    state.cards = cardsRes.error ? [] : (cardsRes.data || []);
    state.loans = loansRes.error ? [] : (loansRes.data || []);
    state.repayments = repayRes.error ? [] : (repayRes.data || []);

    let balData = [];
    if (state.accounts.length) {
      const balRes = await SB.from('account_balances').select('*').in('account_id', state.accounts.map(function (a) { return a.id; }));
      if (!balRes.error) balData = balRes.data || [];
    }
    balData.forEach(function (b) { state.balances[b.account_id] = b; });

    const anyErr = [accountsRes, txRes, cardsRes, loansRes, repayRes, notifRes, monthRes, flowRes].some(function (r) { return r.error; });
    if (anyErr) {
      console.warn('Some dashboard data could not be loaded (tables may not be created yet).');
    }

    renderGreeting();
    renderSnapshot(monthRes.error ? [] : (monthRes.data || []));
    renderAccounts();
    renderPendingVerifications();
    renderTransactions(txRes.error ? [] : (txRes.data || []));
    renderCards();
    renderLoans();
    renderNotifications(notifRes.error ? [] : (notifRes.data || []));
    renderChart(flowRes.error ? [] : (flowRes.data || []));
  }

  // ---------------- Rendering ----------------
  function convert(amount, currency) {
    const target = UI.displayCurrency.code;
    const conv = UI.displayCurrency.convert(Number(amount) || 0, currency || 'USD', target);
    return conv !== null ? conv : (Number(amount) || 0);
  }

  function renderGreeting() {
    const el = document.getElementById('dash-greeting');
    const dateEl = document.getElementById('dash-date');
    const hour = new Date().getHours();
    const greeting = hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';
    if (el) el.textContent = greeting;
    if (dateEl) {
      dateEl.textContent = new Date().toLocaleDateString('en-US', {
        month: 'long', day: 'numeric', year: 'numeric'
      });
    }
  }

  function renderSnapshot(monthTx) {
    const el = document.getElementById('snapshot-sub');
    if (!el) return;
    let net = 0;
    monthTx.forEach(function (t) {
      const amt = convert(t.amount, t.currency);
      net += t.direction === 'credit' ? amt : -amt;
    });
    el.textContent = 'Your money in this month is ' + UI.money(net, UI.displayCurrency.code) + '.';
  }

  function accountLabel(a) {
    const name = (a.account_name || (a.account_type === 'savings' ? 'Savings' : 'Checking')).toUpperCase();
    const digits = String(a.account_number || '').replace(/\D/g, '');
    const last4 = digits ? digits.slice(-4) : '';
    return { name: name, last4: last4 };
  }

  function renderAccounts() {
    const el = document.getElementById('account-list');
    const countEl = document.getElementById('account-count');
    if (countEl) countEl.textContent = String(state.accounts.length);

    if (!state.accounts.length) {
      el.innerHTML = '<div class="account-empty">' +
        '<p>No accounts are linked to your profile yet.</p>' +
        '<a class="btn btn-primary btn-sm" href="contact.html">Contact support</a>' +
      '</div>';
      return;
    }

    el.innerHTML = state.accounts.map(function (a) {
      const b = state.balances[a.id] || {};
      const label = accountLabel(a);
      const available = Number(b.available_balance) || 0;
      const numberHtml = label.last4
        ? ' <span class="account-number">(…' + UI.escapeHtml(label.last4) + ')</span>'
        : '';
      return '<a class="account-row" href="transactions.html">' +
        '<span class="account-main">' +
          '<span class="account-name">' + UI.escapeHtml(label.name) + numberHtml + '</span>' +
          '<span class="account-chevron" aria-hidden="true">›</span>' +
        '</span>' +
        '<span class="account-figures">' +
          '<span class="account-amount">' + UI.money(available, a.currency || 'USD') + '</span>' +
          '<span class="account-avail">Available balance</span>' +
        '</span>' +
        '<span class="account-bar" aria-hidden="true"></span>' +
      '</a>';
    }).join('');
  }

  function renderPendingVerifications() {
    const card = document.getElementById('pending-verification-card');
    const el = document.getElementById('pending-verifications');
    Promise.all([
      SB.from('international_transfers').select('*').eq('user_id', user.id).in('status', ['awaiting_admin_verification', 'awaiting_imf_verification']).order('created_at', { ascending: false }).limit(10),
      SB.from('crypto_withdrawals').select('*').eq('user_id', user.id).in('status', ['awaiting_admin_verification', 'awaiting_imf_verification']).order('created_at', { ascending: false }).limit(10),
      SB.from('local_transfers').select('*').eq('user_id', user.id).eq('status', 'awaiting_imf_verification').order('created_at', { ascending: false }).limit(10),
      SB.from('withdrawals').select('*').eq('user_id', user.id).eq('status', 'awaiting_imf_verification').order('created_at', { ascending: false }).limit(10)
    ]).then(function (res) {
      const intl = res[0].error ? [] : (res[0].data || []);
      const crypto = res[1].error ? [] : (res[1].data || []);
      const local = res[2].error ? [] : (res[2].data || []);
      const withdrawals = res[3].error ? [] : (res[3].data || []);
      const rows = [
        local.map(function (t) {
          return { type: 'local_transfer', id: t.id, reference: t.reference, title: 'Local transfer to ' + UI.escapeHtml(t.recipient_name || 'recipient'), sub: UI.money(t.amount, t.currency) + ' · ' + UI.timeAgo(t.created_at), status: t.status, icon: 'localTransfer' };
        }),
        withdrawals.map(function (t) {
          return { type: 'withdrawal', id: t.id, reference: t.reference, title: 'Transfer via ' + UI.escapeHtml(String(t.method || '').toUpperCase()) + ' to ' + UI.escapeHtml(t.recipient_label || 'recipient'), sub: UI.money(t.amount, t.currency) + ' · ' + UI.timeAgo(t.created_at), status: t.status, icon: 'transactions' };
        }),
        intl.map(function (t) {
          return { type: 'international_transfer', id: t.id, reference: t.reference, title: 'International transfer to ' + UI.escapeHtml(t.recipient_name || 'recipient'), sub: UI.money(t.amount, t.currency) + ' · ' + UI.timeAgo(t.created_at), status: t.status, icon: 'intlTransfer' };
        }),
        crypto.map(function (t) {
          return { type: 'crypto_withdrawal', id: t.id, reference: t.reference, title: 'Crypto withdrawal · ' + UI.escapeHtml(t.asset) + ' (' + UI.escapeHtml(t.network) + ')', sub: UI.money(t.amount_fiat, t.currency) + ' · ' + UI.timeAgo(t.created_at), status: t.status, icon: 'transactions' };
        })
      ].reduce(function (a, b) { return a.concat(b); }, []);

      if (!rows.length) {
        if (card) card.classList.add('hide');
        return;
      }
      if (card) card.classList.remove('hide');
      el.innerHTML = '<div class="tx-list">' + rows.map(function (t) {
        const label = t.status === 'awaiting_imf_verification' ? 'Complete' : 'Enter Code';
        return '<div class="tx-item">' +
          '<div class="tx-icon">' + icon(t.icon) + '</div>' +
          '<div class="tx-info" style="min-width:0"><div class="tx-title">' + t.title + '</div>' +
          '<div class="tx-sub">' + t.sub + ' · ' + UI.badge(t.status) + '</div></div>' +
          '<button class="btn btn-primary btn-sm" data-resume="' + t.type + ':' + t.id + '">' + label + '</button>' +
        '</div>';
      }).join('') + '</div>';

      el.querySelectorAll('[data-resume]').forEach(function (b) {
        b.addEventListener('click', function () {
          const parts = b.getAttribute('data-resume').split(':');
          const row = rows.find(function (r) { return r.type === parts[0] && String(r.id) === parts[1]; });
          TxnSecurity.resume(parts[0], parts[1], {
            title: row ? row.title : 'Transfer',
            subtitle: row ? row.sub : '',
            onDone: function () { renderPendingVerifications(); }
          }).catch(function (e) {
            if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
          });
        });
      });
    }).catch(function (e) {
      console.warn('Pending verifications could not be loaded.', e);
    });
  }

  const TX_ICONS = { deposit: 'deposits', local_transfer: 'localTransfer', international_transfer: 'intlTransfer', currency_swap: 'swap', loan_disbursement: 'loans', loan_repayment: 'loans', withdrawal: 'transactions', fee: 'percent', interest: 'trendingUp', reversal: 'arrowDown', adjustment: 'edit' };

  function txIcon(type) {
    return icon(TX_ICONS[type] || 'transactions');
  }

  function renderTransactions(txs) {
    const el = document.getElementById('recent-tx');
    if (!txs.length) { el.innerHTML = UI.emptyState('No transactions yet'); return; }
    el.innerHTML = '<div class="tx-list">' + txs.map(function (t) {
      const amount = (t.direction === 'credit' ? '+' : '-') + UI.money(t.amount, t.currency);
      const cls = t.direction === 'credit' ? 'text-success' : '';
      return '<div class="tx-item">' +
        '<div class="tx-icon">' + txIcon(t.type) + '</div>' +
        '<div class="tx-info"><div class="tx-title">' + UI.escapeHtml(t.recipient || t.sender || UI.typeLabel(t.type)) + '</div>' +
        '<div class="tx-sub">' + UI.typeLabel(t.type) + ' · ' + UI.timeAgo(t.created_at) + ' · ' + UI.badge(t.status) + '</div></div>' +
        '<div class="tx-amount ' + cls + '">' + amount + '</div>' +
      '</div>';
    }).join('') + '</div>';
  }

  function renderCards() {
    const el = document.getElementById('card-showcase');
    if (!state.cards.length) {
      el.innerHTML = '<div class="empty-state" style="padding:24px"><p>No cards issued yet.</p><a href="cards.html" class="btn btn-primary btn-sm mt-2">Manage Cards</a></div>';
      return;
    }
    const c = state.cards[0];
    el.innerHTML =
      UI.renderCardFace(c) +
      '<div class="flex-between mt-2"><span class="badge ' + (c.status === 'active' ? 'badge-success' : c.status === 'frozen' ? 'badge-frozen' : 'badge-failed') + '">' + UI.escapeHtml(c.status) + '</span><span class="text-sm text-muted">Limit ' + UI.money(c.spending_limit, c.currency || 'USD') + '</span></div>' +
      '<div class="card-actions mt-2"><a href="cards.html" class="btn btn-outline btn-sm w-100">Manage Card</a></div>';
  }

  function renderLoans() {
    const el = document.getElementById('loan-summary');
    const active = state.loans.filter(function (l) { return l.status === 'active'; });
    const pending = state.loans.filter(function (l) { return ['pending', 'under_review'].includes(l.status); });
    if (!active.length && !pending.length) {
      el.innerHTML = '<div class="empty-state" style="padding:20px"><p class="text-sm">You have no active loans.</p><a href="loans.html" class="btn btn-primary btn-sm mt-2">Explore Loans</a></div>';
      return;
    }
    let html = '';
    active.forEach(function (l) {
      const reps = state.repayments.filter(function (r) { return r.loan_application_id === l.id; });
      const paid = reps.filter(function (r) { return r.status === 'paid'; }).length;
      const total = Math.max(reps.length, 1);
      const pct = Math.min(100, (paid / total) * 100);
      html += '<div class="flex-between mb-1"><span class="font-bold">' + UI.escapeHtml(l.reference) + '</span><span class="badge badge-success">Active</span></div>' +
        '<div class="text-sm text-muted mb-1">Outstanding: <strong class="text-primary">' + UI.money(Number(l.monthly_payment) * 1, l.currency) + '</strong> monthly</div>' +
        '<div class="progress"><div style="width:' + pct + '%"></div></div>' +
        '<div class="progress-label"><span>' + paid + '/' + (reps.length || '—') + ' paid</span><span>' + Math.round(pct) + '%</span></div>';
    });
    if (pending.length) {
      html += '<div class="flex-between mt-3"><span class="text-sm font-bold">Pending applications</span><span class="badge badge-warning">' + pending.length + '</span></div>';
    }
    el.innerHTML = html;
  }

  function renderNotifications(list) {
    const el = document.getElementById('notif-summary');
    if (!list.length) { el.innerHTML = UI.emptyState('No notifications'); return; }
    const icons = { transfer: 'localTransfer', deposit: 'deposits', loan: 'loans', card: 'cards', swap: 'swap', security: 'shield', account: 'wallet', system: 'bell' };
    el.innerHTML = '<div class="notif-list">' + list.map(function (n) {
      return '<div class="notif-item ' + (n.is_read ? '' : 'unread') + '">' +
        '<div class="notif-icon">' + icon(icons[n.type] || 'bell') + '</div>' +
        '<div style="min-width:0"><div class="notif-title">' + UI.escapeHtml(n.title) + '</div>' +
        '<div class="notif-msg">' + UI.escapeHtml(n.message) + '</div><div class="notif-time">' + UI.timeAgo(n.created_at) + '</div></div></div>';
    }).join('') + '</div>';
  }

  function renderChart(txs) {
    // derive a last-6-months income/spend summary
    const now = new Date();
    const labels = [], income = [], spend = [];
    for (let i = 5; i >= 0; i--) {
      const d = new Date(now.getFullYear(), now.getMonth() - i, 1);
      labels.push(d.toLocaleDateString('en-US', { month: 'short' }));
      const inc = txs.filter(function (t) {
        const td = new Date(t.created_at);
        return t.direction === 'credit' && td.getMonth() === d.getMonth() && td.getFullYear() === d.getFullYear();
      }).reduce(function (s, t) { return s + Number(t.amount); }, 0);
      const sp = txs.filter(function (t) {
        const td = new Date(t.created_at);
        return t.direction === 'debit' && td.getMonth() === d.getMonth() && td.getFullYear() === d.getFullYear();
      }).reduce(function (s, t) { return s + Number(t.amount); }, 0);
      income.push(inc); spend.push(sp);
    }

    const canvas = document.getElementById('flow-chart');
    if (canvas) Charts.lineChart(canvas, labels, [
      { data: income, color: '#2f7de1' },
      { data: spend, color: '#1a9e5a' }
    ]);
  }

  try {
    await loadData();
  } catch (e) {
    console.error(e);
    UI.toast('Failed to load your dashboard: ' + UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
