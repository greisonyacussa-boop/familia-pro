// Família Pro — service worker (PWA instalável + push com app fechado).
// Não cacheia dados da família: só a casca do app; rede primeiro.
const CACHE = "familia-pro-v15-push14";
const SHELL = ["/", "/index.html", "/config.js?v=20261228-push14", "/manifest.webmanifest", "/icon.svg"];
self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys =>
    Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))
  ).then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET" || url.origin !== self.location.origin) return;
  e.respondWith(
    fetch(e.request).then(res => {
      const copy = res.clone();
      caches.open(CACHE).then(c => c.put(e.request, copy));
      return res;
    }).catch(() => caches.match(e.request).then(r => r || caches.match("/index.html")))
  );
});

// Push com app fechado: mostra a notificação mesmo sem nenhuma aba aberta.
self.addEventListener("push", e => {
  let data = {};
  try { data = e.data ? e.data.json() : {}; } catch { data = { body: e.data && e.data.text() }; }
  const title = data.title || "Família Pro 🔔";
  e.waitUntil(self.registration.showNotification(title, {
    body: data.body || "Tem novidade na sua família.",
    icon: "/icon-192.png",
    badge: "/icon-192.png",
    tag: data.tag || "familia-pro",
    renotify: true,
    timestamp: Date.now(),
    data: { url: data.url || "/" },
    vibrate: [120, 60, 120]
  }));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const destino = (e.notification.data && e.notification.data.url) || "/";
  e.waitUntil(clients.matchAll({ type: "window", includeUncontrolled: true }).then(list => {
    for (const c of list) {
      if (new URL(c.url).origin === self.location.origin && "focus" in c) {
        if ("navigate" in c) c.navigate(destino).catch(() => {});
        return c.focus();
      }
    }
    return clients.openWindow(destino);
  }));
});

// Inscrição trocou/expirou no navegador: avisa ab abertas p/ recadastrar
// (sem aba, o próximo abrir do app recadastra sozinho no init/focus).
self.addEventListener("pushsubscriptionchange", e => {
  e.waitUntil(clients.matchAll({ type: "window", includeUncontrolled: true })
    .then(list => list.forEach(c => c.postMessage({ tipo: "push-recadastrar" }))));
});
