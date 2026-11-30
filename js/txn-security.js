// MeridianTrustRegion — Transaction security (ITP + IMF)
//
// Wraps the server-enforced two-step verification used by every outgoing
// transfer / withdrawal:
//
//   1. ITP (Internal Transfer Preliminary Code) unlocks the transfer. It is
//      validated by customer_unlock_with_itp() and opens a short server-side
//      window. No create_* RPC will run without a validated ITP.
//   2. IMF (International Money Financial Code) completes the transfer. The
//      transfer is created in `awaiting_imf_verification` with the funds held;
//      customer_verify_imf() releases it, credits recipients and marks the
//      related transaction completed.
//
// All validation is server-side. This module only drives the UI and reflects
// the authoritative responses.
(function (global) {
  'use strict';

  var CODE_RE = /^[A-Z0-9]{8}$/;

  function normalise(value) {
    return String(value == null ? '' : value).trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
  }

  function shieldIcon() {
    try { if (global.ICONS && global.ICONS.shield) return global.ICONS.shield; } catch (e) {}
    return '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7 3v5c0 4.4-3 8.3-7 10-4-1.7-7-5.6-7-10V6z"/><path d="M9 12l2 2 4-4"/></svg>';
  }

  function lockIcon() {
    return '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="10" width="16" height="10" rx="2.5"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/><circle cx="12" cy="15" r="1.4" fill="currentColor" stroke="none"/></svg>';
  }

  // ---------------------------------------------------------------------------
  // ITP gate
  // ---------------------------------------------------------------------------

  function promptItp(status) {
    status = status || {};
    return new Promise(function (resolve, reject) {
      var hasActive = status.has_active === true;
      var modal = UI.openModal(
        '<div class="text-center">' +
          '<div class="xflow-icon" style="background:var(--primary-soft,#e8effb);color:var(--primary,#123a7e)">' + shieldIcon() + '</div>' +
          '<h3 style="margin:0 0 6px">ITP verification required</h3>' +
          '<p class="text-muted" style="margin:0">Transfers and withdrawals stay locked until you enter the Internal Transfer Preliminary Code issued to your account.</p>' +
        '</div>' +
        '<div class="field" style="margin-top:16px">' +
          '<label>ITP code</label>' +
          '<input type="text" class="input" id="itp-code" maxlength="8" autocomplete="off" spellcheck="false" autocapitalize="characters" ' +
            'style="text-transform:uppercase;letter-spacing:5px;text-align:center;font-family:ui-monospace,monospace;font-size:20px" placeholder="••••••••">' +
          '<div class="text-muted text-sm" id="itp-hint" style="margin-top:8px"></div>' +
        '</div>' +
        '<div class="form-error" id="itp-error"></div>',
        {
          title: 'Unlock with ITP',
          footer: '<button class="btn btn-outline" data-cancel>Cancel</button><button class="btn btn-primary" data-ok>Unlock</button>',
          dismissable: false
        }
      );

      var input = modal.body.querySelector('#itp-code');
      var hint = modal.body.querySelector('#itp-hint');
      var err = modal.body.querySelector('#itp-error');
      var okBtn = modal.footer.querySelector('[data-ok]');
      var busy = false;

      if (hasActive) {
        hint.textContent = 'Enter the 8-character ITP code provided by our verification team. It is single-use and expires.';
      } else {
        hint.textContent = '';
        err.textContent = 'No active ITP code has been issued to your account. Please contact support to request one.';
        input.disabled = true;
        okBtn.disabled = true;
      }

      function setError(msg) {
        err.textContent = msg || '';
        if (msg && input && !input.disabled) { input.focus(); input.select(); }
      }

      async function submit() {
        if (busy || input.disabled) return;
        var code = normalise(input.value);
        setError('');
        if (!CODE_RE.test(code)) {
          setError('Enter the full 8-character ITP code (letters and numbers).');
          return;
        }
        busy = true;
        okBtn.disabled = true;
        okBtn.textContent = 'Checking...';
        try {
          var res = await UI.rpc('customer_unlock_with_itp', { p_code: code });
          var st = res && res.status;
          if (st === 'ok') {
            modal.close();
            UI.toast('ITP verified. You can complete your transfer now.', 'success');
            resolve(true);
            return;
          }
          if (st === 'invalid_code') {
            input.value = '';
            setError('Incorrect ITP code.' + (res.attempts_left != null ? ' ' + res.attempts_left + ' attempt(s) remaining.' : ''));
          } else if (st === 'locked') {
            setError('Too many incorrect attempts. This ITP code is locked. Contact support for a new code.');
            input.disabled = true;
          } else if (st === 'expired') {
            setError('This ITP code has expired. Contact support for a new code.');
            input.disabled = true;
          } else if (st === 'not_issued') {
            setError('No active ITP code has been issued to your account. Please contact support.');
            input.disabled = true;
          } else if (st === 'invalid_format') {
            setError('Enter the full 8-character ITP code.');
          } else {
            setError('The ITP code could not be verified. Please try again.');
          }
        } catch (e) {
          setError(UI.apiErrorMessage(e));
        } finally {
          busy = false;
          okBtn.disabled = !!input.disabled;
          okBtn.textContent = 'Unlock';
        }
      }

      okBtn.addEventListener('click', submit);
      input.addEventListener('keydown', function (e) { if (e.key === 'Enter') submit(); });
      modal.footer.querySelector('[data-cancel]').addEventListener('click', function () {
        modal.close();
        reject(new Error('CANCELLED'));
      });
      if (!input.disabled) setTimeout(function () { input.focus(); }, 60);
    });
  }

  async function ensureItp() {
    var status = null;
    try {
      status = await UI.rpc('customer_itp_status', {});
    } catch (e) {
      // Surface a clear message rather than silently unlocking.
      throw new Error('ITP_STATUS_UNAVAILABLE');
    }
    if (status && status.validated) return true;
    return promptItp(status || {});
  }

  // ---------------------------------------------------------------------------
  // Progress overlay
  // ---------------------------------------------------------------------------

  function createOverlay(opts) {
    var backdrop = document.createElement('div');
    backdrop.className = 'xflow-backdrop';
    backdrop.innerHTML =
      '<div class="xflow">' +
        '<div class="xflow-head"><div><h3 class="xflow-title"></h3><div class="xflow-sub"></div></div><button class="modal-close" type="button" aria-label="Close">&times;</button></div>' +
        '<div class="xflow-body"></div>' +
      '</div>';
    document.body.appendChild(backdrop);

    var titleEl = backdrop.querySelector('.xflow-title');
    var subEl = backdrop.querySelector('.xflow-sub');
    var bodyEl = backdrop.querySelector('.xflow-body');
    var closeBtn = backdrop.querySelector('.modal-close');
    titleEl.textContent = opts.title || 'Transfer';
    subEl.textContent = opts.subtitle || '';
    var closed = false;

    function close() {
      if (closed) return;
      closed = true;
      backdrop.classList.add('is-closing');
      setTimeout(function () { if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop); }, 180);
    }

    var closeHandler = close;
    closeBtn.addEventListener('click', function () { closeHandler(); });

    function setBody(html) { bodyEl.innerHTML = html; }

    return {
      backdrop: backdrop,
      body: bodyEl,
      setBody: setBody,
      setSub: function (text) { subEl.textContent = text || ''; },
      close: close,
      isClosed: function () { return closed; },
      onClose: function (fn) { closeHandler = fn || close; }
    };
  }

  function mountProgress(overlay) {
    overlay.setBody(
      '<div class="txs-progress">' +
        '<div class="txs-pct">0<span>%</span></div>' +
        '<div class="txs-bar"><span></span></div>' +
        '<p class="txs-status">Preparing your transfer...</p>' +
        '<div class="txs-note">Please keep this window open. This usually takes a few seconds.</div>' +
      '</div>'
    );
    var pctEl = overlay.body.querySelector('.txs-pct');
    var barEl = overlay.body.querySelector('.txs-bar > span');
    var statusEl = overlay.body.querySelector('.txs-status');
    return {
      set: function (pct, text) {
        var p = Math.max(0, Math.min(100, pct));
        pctEl.innerHTML = Math.round(p) + '<span>%</span>';
        barEl.style.width = p + '%';
        if (text) statusEl.textContent = text;
      }
    };
  }

  function statusFor(pct) {
    if (pct < 28) return 'Validating transfer details...';
    if (pct < 55) return 'Securing the funds in your account...';
    if (pct < 78) return 'Routing through the clearing network...';
    if (pct < 95) return 'Running compliance checks...';
    return 'Awaiting final verification...';
  }

  function startProgress(progress) {
    var stopped = false;
    var finished = false;
    var started = Date.now();
    var duration = 7000;
    var resolve95;
    var reached = new Promise(function (r) { resolve95 = r; });

    var timer = setInterval(function () {
      if (stopped) return;
      var t = Math.min(1, (Date.now() - started) / duration);
      // Ease-out so it slows naturally as it approaches 95%.
      var pct = 95 * (1 - Math.pow(1 - t, 2.4));
      progress.set(pct, statusFor(pct));
      if (pct >= 94.9) {
        clearInterval(timer);
        resolve95();
      }
    }, 80);

    return {
      reached: reached,
      finish: function () {
        if (finished) return;
        finished = true;
        stopped = true;
        clearInterval(timer);
        progress.set(100, 'Complete');
        resolve95();
      },
      stop: function () {
        stopped = true;
        clearInterval(timer);
        resolve95();
      }
    };
  }

  function detailRow(label, value) {
    return '<div class="detail-item"><div class="k">' + UI.escapeHtml(label) + '</div><div class="v">' + value + '</div></div>';
  }

  function showSuccess(overlay, res, meta) {
    meta = meta || {};
    var pending = meta.pending === true;
    var amount = res && res.amount != null ? res.amount : meta.amount;
    var currency = (res && res.currency) || meta.currency || 'USD';
    var reference = (res && res.reference) || meta.reference;
    var details = '';
    if (reference) details += detailRow('Reference', UI.escapeHtml(reference));
    if (amount != null) details += detailRow('Amount', UI.money(amount, currency));
    overlay.setBody(
      '<div class="text-center">' +
        '<div class="xflow-icon is-success">✓</div>' +
        '<h3 style="margin:0 0 6px">' + (pending ? 'Transfer submitted' : 'Transfer complete') + '</h3>' +
        '<p class="text-muted" style="margin:0 0 12px">' + (pending
          ? 'The final verification was accepted. Your transfer is now <strong>pending admin approval</strong> and will be completed once the bank reviews it.'
          : 'The final verification was accepted and your transfer has been completed.') + '</p>' +
        '<div><span class="badge ' + (pending ? 'badge-pending' : 'badge-completed') + '">' + (pending ? 'Pending approval' : 'Completed') + '</span></div>' +
        (details ? '<div class="detail-grid" style="text-align:left;margin-top:16px">' + details + '</div>' : '') +
        '<div class="xflow-actions">' +
          '<a href="transactions.html" class="btn btn-primary">View activity</a>' +
          '<button class="btn btn-outline" type="button" data-done>Done</button>' +
        '</div>' +
      '</div>'
    );
    overlay.body.querySelector('[data-done]').addEventListener('click', overlay.close);
  }

  function showError(overlay, message) {
    overlay.setBody(
      '<div class="text-center">' +
        '<div class="xflow-icon is-error">!</div>' +
        '<h3 style="margin:0 0 6px">Transfer could not be completed</h3>' +
        '<p class="text-muted" style="margin:0">' + UI.escapeHtml(message) + '</p>' +
        '<div class="xflow-actions"><button class="btn btn-primary" type="button" data-err-close>Close</button></div>' +
      '</div>'
    );
    overlay.body.querySelector('[data-err-close]').addEventListener('click', overlay.close);
  }

  function showCancelled(overlay, reference) {
    overlay.setBody(
      '<div class="text-center">' +
        '<div class="xflow-icon is-error">↺</div>' +
        '<h3 style="margin:0 0 6px">Transfer cancelled</h3>' +
        '<p class="text-muted" style="margin:0 0 12px">The transfer was cancelled and the held funds were returned to your account.' +
          (reference ? ' Reference: ' + UI.escapeHtml(reference) + '.' : '') + '</p>' +
        '<div><span class="badge badge-cancelled">Cancelled</span></div>' +
        '<div class="xflow-actions"><button class="btn btn-primary" type="button" data-done>Done</button></div>' +
      '</div>'
    );
    overlay.body.querySelector('[data-done]').addEventListener('click', overlay.close);
  }

  // ---------------------------------------------------------------------------
  // IMF prompt (also used when resuming a held transfer)
  // ---------------------------------------------------------------------------

  function askImf(overlay, ctx) {
    return new Promise(function (resolve) {
      overlay.setBody(
        '<div class="text-center">' +
          '<div class="xflow-icon" style="background:var(--warning-soft,#fdf3e2);color:var(--warning,#b7791f)">' + lockIcon() + '</div>' +
          '<h3 style="margin:0 0 6px">Final verification</h3>' +
          '<p class="text-muted" style="margin:0">Your transfer is 95% complete. Enter the IMF (International Money Financial Code) issued to your account to release the funds.</p>' +
          '<div class="txs-mini-bar"><span></span></div>' +
          '<div class="txs-mini-label">95% complete</div>' +
        '</div>' +
        '<div class="field" style="margin-top:16px">' +
          '<label>IMF code</label>' +
          '<input type="text" class="input" id="imf-code" maxlength="8" autocomplete="off" spellcheck="false" autocapitalize="characters" ' +
            'style="text-transform:uppercase;letter-spacing:5px;text-align:center;font-family:ui-monospace,monospace;font-size:20px" placeholder="••••••••">' +
        '</div>' +
        '<div class="form-error" id="imf-error"></div>' +
        '<div class="xflow-actions"><button class="btn btn-outline" type="button" data-cancel>Cancel transfer</button></div>'
      );

      var input = overlay.body.querySelector('#imf-code');
      var err = overlay.body.querySelector('#imf-error');
      var cancelBtn = overlay.body.querySelector('[data-cancel]');
      var busy = false;
      var settled = false;

      // Allow the header close button to cancel the held transfer as well.
      overlay.onClose(function () { requestCancel(); });

      function setError(msg) {
        err.textContent = msg || '';
        if (msg) { input.focus(); input.select(); }
      }

      async function verify() {
        if (busy) return;
        var code = normalise(input.value);
        setError('');
        if (!CODE_RE.test(code)) {
          setError('Enter the full 8-character IMF code (letters and numbers).');
          return;
        }
        busy = true;
        cancelBtn.disabled = true;
        try {
          var res = await UI.rpc('customer_verify_imf', {
            p_transfer_type: ctx.transferType,
            p_transfer_id: ctx.transferId,
            p_code: code
          });
          var st = res && res.status;
          if (st === 'ok' || st === 'not_pending') {
            // 'not_pending' means it was already finalised elsewhere; treat as success.
            settled = true;
            resolve({ status: 'ok', res: res });
            return;
          }
          if (st === 'invalid_code') {
            input.value = '';
            setError('Incorrect IMF code.' + (res.attempts_left != null ? ' ' + res.attempts_left + ' attempt(s) remaining.' : ''));
          } else if (st === 'locked') {
            setError('Too many incorrect attempts. This IMF code is locked. Contact support for a new code.');
            input.disabled = true;
          } else if (st === 'expired') {
            setError('This IMF code has expired. Contact support for a new code.');
            input.disabled = true;
          } else if (st === 'not_issued') {
            setError('No IMF code has been issued for this transfer yet. Contact support.');
            input.disabled = true;
          } else {
            setError('The IMF code could not be verified. Please try again.');
          }
        } catch (e) {
          setError(UI.apiErrorMessage(e));
        } finally {
          busy = false;
          cancelBtn.disabled = false;
        }
      }

      function requestCancel() {
        if (settled) { overlay.close(); return; }
        UI.confirmDialog(
          'Cancel this transfer? The held funds will be returned to your account.',
          async function () {
            try {
              var res = await UI.rpc('customer_cancel_pending_transfer', {
                p_transfer_type: ctx.transferType,
                p_transfer_id: ctx.transferId
              });
              settled = true;
              resolve({ status: 'cancelled', reference: (res && res.reference) || ctx.reference });
            } catch (e) {
              setError(UI.apiErrorMessage(e));
            }
          }
        );
      }

      input.addEventListener('keydown', function (e) { if (e.key === 'Enter') verify(); });
      input.addEventListener('input', function () {
        // Auto-submit once a full 8-character code is present.
        if (normalise(input.value).length === 8 && !input.disabled) verify();
      });
      cancelBtn.addEventListener('click', requestCancel);
      setTimeout(function () { input.focus(); }, 80);
    });
  }

  // ---------------------------------------------------------------------------
  // Public: full flow
  // ---------------------------------------------------------------------------

  async function run(opts) {
    opts = opts || {};
    if (!opts.transferType) throw new Error('TRANSFER_TYPE_REQUIRED');
    if (typeof opts.submit !== 'function') throw new Error('SUBMIT_REQUIRED');

    // 1. ITP unlock (server-validated window).
    await ensureItp();

    // 2. PIN confirmation.
    var pin = await UI.promptPin({
      title: opts.pinTitle || 'Confirm Transfer',
      message: opts.pinMessage || 'Enter your 4-digit security PIN to authorize this transfer.'
    });

    // 3. Processing overlay.
    var overlay = createOverlay(opts);
    var progress = mountProgress(overlay);
    var ctrl = startProgress(progress);

    var res;
    try {
      res = await opts.submit(pin);
    } catch (e) {
      ctrl.stop();
      showError(overlay, UI.apiErrorMessage(e));
      throw e;
    }

    if (!res || res.status !== 'awaiting_imf_verification') {
      // The server released the transfer immediately (e.g. a non-IMF path).
      ctrl.finish();
      showSuccess(overlay, res || {}, opts.meta);
      if (opts.onDone) opts.onDone(res);
      return res;
    }

    // 4. Pause at ~95% and require the IMF.
    await ctrl.reached;
    var imf = await askImf(overlay, {
      transferType: opts.transferType,
      transferId: res.id,
      reference: res.reference
    });

    if (imf.status === 'cancelled') {
      ctrl.stop();
      showCancelled(overlay, imf.reference || res.reference);
      if (opts.onCancelled) opts.onCancelled(imf);
      return { status: 'cancelled', reference: imf.reference || res.reference };
    }

    ctrl.finish();
    var final = imf.res || res;
    showSuccess(overlay, final, { amount: res.amount, currency: res.currency, reference: res.reference, pending: true });
    if (opts.onDone) opts.onDone(final);
    return final;
  }

  // Resume a transfer that is held in `awaiting_imf_verification`.
  async function resume(transferType, transferId, opts) {
    opts = opts || {};
    var table = {
      local_transfer: 'local_transfers',
      withdrawal: 'withdrawals',
      international_transfer: 'international_transfers',
      crypto_withdrawal: 'crypto_withdrawals'
    }[transferType];
    if (!table) throw new Error('INVALID_TYPE');

    var result = await SB.from(table).select('*').eq('id', transferId).single();
    if (result.error) throw result.error;
    var row = result.data;
    if (!row) throw new Error('TRANSFER_NOT_FOUND');

    if (row.status !== 'awaiting_imf_verification') {
      if (row.status === 'awaiting_admin_verification' && global.UI && UI.transferFlow) {
        return UI.transferFlow({
          title: opts.title || 'Transfer',
          subtitle: opts.subtitle || row.reference,
          transferType: transferType,
          transferId: transferId,
          onVerified: opts.onDone
        });
      }
      throw new Error('TRANSFER_NOT_PENDING');
    }

    var overlay = createOverlay({
      title: opts.title || 'Complete Transfer',
      subtitle: opts.subtitle || row.reference
    });
    var progress = mountProgress(overlay);
    progress.set(95, 'Awaiting final verification...');

    var imf = await askImf(overlay, {
      transferType: transferType,
      transferId: transferId,
      reference: row.reference
    });

    if (imf.status === 'cancelled') {
      showCancelled(overlay, imf.reference || row.reference);
      if (opts.onDone) opts.onDone(imf);
      return { status: 'cancelled', reference: imf.reference || row.reference };
    }

    progress.set(100, 'Complete');
    var final = imf.res || {};
    showSuccess(overlay, final, {
      amount: row.amount != null ? row.amount : row.amount_fiat,
      currency: row.currency,
      reference: row.reference,
      pending: true
    });
    if (opts.onDone) opts.onDone(final);
    return final;
  }

  global.TxnSecurity = {
    ensureItp: ensureItp,
    promptItp: promptItp,
    run: run,
    resume: resume,
    normaliseCode: normalise
  };
})(window);
