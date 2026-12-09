// Сервис-воркер «Последнего Маяка». __BUILD__ подставляет CI (хэш коммита), у каждой выкладки свой кэш.
const BUILD = '__BUILD__';
// у dev-версии (/dev/) свой кэш и свой префикс, чтобы две версии не стирали кэш друг друга
const DEV = new URL(self.registration.scope).pathname.endsWith('/dev/');
const PREFIX = DEV ? 'lmdev-' : 'lm-';
const CACHE = PREFIX + BUILD;
const SHELL = ['./', 'index.html', 'index.js', 'index.wasm', 'index.pck', 'index.audio.worklet.js',
  'manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'icon-180.png', 'keyart.jpg'];

self.addEventListener('install', e => {
  // Кладём всё в кэш новой версии заранее; если что-то не скачалось — не страшно, докачается при запросе.
  e.waitUntil(caches.open(CACHE).then(c => Promise.all(SHELL.map(u =>
    fetch(u, {cache: 'reload'}).then(r => r.ok && c.put(u, r)).catch(() => {})))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(ks => Promise.all(ks.filter(k => k.startsWith(PREFIX) && k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('message', e => { if (e.data === 'skip') self.skipWaiting(); });

self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url);
  // чужие домены (релей, статистика Cloudflare), не-GET и stats.html — мимо кэша
  if (r.method !== 'GET' || u.origin !== location.origin || u.pathname.endsWith('/stats.html') || u.pathname.endsWith('/sw.js') || (!DEV && /\/dev(\/|$)/.test(u.pathname))) return;
  e.respondWith(caches.open(CACHE).then(async c => {
    const hit = await c.match(r, {ignoreSearch: true});
    if (hit) return hit;
    try {
      const res = await fetch(r);
      if (res.ok) c.put(r, res.clone());
      return res;
    } catch (err) {
      return (r.mode === 'navigate' && await c.match('index.html')) || Response.error();
    }
  }));
});
