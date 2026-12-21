<script lang="ts">
  import { api, errorMessage, type MyStats } from "../lib/api";
  import { pct } from "../lib/format";
  import Avatar from "../components/Avatar.svelte";

  let s = $state<MyStats | null>(null);
  let error = $state("");
  $effect(() => {
    api.myStats().then((r) => (s = r)).catch((e) => (error = errorMessage(e)));
  });
  let cats = $derived(s ? [...s.categories].sort((a, b) => pct(b.correct, b.answered) - pct(a.correct, a.answered)) : []);
</script>

<div class="page stack">
  <h1>Statistik</h1>
  {#if error}<div class="error">{error}</div>{/if}
  {#if s}
    <div class="tiles">
      <div class="card tile"><span class="v">{s.elo}</span><span class="l">Elo · Platz {s.rank}</span></div>
      <div class="card tile"><span class="v">{pct(s.totals.correct, s.totals.answered)} %</span><span class="l">richtig ({s.totals.correct}/{s.totals.answered})</span></div>
      <div class="card tile"><span class="v">{s.current_streak}</span><span class="l">Siege in Folge</span></div>
      <div class="card tile"><span class="v">{s.best_streak}</span><span class="l">beste Serie</span></div>
    </div>

    <h2>Nach Kategorie</h2>
    <div class="card stack">
      {#each cats as c (c.category.id)}
        <div class="cat">
          <div class="row small">
            <span>{c.category.emoji} {c.category.name}</span>
            <span class="spacer"></span>
            <span class="muted">{c.answered ? `${pct(c.correct, c.answered)} % · ${c.answered}` : "–"}</span>
          </div>
          <div class="bar"><div style="width:{pct(c.correct, c.answered)}%"></div></div>
        </div>
      {/each}
    </div>

    <h2>Gegen wen?</h2>
    {#each s.opponents as o (o.opponent.id)}
      <div class="card row">
        <Avatar emoji={o.opponent.avatar_emoji} color={o.opponent.avatar_color} size={38} />
        <strong class="spacer">{o.opponent.display_name}</strong>
        <span class="small"><b class="ok">{o.wins}</b> : <b class="bad">{o.losses}</b>{o.draws ? ` (${o.draws} U)` : ""}</span>
      </div>
    {:else}
      <p class="muted">Noch keine beendeten Duelle.</p>
    {/each}
  {/if}
</div>

<style>
  .tiles { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
  .tile { display: flex; flex-direction: column; align-items: center; text-align: center; padding: 14px 8px; }
  .v { font-size: 1.6rem; font-weight: 800; color: var(--lilac-strong); }
  .l { font-size: 0.8rem; color: var(--text-soft); }
  .bar { height: 8px; border-radius: 99px; background: var(--surface-2); overflow: hidden; margin-top: 4px; }
  .bar div { height: 100%; background: linear-gradient(90deg, var(--lilac), var(--mint-strong)); border-radius: 99px; }
  .ok { color: var(--mint-strong); }
  .bad { color: var(--rose-strong); }
</style>
