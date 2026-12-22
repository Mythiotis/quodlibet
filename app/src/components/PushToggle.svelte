<script lang="ts">
  // Push aktivieren/deaktivieren. Die Berechtigung wird ausschließlich per Klick angefragt.
  import { disablePush, enablePush, getPushState, type PushState } from "../lib/push";
  import { errorMessage } from "../lib/api";

  let { compact = false }: { compact?: boolean } = $props();
  let pstate = $state<PushState | "loading">("loading");
  let busy = $state(false);
  let error = $state("");
  // „Später“ blendet den Hinweis für eine Woche aus, nicht für immer
  const SNOOZE_MS = 7 * 24 * 3600 * 1000;
  const snoozedAt = Number(localStorage.getItem("pushHintSnoozedAt") ?? 0);
  let dismissed = $state(Date.now() - snoozedAt < SNOOZE_MS);

  $effect(() => {
    getPushState().then((s) => (pstate = s));
  });

  async function on() {
    busy = true;
    error = "";
    try {
      pstate = await enablePush();
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }
  async function off() {
    busy = true;
    try {
      pstate = await disablePush();
    } finally {
      busy = false;
    }
  }
  function later() {
    dismissed = true;
    localStorage.setItem("pushHintSnoozedAt", String(Date.now()));
  }
</script>

{#if compact}
  <!-- Hinweis auf der Startseite: nur zeigen, wenn Aktivieren hier und jetzt möglich ist -->
  {#if pstate === "disabled" && !dismissed}
    <div class="notice stack">
      <div class="row">
        <strong>🔔 Benachrichtigen, wenn du dran bist?</strong>
        <span class="spacer"></span>
        <button class="btn ghost small" onclick={later}>Später</button>
      </div>
      <button class="btn peach small" disabled={busy} onclick={on}>Benachrichtigungen aktivieren</button>
      {#if error}<div class="error small">{error}</div>{/if}
    </div>
  {:else if pstate === "ios-needs-install" && !dismissed}
    <div class="notice stack small">
      <div class="row">
        <strong>🔔 Benachrichtigungen aufs iPhone?</strong>
        <span class="spacer"></span>
        <button class="btn ghost small" onclick={later}>Später</button>
      </div>
      <span>Geht nur in der installierten App: in Safari auf <b>Teilen</b> (□↑) → <b>„Zum Home-Bildschirm“</b>, dann Quodlibet über das neue Icon öffnen.</span>
    </div>
  {/if}
{:else}
  <div class="card stack">
    <h2>🔔 Benachrichtigungen</h2>
    <p class="small muted">Bei neuen Herausforderungen, wenn du dran bist, als Erinnerung und wenn ein Duell endet. Zwischen 22 und 8 Uhr bleibt es still.</p>
    {#if pstate === "loading"}
      <p class="small muted">…</p>
    {:else if pstate === "enabled"}
      <p>✅ Auf diesem Gerät aktiv.</p>
      <button class="btn secondary" disabled={busy} onclick={off}>Auf diesem Gerät ausschalten</button>
    {:else if pstate === "disabled"}
      <button class="btn peach" disabled={busy} onclick={on}>Benachrichtigungen aktivieren</button>
    {:else if pstate === "ios-needs-install"}
      <div class="notice small">
        Auf dem iPhone funktionieren Benachrichtigungen nur in der installierten App:
        In <b>Safari</b> unten auf <b>Teilen</b> (□↑) → <b>„Zum Home-Bildschirm“</b>, dann Quodlibet über das
        neue Icon öffnen, anmelden und hier aktivieren. (Benötigt iOS 16.4 oder neuer.)
      </div>
    {:else if pstate === "denied"}
      <div class="notice small">
        Benachrichtigungen sind für diese App blockiert. Du kannst sie in den Einstellungen deines
        Geräts bzw. Browsers für Quodlibet wieder erlauben.
      </div>
    {:else}
      <div class="notice small">Dieser Browser unterstützt keine Benachrichtigungen. Tipp: Chrome (Android) oder Safari (iPhone, als installierte App).</div>
    {/if}
    {#if error}<div class="error small">{error}</div>{/if}
  </div>
{/if}
