<script lang="ts">
  import { api, errorMessage, type LeaderboardRow } from "../lib/api";
  import { auth } from "../lib/session.svelte";
  import Avatar from "../components/Avatar.svelte";

  let rows = $state<LeaderboardRow[]>([]);
  let error = $state("");
  $effect(() => {
    api.leaderboard().then((r) => (rows = r)).catch((e) => (error = errorMessage(e)));
  });
  const MEDAL = ["🥇", "🥈", "🥉"];
</script>

<div class="page stack">
  <h1>Rangliste</h1>
  <p class="small muted">Elo-Wertung: Siege gegen Stärkere bringen mehr Punkte. Start bei 1000.</p>
  {#if error}<div class="error">{error}</div>{/if}
  {#each rows as r, i (r.user_id)}
    <div class="card row entry" class:me={r.user_id === auth.profile?.id}>
      <span class="rank">{MEDAL[i] ?? i + 1}</span>
      <Avatar emoji={r.avatar_emoji} color={r.avatar_color} size={40} />
      <div class="info">
        <strong>{r.display_name}</strong>
        <span class="small muted">{r.wins} S · {r.losses} N · {r.draws} U</span>
      </div>
      <span class="elo">{r.elo}</span>
    </div>
  {/each}
</div>

<style>
  .entry { padding: 10px 14px; }
  .entry.me { border: 2px solid var(--lilac); }
  .rank { width: 2em; text-align: center; font-weight: 800; }
  .info { flex: 1; display: flex; flex-direction: column; }
  .elo { font-weight: 800; font-size: 1.15rem; }
</style>
