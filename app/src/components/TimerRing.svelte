<script lang="ts">
  // Zeigt die Restzeit als Ring. Maßgeblich ist der Server; der Ring ist nur Anzeige.
  let { remaining, total }: { remaining: number; total: number } = $props();
  const R = 26;
  const C = 2 * Math.PI * R;
  let frac = $derived(Math.max(0, Math.min(1, remaining / total)));
  let urgent = $derived(remaining <= 10);
</script>

<div class="timer" class:urgent aria-label="Restzeit {Math.ceil(remaining)} Sekunden">
  <svg width="64" height="64" viewBox="0 0 64 64">
    <circle cx="32" cy="32" r={R} class="track" />
    <circle
      cx="32" cy="32" r={R}
      class="bar"
      stroke-dasharray={C}
      stroke-dashoffset={C * (1 - frac)}
      transform="rotate(-90 32 32)"
    />
  </svg>
  <span>{Math.max(0, Math.ceil(remaining))}</span>
</div>

<style>
  .timer { position: relative; width: 64px; height: 64px; margin: 0 auto; }
  svg { position: absolute; inset: 0; }
  .track { fill: none; stroke: var(--line); stroke-width: 7; }
  .bar { fill: none; stroke: var(--mint-strong); stroke-width: 7; stroke-linecap: round; transition: stroke-dashoffset 0.25s linear, stroke 0.3s; }
  .urgent .bar { stroke: var(--rose-strong); }
  span { position: absolute; inset: 0; display: grid; place-items: center; font-weight: 800; font-size: 1.1rem; }
  .urgent span { color: var(--rose-strong); }
</style>
