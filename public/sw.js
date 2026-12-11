// MenuiPro — service worker : l'application fonctionne sans réseau après la première visite.
const VERSION = "menuipro-v1";
const CORE = ["/", "/index.html", "/manifest.webmanifest", "/icons/icon-192.png", "/icons/icon-512.png"];

self.addEventListener("install", e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(CORE)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== VERSION).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  // Pages : réseau d'abord (pour avoir la dernière version), cache si hors-ligne
  if (req.mode === "navigate") {
    e.respondWith(fetch(req).then(r => { const copy = r.clone(); caches.open(VERSION).then(c => c.put("/index.html", copy)); return r; }).catch(() => caches.match("/index.html")));
    return;
  }
  // Fichiers de l'app et polices : cache d'abord, mis à jour en arrière-plan
  if (url.origin === location.origin || url.host.endsWith("fonts.googleapis.com") || url.host.endsWith("fonts.gstatic.com")) {
    e.respondWith(caches.open(VERSION).then(async c => {
      const hit = await c.match(req);
      const net = fetch(req).then(r => { if (r.ok || r.type === "opaque") c.put(req, r.clone()); return r; }).catch(() => hit);
      return hit || net;
    }));
  }
});

// Alerte « nouvelle commande » (quincaillerie), même appli fermée.
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (err) { d = { corps: e.data ? e.data.text() : "" }; }
  e.waitUntil(self.registration.showNotification(d.titre || "MenuiPro", {
    body: d.corps || "", icon: "/icons/icon-192.png", badge: "/icons/icon-192.png",
    tag: d.tag || "menuipro", renotify: true, data: { url: d.url || "/" }
  }));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const cible = new URL((e.notification.data && e.notification.data.url) || "/", self.location.origin);
  if (cible.origin !== self.location.origin) return; // jamais un autre site
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(fs => {
    for (const f of fs) if (new URL(f.url).origin === self.location.origin) return f.focus().then(w => w && w.navigate ? w.navigate(cible.href) : w);
    return self.clients.openWindow(cible.href);
  }));
});
