// SchoolBag Service Worker
self.addEventListener('fetch', event => {
  event.respondWith(fetch(event.request));
});

self.addEventListener('install', event => {
  self.skipWaiting();
});

self.addEventListener('activate', event => {
  event.waitUntil(clients.claim());
});

self.addEventListener('push', event => {
  let payload = {};
  try { payload = event.data ? event.data.json() : {}; } catch (_) {
    payload = { body: event.data.text() };
  }
  event.waitUntil(self.registration.showNotification(payload.title || 'SchoolBag', {
    body: payload.body || 'You have a new message.',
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
