<script lang="ts">
  import { api, errorMessage, type DuelListItem } from "../lib/api";
  import { auth } from "../lib/session.svelte";
  import { timeLeft, relDate } from "../lib/format";
  import Avatar from "../components/Avatar.svelte";
  import Owl from "../components/Owl.svelte";
  import InstallHint from "../components/InstallHint.svelte";
  import PushToggle from "../components/PushToggle.svelte";

  let duels = $state<DuelListItem[]>([]);
  let loading = $state(true);
  let error = $state("");

  async function load() {
    try {
      duels = await api.listMyDuels();
      error = "";
    } catch (e) {
      error = errorMessage(e);
    } finally {
      loading = false;
    }
  }

  $effect(() => {
    load();
    const onVis = () => document.visibilityState === "visible" && load();
    document.addEventListener("visibilitychange", onVis);
    const t = setInterval(load, 30_000);
    return () => {
      document.removeEventListener("visibilitychange", onVis);
      clearInterval(t);
    };
  });

  let myTurn = $derived(duels.filter((d) => d.status === "active" && d.my_turn));
  let waiting = $derived(duels.filter((d) => d.status === "active" && !d.my_turn));
  let done = $derived(duels.filter((d) => d.status !== "active"));

  const RESULT: Record<string, string> = { won: "Gewonnen 🎉", lost: "Verloren", draw: "Unentschieden" };
  function doneLabel(d: DuelListItem) {
    if (d.status === "expired") return "Verfallen";
    if (d.status === "declined") return "Abgelehnt";
    return (RESULT[d.result ?? ""] ?? "") + (d.finish_reason === "timeout" ? " (Zeit)" : "");
  }
</script>

<div class="page stack">
  <header class="row">
    {#if auth.profile}
      <Avatar emoji={auth.profile.avatar_emoji} color={auth.profile.avatar_color} size={52} />
      <div>
        <h1>Hallo, {auth.profile.display_name}!</h1>
        <span class="pill">⭐ {auth.profile.elo} Elo</span>
      </div>
    {/if}
  </header>

  <a class="btn peach big" href="#/new">⚔️ Neues Duell</a>

  <PushToggle compact />

  {#if error}<div class="error">{error}</div>{/if}

  {#if loading}
    <p class="muted center">Lade…</p>
  {:else if duels.length === 0}
    <div class="card center stack">
      <Owl mood="thinking" size={100} />
      <p>Noch keine Duelle. Fordere jemanden heraus!</p>
    </div>
  {/if}

  {#snippet item(d: DuelListItem, sub: string, highlight: boolean)}
    <a class="duel card" class:highlight href={"#/duel/" + d.id}>
      <Avatar emoji={d.opponent.avatar_emoji} color={d.opponent.avatar_color} />
      <div class="info">
        <strong>{d.opponent.display_name}</strong>
        <span class="small muted">{sub}</span>
      </div>
      <div class="score">{d.score.me}<span class="muted">:</span>{d.score.opp}</div>
    </a>
  {/snippet}

  {#if myTurn.length}
    <h2>Du bist dran</h2>
    {#each myTurn as d (d.id)}
      {@render item(d, d.is_new_challenge ? "Neue Herausforderung! · " + timeLeft(d.turn_deadline)
                                          : `Runde ${d.round_no} · ${timeLeft(d.turn_deadline)}`, true)}
    {/each}
  {/if}

  {#if waiting.length}
    <h2>Warten auf Gegner</h2>
    {#each waiting as d (d.id)}
      {@render item(d, `Runde ${d.round_no} · ${timeLeft(d.turn_deadline)}`, false)}
    {/each}
  {/if}

  {#if done.length}
    <h2>Beendet</h2>
    {#each done as d (d.id)}
      {@render item(d, `${doneLabel(d)} · ${relDate(d.finished_at)}`
        + (d.elo_delta ? ` · ${d.elo_delta > 0 ? "+" : ""}${d.elo_delta} Elo` : ""), false)}
    {/each}
  {/if}

  <InstallHint compact />
</div>

<style>
  header h1 { font-size: 1.35rem; margin: 0; }
  .big { display: block; text-align: center; text-decoration: none; font-size: 1.1rem; }
  .duel {
    display: flex; align-items: center; gap: 12px;
    text-decoration: none; color: inherit;
    transition: transform 0.12s;
  }
  .duel:active { transform: scale(0.98); }
  .duel.highlight { border: 2px solid var(--peach); }
  .info { flex: 1; display: flex; flex-direction: column; min-width: 0; }
  .score { font-weight: 800; font-size: 1.3rem; }
  h2 { margin-top: 8px; }
</style>
