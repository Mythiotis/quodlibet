import { mount } from "svelte";
import { registerSW } from "virtual:pwa-register";
import "./styles/global.css";
import App from "./App.svelte";
import { initAuth } from "./lib/session.svelte";

registerSW({ immediate: true });

// Klick auf eine Benachrichtigung, während die App schon offen ist
navigator.serviceWorker?.addEventListener("message", (e) => {
  if (e.data?.type === "navigate" && typeof e.data.url === "string") {
    const hash = new URL(e.data.url).hash;
    if (hash) location.hash = hash;
  }
});

initAuth();

export default mount(App, { target: document.getElementById("app")! });
