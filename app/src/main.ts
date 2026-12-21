import { mount } from "svelte";
import { registerSW } from "virtual:pwa-register";
import "./styles/global.css";
import App from "./App.svelte";
import { initAuth } from "./lib/session.svelte";

registerSW({ immediate: true });

initAuth();

export default mount(App, { target: document.getElementById("app")! });
