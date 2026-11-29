// MeridianTrustRegion — Transfers hub: held transfers + international + crypto
(async function () {
  await AppShell.init({ title: 'Transfers' });
  const user = Auth.user;

  const TYPE_LABEL = {
    local_transfer: 'Local transfer',
    withdrawal: 'Transfer',
    international_transfer: 'International transfer',
    crypto_withdrawal: 'Crypto withdrawal'
  };

  function verifyButton(type, id, title, sub, status) {
    const label = status === 'awaiting_imf_verification' ? 'Complete' : 'Enter Code';
    return '<button class="btn btn-primary btn-sm" data-verify="' + type + ':' + id + '" ' +
      'data-title="' + UI.escapeHtml(title) + '" data-sub="' + UI.escapeHtml(sub) + '" ' +
      'data-status="' + UI.escapeHtml(status) + '">' + label + '</button>';
  }

  function pendingStatus(status) {
    return status === 'awaiting_admin_verification' || status === 'awaiting_imf_verification';
  }

  function renderHeld(rows) {
    const el = document.getElementById('held-table');
    if (!rows.length) { el.innerHTML = UI.emptyState('No transfers awaiting final verification'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Type</th><th>Amount</th><th>Status</th><th>Date</th><th></th></tr></thead><tbody>' +
      rows.map(function (t) {
        return '<tr><td data-label="Reference">' + UI.escapeHtml(t.reference) + '</td>' +
          '<td data-label="Type">' + UI.escapeHtml(TYPE_LABEL[t.transfer_type] || t.transfer_type) + '</td>' +
          '<td data-label="Amount">' + UI.money(t.amount, t.currency) + '</td>' +
          '<td data-label="Status">' + UI.badge(t.status) + '</td>' +
          '<td data-label="Date">' + UI.formatDateTime(t.created_at) + '</td>' +
          '<td data-label="">' + verifyButton(t.transfer_type, t.id, TYPE_LABEL[t.transfer_type] || 'Transfer', t.reference, t.status) + '</td></tr>';
      }).join('') + '</tbody></table>';
    bindVerify(el);
  }

  function renderIntl(rows) {
    const el = document.getElementById('intl-table');
    if (!rows.length) { el.innerHTML = UI.emptyState('No international transfers yet'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Recipient</th><th>Country</th><th>Amount</th><th>Status</th><th>Date</th><th></th></tr></thead><tbody>' +
      rows.map(function (t) {
        return '<tr><td data-label="Reference">' + UI.escapeHtml(t.reference) + '</td>' +
          '<td data-label="Recipient">' + UI.escapeHtml(t.recipient_name) + '</td>' +
          '<td data-label="Country">' + UI.escapeHtml(t.recipient_country) + '</td>' +
          '<td data-label="Amount">' + UI.money(t.amount, t.currency) + '</td>' +
          '<td data-label="Status">' + UI.badge(t.status) + '</td>' +
          '<td data-label="Date">' + UI.formatDateTime(t.created_at) + '</td>' +
          '<td data-label="">' + (pendingStatus(t.status) ? verifyButton('international_transfer', t.id, 'International Transfer', t.recipient_name + ' · ' + UI.money(t.amount, t.currency), t.status) : '') + '</td></tr>';
      }).join('') + '</tbody></table>';
    bindVerify(el);
  }

  function renderCrypto(rows) {
    const el = document.getElementById('crypto-table');
    if (!rows.length) { el.innerHTML = UI.emptyState('No crypto withdrawals yet'); return; }
    el.innerHTML = '<table class="table mobile-cards"><thead><tr><th>Reference</th><th>Asset</th><th>Network</th><th>Amount</th><th>Debited</th><th>Status</th><th>Date</th><th></th></tr></thead><tbody>' +
      rows.map(function (t) {
        return '<tr><td data-label="Reference">' + UI.escapeHtml(t.reference) + '</td>' +
          '<td data-label="Asset">' + UI.escapeHtml(t.asset) + '</td>' +
          '<td data-label="Network">' + UI.escapeHtml(t.network) + '</td>' +
          '<td data-label="Amount">' + UI.money(t.amount, t.asset) + '</td>' +
          '<td data-label="Debited">' + UI.money(t.amount_fiat, t.currency) + (t.fee ? ' + ' + UI.money(t.fee, t.currency) + ' fee' : '') + '</td>' +
          '<td data-label="Status">' + UI.badge(t.status) + '</td>' +
          '<td data-label="Date">' + UI.formatDateTime(t.created_at) + '</td>' +
          '<td data-label="">' + (pendingStatus(t.status) ? verifyButton('crypto_withdrawal', t.id, 'Crypto Withdrawal', t.amount + ' ' + t.asset + ' · ' + t.network, t.status) : '') + '</td></tr>';
      }).join('') + '</tbody></table>';
    bindVerify(el);
  }

  function bindVerify(el) {
    el.querySelectorAll('[data-verify]').forEach(function (b) {
      b.addEventListener('click', function () {
        const parts = b.getAttribute('data-verify').split(':');
        TxnSecurity.resume(parts[0], parts[1], {
          title: b.getAttribute('data-title') || 'Transfer',
          subtitle: b.getAttribute('data-sub') || '',
          onDone: function () { load(); }
        }).catch(function (e) {
          if (e && e.message !== 'CANCELLED') UI.toast(UI.apiErrorMessage(e), 'error');
        });
      });
    });
  }

  async function load() {
    try {
      const profile = await Auth.fetchProfile();
      const banner = document.getElementById('outgoing-banner');
      if (profile.outgoing_transfers_enabled === false) {
        banner.classList.remove('hide');
        document.getElementById('outgoing-banner-reason').textContent =
          (profile.outgoing_transfers_disabled_reason ? 'Reason: ' + profile.outgoing_transfers_disabled_reason : 'Please contact support for details.');
      } else {
        banner.classList.add('hide');
      }

      const [intl, crypto, local, withdrawals] = await Promise.all([
        SB.from('international_transfers').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(50),
        SB.from('crypto_withdrawals').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(50),
        SB.from('local_transfers').select('*').eq('user_id', user.id).eq('status', 'awaiting_imf_verification').order('created_at', { ascending: false }).limit(50),
        SB.from('withdrawals').select('*').eq('user_id', user.id).eq('status', 'awaiting_imf_verification').order('created_at', { ascending: false }).limit(50)
      ]);
      if (intl.error) throw intl.error;
      if (crypto.error) throw crypto.error;

      const held = []
        .concat((local.error ? [] : local.data || []).map(function (r) {
          return { id: r.id, reference: r.reference, transfer_type: 'local_transfer', amount: r.amount, currency: r.currency, status: r.status, created_at: r.created_at };
        }))
        .concat((withdrawals.error ? [] : withdrawals.data || []).map(function (r) {
          return { id: r.id, reference: r.reference, transfer_type: 'withdrawal', amount: r.amount, currency: r.currency, status: r.status, created_at: r.created_at };
        }))
        .concat((intl.data || []).filter(function (r) { return r.status === 'awaiting_imf_verification'; }).map(function (r) {
          return { id: r.id, reference: r.reference, transfer_type: 'international_transfer', amount: r.amount, currency: r.currency, status: r.status, created_at: r.created_at };
        }))
        .concat((crypto.data || []).filter(function (r) { return r.status === 'awaiting_imf_verification'; }).map(function (r) {
          return { id: r.id, reference: r.reference, transfer_type: 'crypto_withdrawal', amount: r.amount_fiat, currency: r.currency, status: r.status, created_at: r.created_at };
        }))
        .sort(function (a, b) { return new Date(b.created_at) - new Date(a.created_at); });

      renderHeld(held);
      renderIntl(intl.data || []);
      renderCrypto(crypto.data || []);
    } catch (e) {
      UI.toast(UI.apiErrorMessage(e), 'error');
    }
  }

  await load();
  PageLoader.hide();
})();
