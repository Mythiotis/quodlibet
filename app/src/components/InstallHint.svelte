<script lang="ts">
  // Erklärt die Installation als App (Home-Bildschirm). Auf iOS Voraussetzung für Push.
  import { isIOS, isStandalone } from "../lib/format";

  let { compact = false }: { compact?: boolean } = $props();
  const ios = isIOS();
  const standalone = isStandalone();
  let deferred: (Event & { prompt: () => Promise<void> }) | null = $state(null);
  let dismissed = $state(localStorage.getItem("installHintDismissed") === "1");

  $effect(() => {
    const h = (e: Event) => {
      e.preventDefault();
      deferred = e as typeof deferred;
    };
    window.addEventListener("beforeinstallprompt", h);
    return () => window.removeEventListener("beforeinstallprompt", h);
  });

  async function install() {
    await deferred?.prompt();
    deferred = null;
  }
  function dismiss() {
    dismissed = true;
    localStorage.setItem("installHintDismissed", "1");
  }
</script>

{#if !standalone && !(compact && dismissed)}
  <div class="notice stack">
    <div class="row">
      <strong>📲 Als App installieren</strong>
      <span class="spacer"></span>
      {#if compact}<button class="btn ghost small" onclick={dismiss}>Später</button>{/if}
    </div>
    {#if ios}
      <p class="small">
        Öffne diese Seite in <b>Safari</b>, tippe unten auf <b>Teilen</b> (□↑) und dann auf
        <b>„Zum Home-Bildschirm“</b>. Starte Quodlibet danach immer über das neue Icon – nur so
        funktionieren Benachrichtigungen auf dem iPhone. Melde dich dort einmal neu an.
      </p>
    {:else if deferred}
      <button class="btn peach small" onclick={install}>Jetzt installieren</button>
    {:else}
      <p class="small">
        In Chrome: Menü <b>⋮</b> → <b>„App installieren“</b> bzw. <b>„Zum Startbildschirm hinzufügen“</b>.
      </p>
    {/if}
  </div>
{/if}
