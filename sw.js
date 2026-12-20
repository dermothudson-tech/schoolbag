// SchoolBag Service Worker
const CACHE = 'schoolbag-shell-v5';
const SHELL_ASSETS = [new URL('./schoolbag-badge.png', self.registration.scope).href];

self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  const app = new URL('./', self.registration.scope);
  if (event.request.method === 'GET' && SHELL_ASSETS.includes(url.href)) {
    event.respondWith(caches.open(CACHE).then(async cache => (await cache.match(event.request)) || fetch(event.request)));
    return;
  }
  if (event.request.method !== 'GET' || event.request.mode !== 'navigate' || url.origin !== app.origin ||
      (url.pathname !== app.pathname && url.pathname !== app.pathname + 'index.html')) {
    event.respondWith(fetch(event.request));
    return;
  }
  event.respondWith((async () => {
    try {
      const response = await fetch(event.request, { cache: 'no-cache' });
      if (response.ok) {
        try { const cache = await caches.open(CACHE); await cache.put(app.href, response.clone()); } catch (_) {}
      }
      return response;
    } catch (error) {
      const cached = await caches.match(app.href, { cacheName: CACHE });
      if (cached) return cached;
      throw error;
    }
  })());
});

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await cache.addAll(SHELL_ASSETS.map(asset => new Request(asset, { cache: 'reload' })));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter(name => name.startsWith('schoolbag-shell-v') && name !== CACHE).map(name => caches.delete(name)));
    await clients.claim();
  })());
});

self.addEventListener('push', event => {
  let payload = {};
  try { payload = event.data ? event.data.json() : {}; } catch (_) {
    payload = { body: event.data.text() };
  }
  event.waitUntil(self.registration.showNotification(payload.title || 'SchoolBag', {
    body: payload.body || 'You have a new message.',
    icon: './icon-192.png',
    badge: './schoolbag-badge.png',
    data: { url: new URL('./?view=chat', self.registration.scope).href }
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = new URL('./?view=chat', self.registration.scope).href;
  event.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then(async windows => {
    const app = windows.find(client => client.url.startsWith(self.registration.scope));
    if (app) {
      await app.focus();
      app.postMessage({ type: 'OPEN_CHAT' });
      return;
    }
    return clients.openWindow(url);
  }));
});
