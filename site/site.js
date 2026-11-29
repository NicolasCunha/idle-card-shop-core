// IdleCardShop landing page: latest version, browser save export, and the
// old web game's service worker removed so this page shows instead.
(function () {
  var SAVE_KEY = 'idlecardshop.save';

  // The browser game installed a service worker that served it offline.
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.getRegistrations().then(function (regs) {
      regs.forEach(function (r) { r.unregister(); });
    }).catch(function () {});
  }
  if (window.caches) {
    caches.keys().then(function (keys) {
      keys.forEach(function (k) { if (/^(shell|images)-/.test(k)) caches.delete(k); });
    }).catch(function () {});
  }

  // Color theme picker, remembered in this browser.
  var root = document.documentElement;
  var picks = document.querySelectorAll('.themes button');
  function mark() {
    picks.forEach(function (b) { b.setAttribute('aria-pressed', String(b.dataset.t === root.dataset.theme)); });
  }
  picks.forEach(function (b) {
    b.addEventListener('click', function () {
      root.dataset.theme = b.dataset.t;
      try { localStorage.setItem('idlecardshop.siteTheme', b.dataset.t); } catch (e) {}
      mark();
    });
  });
  mark();

  // Latest desktop version.
  fetch('https://api.github.com/repos/NicolasCunha/idle-card-shop/releases/latest')
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (rel) {
      if (rel && rel.tag_name) {
        document.getElementById('version').textContent = 'version ' + rel.tag_name.replace(/^desktop-v/, '');
      }
    }).catch(function () {});

  // A save from the browser game: offer to export it for the desktop game.
  var raw = null;
  try { raw = localStorage.getItem(SAVE_KEY); } catch (e) { raw = null; }
  if (!raw) return;
  var box = document.getElementById('web-save');
  box.hidden = false;
  document.getElementById('export').addEventListener('click', function () {
    var text = raw;
    try { text = JSON.stringify(JSON.parse(raw), null, 2); } catch (e) { /* export it as stored */ }
    var blob = new Blob([text], { type: 'application/json' });
    var a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'idlecardshop-' + new Date().toISOString().slice(0, 10) + '.json';
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
    document.getElementById('export-done').hidden = false;
  });
})();
