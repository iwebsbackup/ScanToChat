/* Scan2Chat Admin — sidebar, snackbar, confirm dialog */
(function () {
  'use strict';

  // ───────── Top progress bar ─────────
  var tbEl = document.createElement('div'); tbEl.id = 'topbar';
  var tbIn = document.createElement('i'); tbEl.appendChild(tbIn);
  document.body.appendChild(tbEl);
  var tbTimer = null, tbVal = 0;
  var topbar = window.topbar = {
    set: function (p) { tbVal = Math.max(0, Math.min(100, p)); tbEl.classList.add('on'); tbIn.style.width = tbVal + '%'; },
    start: function () {
      clearInterval(tbTimer); topbar.set(8);
      tbTimer = setInterval(function () { topbar.set(tbVal + (92 - tbVal) * 0.08); }, 250); // trickle
    },
    done: function () {
      clearInterval(tbTimer); topbar.set(100);
      setTimeout(function () { tbEl.classList.remove('on'); setTimeout(function () { tbIn.style.width = '0'; }, 300); }, 200);
    }
  };
  window.addEventListener('pageshow', function () { topbar.done(); }); // back button / bfcache

  // Same-tab link navigation → progress
  document.addEventListener('click', function (e) {
    var a = e.target.closest && e.target.closest('a[href]');
    if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey) return;
    if (a.target === '_blank' || a.hasAttribute('download') || a.hasAttribute('data-bs-toggle') || a.hasAttribute('data-confirm-link')) return;
    var h = a.getAttribute('href') || '';
    if (!h || h.charAt(0) === '#' || /^(javascript:|mailto:|tel:)/i.test(h)) return;
    if (a.origin && a.origin !== location.origin) return;
    topbar.start();
  });

  // Lock submit button (anti double-click) + spinner
  function lockForm(f, label) {
    var btn = f.querySelector('button[type=submit]:not([data-nolock]), button:not([type]):not([data-nolock])');
    if (!btn || btn.disabled) return null;
    btn.dataset.t = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span><span class="btn-pct">' + (label || 'Please wait…') + '</span>';
    return btn;
  }
  function unlockForm(btn) {
    if (!btn) return;
    btn.disabled = false;
    if (btn.dataset.t) btn.innerHTML = btn.dataset.t;
  }

  // ───────── Sidebar (mobile drawer) ─────────
  var body = document.body;
  var toggle = document.getElementById('sbToggle');
  var backdrop = document.getElementById('backdrop');
  function setSidebar(open) { body.classList.toggle('sb-open', open); }
  if (toggle) toggle.addEventListener('click', function () { setSidebar(!body.classList.contains('sb-open')); });
  if (backdrop) backdrop.addEventListener('click', function () { setSidebar(false); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') setSidebar(false); });
  window.addEventListener('resize', function () { if (window.innerWidth >= 992) setSidebar(false); });

  // ───────── Snackbar ─────────
  var ICONS = {
    success: 'bi-check-circle-fill', danger: 'bi-x-octagon-fill',
    warning: 'bi-exclamation-triangle-fill', info: 'bi-info-circle-fill'
  };
  var TITLES = { success: 'Success', danger: 'Error', warning: 'Warning', info: 'Info' };

  window.snack = function (type, msg, opts) {
    var host = document.getElementById('snackbars');
    if (!host) return;
    type = ICONS[type] ? type : 'info';
    var ms = (opts && opts.duration) || (type === 'danger' ? 6500 : 4500);

    var el = document.createElement('div');
    el.className = 'snack ' + type;
    el.setAttribute('role', type === 'danger' ? 'alert' : 'status');
    el.style.setProperty('--t', ms + 'ms');

    var ic = document.createElement('i'); ic.className = 'bi ' + ICONS[type];
    var box = document.createElement('div'); box.className = 's-msg';
    var b = document.createElement('b'); b.textContent = (opts && opts.title) || TITLES[type];
    box.appendChild(b); box.appendChild(document.createTextNode(String(msg)));
    var x = document.createElement('button'); x.type = 'button'; x.className = 's-x'; x.setAttribute('aria-label', 'Dismiss');
    x.innerHTML = '<i class="bi bi-x-lg"></i>';
    var bar = document.createElement('div'); bar.className = 's-bar';
    el.append(ic, box, x, bar);
    host.appendChild(el);
    while (host.children.length > 4) host.removeChild(host.firstChild);

    requestAnimationFrame(function () { requestAnimationFrame(function () { el.classList.add('show'); }); });

    var closed = false;
    function close() {
      if (closed) return; closed = true;
      el.classList.remove('show'); el.classList.add('hide');
      setTimeout(function () { el.remove(); }, 350);
    }
    x.addEventListener('click', close);
    bar.addEventListener('animationend', close);
    return close;
  };

  (window.__flash || []).forEach(function (f, i) {
    setTimeout(function () { window.snack(f.type, f.msg); }, 120 + i * 150);
  });

  // ───────── Confirm dialog ─────────
  var modalEl = document.getElementById('confirmModal');
  if (modalEl && window.bootstrap) {
    var modal = new bootstrap.Modal(modalEl);
    var okBtn = document.getElementById('cOk');
    var pending = null;

    function ask(o, run) {
      document.getElementById('cTitle').textContent = o.title || 'Are you sure?';
      document.getElementById('cText').textContent = o.text || '';
      document.getElementById('cIcon').className = 'bi ' + (o.icon || 'bi-exclamation-triangle');
      okBtn.textContent = o.ok || 'Confirm';
      okBtn.className = 'btn flex-fill ' + (o.btn || 'btn-danger');
      pending = run; modal.show();
    }
    okBtn.addEventListener('click', function () {
      var fn = pending; pending = null; modal.hide(); if (fn) fn();
    });

    // <form data-confirm="Text" data-confirm-title="" data-confirm-ok="Delete">
    document.addEventListener('submit', function (e) {
      var f = e.target;
      if (!f.matches || !f.matches('form[data-confirm]') || f.dataset.confirmed) return;
      e.preventDefault();
      ask({
        text: f.dataset.confirm, title: f.dataset.confirmTitle, ok: f.dataset.confirmOk,
        icon: f.dataset.confirmIcon, btn: f.dataset.confirmBtn
      }, function () { f.dataset.confirmed = '1'; lockForm(f, 'Deleting…'); topbar.start(); f.submit(); });
    });

    // <a data-confirm-link="Text">
    document.addEventListener('click', function (e) {
      var a = e.target.closest && e.target.closest('a[data-confirm-link]');
      if (!a) return;
      e.preventDefault();
      ask({ text: a.dataset.confirmLink, title: 'Confirm', ok: a.dataset.confirmOk, icon: a.dataset.confirmIcon, btn: 'btn-danger' },
          function () { topbar.start(); window.location.href = a.href; });
    });
  }

  // ───────── Password show/hide ─────────
  document.querySelectorAll('.pw-toggle').forEach(function (b) {
    b.addEventListener('click', function () {
      var inp = b.parentElement.querySelector('input');
      var show = inp.type === 'password';
      inp.type = show ? 'text' : 'password';
      b.firstElementChild.className = 'bi ' + (show ? 'bi-eye-slash' : 'bi-eye');
    });
  });

  // ───────── Submit: progress bar + lock. data-progress → XHR with upload % ─────────
  function sendWithProgress(f) {
    var btn = lockForm(f, 'Sending…');
    var xhr = new XMLHttpRequest();
    var hasFile = Array.prototype.some.call(f.querySelectorAll('input[type=file]'), function (i) { return i.files && i.files.length; });
    topbar.set(hasFile ? 3 : 30);

    // NOTE: form has <input name="action">, so f.action is that input, not the URL. Use getAttribute.
    xhr.open((f.getAttribute('method') || 'POST').toUpperCase(), f.getAttribute('action') || location.href);
    xhr.upload.onprogress = function (ev) {
      if (!ev.lengthComputable) return;
      var pct = Math.round(ev.loaded / ev.total * 100);
      topbar.set(Math.min(95, pct * 0.95));
      var el = btn && btn.querySelector('.btn-pct');
      if (el) el.textContent = pct < 100 ? (hasFile ? 'Uploading ' + pct + '%' : 'Sending…') : 'Processing…';
    };
    xhr.onload = function () {
      if (xhr.status >= 400) {
        topbar.done(); unlockForm(btn);
        window.snack('danger', xhr.status === 400
          ? 'Request rejected. Session expired or file bigger than server upload limit. Refresh and try again.'
          : 'Server error (HTTP ' + xhr.status + ').');
        return;
      }
      topbar.set(100);
      // Server redirected after POST → flash message waits in session; load final page to show snackbar.
      if (xhr.responseURL && xhr.responseURL !== location.href) location.href = xhr.responseURL; else location.reload();
    };
    xhr.onerror = xhr.ontimeout = function () {
      topbar.done(); unlockForm(btn);
      window.snack('danger', 'Network error. Check connection and try again.');
    };
    xhr.send(new FormData(f));
  }

  document.addEventListener('submit', function (e) {
    var f = e.target;
    if (e.defaultPrevented || !f.matches || f.hasAttribute('data-nolock')) return;
    if (f.matches('form[data-progress]') && (f.getAttribute('method') || '').toLowerCase() === 'post') {
      e.preventDefault();
      sendWithProgress(f);
      return;
    }
    topbar.start();
    setTimeout(function () { lockForm(f); }, 0); // after browser collected form data
  });
})();
