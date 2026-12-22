/// <reference lib="webworker" />
// Service Worker: App-Shell-Cache und Push-Benachrichtigungen.
import { cleanupOutdatedCaches, precacheAndRoute } from "workbox-precaching";

declare const self: ServiceWorkerGlobalScope;

cleanupOutdatedCaches();
precacheAndRoute(self.__WB_MANIFEST);

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));

type PushMessage = { title?: string; body?: string; url?: string; tag?: string };

self.addEventListener("push", (event) => {
  let msg: PushMessage = {};
  try {
    msg = event.data?.json() ?? {};
  } catch {
    msg = { body: event.data?.text() };
  }
  const scope = self.registration.scope;
  // iOS verlangt, dass jede Push-Nachricht sichtbar angezeigt wird
  event.waitUntil(
    self.registration.showNotification(msg.title ?? "Quodlibet", {
      body: msg.body ?? "",
      icon: scope + "pwa-192x192.png",
      badge: scope + "badge-96x96.png", // einfarbig + transparent, sonst zeigt Android ein Quadrat
      tag: msg.tag,
      data: { url: msg.url ?? scope },
    }),
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const url: string = event.notification.data?.url ?? self.registration.scope;
  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
      for (const client of windows) {
        if (client.url.startsWith(self.registration.scope)) {
          await client.focus();
          try {
            await (client as WindowClient).navigate(url);
          } catch {
            client.postMessage({ type: "navigate", url });
          }
          return;
        }
      }
      await self.clients.openWindow(url);
    })(),
  );
});
