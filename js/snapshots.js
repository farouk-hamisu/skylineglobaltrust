// MeridianTrustRegion — Snapshot: a real, computed monthly money summary
(async function () {
  await AppShell.init({ title: 'Snapshot' });
  const user = Auth.user;

  const CATEGORY_LABELS = {
    deposit: 'Income',
    loan_disbursement: 'Income',
    interest: 'Interest',
    adjustment: 'Adjustments',
    reversal: 'Reversals',
    bill_payment: 'Bills',
    withdrawal: 'Transfers out',
    local_transfer: 'Transfers out',
    international_transfer: 'Transfers out',
    savings_transfer: 'Savings',
    savings_withdrawal: 'Savings',
    cd_deposit: 'Certificates',
    cd_redemption: 'Certificates',
    loan_repayment: 'Loan payments',
    mortgage_payment: 'Mortgage',
    currency_swap: 'Exchange',
    fee: 'Fees'
  };

  function monthKey(d) { return d.getFullYear() + '-' + (d.getMonth() + 1); }
  function monthLabel(d) { return d.toLocaleDateString(undefined, { month: 'short' }); }

  function inMonth(tx, d) {
    const x = new Date(tx.created_at);
    return x.getFullYear() === d.getFullYear() && x.getMonth() === d.getMonth();
  }

  function sum(rows, fn) {
    return rows.reduce(function (total, r) { return total + (Number(fn(r)) || 0); }, 0);
  }

  function renderBars(months) {
    const el = document.getElementById('snap-bars');
    const max = Math.max.apply(null, months.map(function (m) { return Math.max(m.income, m.spend); }).concat([1]));
    el.innerHTML = months.map(function (m) {
      const ih = Math.max(2, Math.round((m.income / max) * 100));
      const sh = Math.max(2, Math.round((m.spend / max) * 100));
      return '<div class="snap-bar-group" title="' + m.label + ': in ' + UI.money(m.income, 'USD') + ', out ' + UI.money(m.spend, 'USD') + '">' +
        '<div class="snap-bar-pair">' +
          '<div class="snap-bar income" style="height:' + ih + '%"></div>' +
          '<div class="snap-bar spend" style="height:' + sh + '%"></div>' +
        '</div>' +
        '<div class="snap-bar-label">' + m.label + '</div>' +
      '</div>';
    }).join('');
  }

  function renderCategories(rows) {
    const el = document.getElementById('snap-categories');
    const totals = {};
    rows.forEach(function (t) {
      if (t.direction !== 'debit' || t.status !== 'completed') return;
      const key = t.type || 'other';
      totals[key] = (totals[key] || 0) + (Number(t.amount) || 0);
    });
    const entries = Object.keys(totals).map(function (k) {
      return { key: k, label: CATEGORY_LABELS[k] || UI.typeLabel(k), amount: totals[k] };
    }).sort(function (a, b) { return b.amount - a.amount; }).slice(0, 7);

    if (!entries.length) { el.innerHTML = UI.emptyState('No spending this month yet'); return; }
    const max = entries[0].amount || 1;
    el.innerHTML = entries.map(function (e) {
      return '<div class="snap-cat-row">' +
        '<span>' + UI.escapeHtml(e.label) + '</span>' +
        '<span class="snap-cat-track"><span style="width:' + Math.max(3, Math.round((e.amount / max) * 100)) + '%"></span></span>' +
        '<span class="snap-cat-amount">' + UI.money(e.amount, 'USD') + '</span>' +
      '</div>';
    }).join('');
  }

  async function load() {
    const now = new Date();
    document.getElementById('snap-month').textContent = now.toLocaleDateString(undefined, { month: 'long', year: 'numeric' });
    document.getElementById('snap-cat-month').textContent = now.toLocaleDateString(undefined, { month: 'long', year: 'numeric' });

    const [accRes, balRes, txRes, savingsRes, cdRes] = await Promise.all([
      SB.from('accounts').select('*').eq('user_id', user.id).eq('status', 'active'),
      SB.from('account_balances').select('*'),
      SB.from('transactions').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(500),
      SB.from('savings_goals').select('*').eq('user_id', user.id).in('status', ['active', 'completed']),
      SB.from('cd_accounts').select('*').eq('user_id', user.id).in('status', ['active', 'matured'])
    ]);

    if (accRes.error) throw accRes.error;
    if (txRes.error) throw txRes.error;

    const accountIds = (accRes.data || []).map(function (a) { return a.id; });
    const balances = (balRes.data || []).filter(function (b) { return accountIds.indexOf(b.account_id) !== -1; });
    const totalBalance = sum(balances, function (b) { return b.available_balance; });
    document.getElementById('snap-total').textContent = UI.money(totalBalance, 'USD');

    const tx = (txRes.data || []).filter(function (t) { return t.status === 'completed'; });
    const monthTx = tx.filter(function (t) { return inMonth(t, now); });
    const income = sum(monthTx.filter(function (t) { return t.direction === 'credit'; }), function (t) { return t.amount; });
    const spend = sum(monthTx.filter(function (t) { return t.direction === 'debit'; }), function (t) { return t.amount; });
    document.getElementById('snap-in').textContent = UI.money(income, 'USD');
    document.getElementById('snap-out').textContent = UI.money(spend, 'USD');
    const net = income - spend;
    const netEl = document.getElementById('snap-net');
    netEl.textContent = (net >= 0 ? '+' : '') + UI.money(net, 'USD');
    netEl.style.color = net >= 0 ? '#bff3d6' : '#ffd2d2';
    document.getElementById('snap-count').textContent = String(monthTx.length);

    // Six month buckets (oldest -> newest).
    const months = [];
    for (let i = 5; i >= 0; i--) {
      const d = new Date(now.getFullYear(), now.getMonth() - i, 1);
      const rows = tx.filter(function (t) { return inMonth(t, d); });
      months.push({
        label: monthLabel(d),
        income: sum(rows.filter(function (t) { return t.direction === 'credit'; }), function (t) { return t.amount; }),
        spend: sum(rows.filter(function (t) { return t.direction === 'debit'; }), function (t) { return t.amount; })
      });
    }
    renderBars(months);
    renderCategories(monthTx);

    // Savings / CDs.
    const savingsTotal = sum(savingsRes.data || [], function (g) { return g.saved_amount; });
    const savingsCount = (savingsRes.data || []).length;
    document.getElementById('snap-savings').textContent = UI.money(savingsTotal, 'USD');
    document.getElementById('snap-savings-sub').textContent = savingsCount + ' active goal' + (savingsCount === 1 ? '' : 's');

    const cdTotal = sum(cdRes.data || [], function (c) { return c.principal; });
    const cdCount = (cdRes.data || []).length;
    document.getElementById('snap-cds').textContent = UI.money(cdTotal, 'USD');
    document.getElementById('snap-cds-sub').textContent = cdCount + ' active certificate' + (cdCount === 1 ? '' : 's');

    const largest = monthTx.slice().sort(function (a, b) { return Number(b.amount) - Number(a.amount); })[0];
    if (largest) {
      document.getElementById('snap-largest').textContent = UI.money(largest.amount, largest.currency);
      document.getElementById('snap-largest-sub').textContent = UI.typeLabel(largest.type) + ' · ' + UI.formatDate(largest.created_at);
    } else {
      document.getElementById('snap-largest').textContent = '—';
      document.getElementById('snap-largest-sub').textContent = 'No transactions this month';
    }

    // Highlights.
    const credits = monthTx.filter(function (t) { return t.direction === 'credit'; });
    const debits = monthTx.filter(function (t) { return t.direction === 'debit'; });
    const topCat = (function () {
      const totals = {};
      debits.forEach(function (t) { totals[t.type] = (totals[t.type] || 0) + Number(t.amount || 0); });
      const keys = Object.keys(totals).sort(function (a, b) { return totals[b] - totals[a]; });
      return keys[0] ? { label: CATEGORY_LABELS[keys[0]] || UI.typeLabel(keys[0]), amount: totals[keys[0]] } : null;
    })();

    const highlights = [
      { label: 'Money in this month', value: UI.money(income, 'USD'), sub: credits.length + ' incoming transaction' + (credits.length === 1 ? '' : 's') },
      { label: 'Money out this month', value: UI.money(spend, 'USD'), sub: debits.length + ' outgoing transaction' + (debits.length === 1 ? '' : 's') },
      { label: 'Top spending category', value: topCat ? topCat.label : '—', sub: topCat ? UI.money(topCat.amount, 'USD') : 'No spending recorded' },
      { label: 'Net position', value: (net >= 0 ? '+' : '') + UI.money(net, 'USD'), sub: net >= 0 ? 'You spent less than you received' : 'You spent more than you received' }
    ];
    document.getElementById('snap-highlights').innerHTML = '<div class="tx-list">' + highlights.map(function (h) {
      return '<div class="tx-item"><div class="tx-icon">' + ICONS.trendingUp + '</div>' +
        '<div class="tx-info"><div class="tx-title">' + UI.escapeHtml(h.label) + '</div>' +
        '<div class="tx-sub">' + UI.escapeHtml(h.sub) + '</div></div>' +
        '<div style="text-align:right;font-weight:700">' + UI.escapeHtml(h.value) + '</div></div>';
    }).join('') + '</div>';
  }

  try {
    await load();
  } catch (e) {
    UI.toast(UI.apiErrorMessage(e), 'error');
  }
  PageLoader.hide();
})();
