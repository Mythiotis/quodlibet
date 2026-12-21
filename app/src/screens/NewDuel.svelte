<script lang="ts">
  import { api, errorMessage, type Profile } from "../lib/api";
  import { auth } from "../lib/session.svelte";
  import { go } from "../lib/router.svelte";
  import Avatar from "../components/Avatar.svelte";

  let players = $state<Profile[]>([]);
  let busyWith = $state<Set<string>>(new Set());
  let busy = $state(false);
  let error = $state("");
  let filter = $state("");

  $effect(() => {
    Promise.all([api.players(), api.listMyDuels()])
      .then(([p, d]) => {
        players = p.filter((x) => x.id !== auth.profile?.id);
        busyWith = new Set(d.filter((x) => x.status === "active").map((x) => x.opponent.id));
      })
      .catch((e) => (error = errorMessage(e)));
  });

  let shown = $derived(
    players.filter((p) => p.display_name.toLowerCase().includes(filter.toLowerCase()) ||
                          p.username.includes(filter.toLowerCase())),
  );

  async function start(opponent: string | null) {
    busy = true;
    error = "";
    try {
      const id = await api.createDuel(opponent);
      go(`/play/${id}`, true);
    } catch (e) {
      error = errorMessage(e);
      busy = false;
    }
  }
</script>

<div class="page stack">
  <div class="row">
    <a href="#/" class="btn ghost small">← Zurück</a>
  </div>
  <h1>Neues Duell</h1>

  <button class="btn peach" disabled={busy} onclick={() => start(null)}>🎲 Zufallsgegner</button>

  {#if error}<div class="error">{error}</div>{/if}

  <h2>Oder jemanden auswählen</h2>
  {#if players.length > 6}
    <input placeholder="Suchen…" bind:value={filter} />
  {/if}
  {#each shown as p (p.id)}
    <button class="player card" disabled={busy || busyWith.has(p.id)} onclick={() => start(p.id)}>
      <Avatar emoji={p.avatar_emoji} color={p.avatar_color} />
      <div class="info">
        <strong>{p.display_name}</strong>
        <span class="small muted">@{p.username} · {p.elo} Elo</span>
      </div>
      {#if busyWith.has(p.id)}<span class="small muted">läuft schon</span>{:else}<span>⚔️</span>{/if}
    </button>
  {:else}
    <p class="muted">Noch keine anderen Spieler. Lade jemanden ein!</p>
  {/each}
</div>

<style>
  .player {
    display: flex; align-items: center; gap: 12px;
    border: 0; font: inherit; color: inherit; text-align: left; cursor: pointer; width: 100%;
  }
  .player:disabled { opacity: 0.55; cursor: default; }
  .info { flex: 1; display: flex; flex-direction: column; }
</style>
