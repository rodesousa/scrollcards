// Service worker scrollcards : coquille applicative hors ligne + cache des assets.
// Ne met JAMAIS en cache les réponses LiveView dynamiques (/live, /login, ...).

const VERSION = "scrollcards-v1";
const SHELL = [
  "/",
  "/manifest.webmanifest",
  "/images/icon-192.png",
  "/images/icon-512.png",
  "/assets/css/app.css",
  "/assets/js/app.js"
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(VERSION)
      .then((cache) => Promise.allSettled(SHELL.map((url) => cache.add(url))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== VERSION).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;

  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.startsWith("/live") || url.pathname.startsWith("/users")) return;

  // Navigations : réseau d'abord, coquille en secours si hors ligne.
  if (req.mode === "navigate") {
    event.respondWith(
      fetch(req)
        .then((res) => res)
        .catch(() => caches.match("/"))
    );
    return;
  }

  // Assets statiques : cache d'abord, réseau en secours (et mise en cache au passage).
  const isAsset =
    url.pathname.startsWith("/assets/") ||
    url.pathname.startsWith("/images/") ||
    url.pathname.startsWith("/media/") ||
    url.pathname === "/manifest.webmanifest";

  if (isAsset) {
    event.respondWith(
      caches.match(req).then((hit) => {
        if (hit) return hit;
        return fetch(req).then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(VERSION).then((cache) => cache.put(req, copy));
          }
          return res;
        });
      })
    );
  }
});
