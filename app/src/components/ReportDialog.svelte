<script lang="ts">
  import { api, errorMessage, REPORT_REASONS, type ReportReason } from "../lib/api";

  let {
    questionId,
    answers,
    onclose,
  }: { questionId: number; answers: string[]; onclose: (reported: boolean) => void } = $props();

  let reason = $state<ReportReason>("falsche_antwort");
  let suggested = $state<number | null>(null);
  let comment = $state("");
  let busy = $state(false);
  let error = $state("");
  let done = $state(false);

  async function send() {
    busy = true;
    error = "";
    try {
      await api.reportQuestion(questionId, reason, suggested, comment.trim() || null);
      done = true;
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }
</script>

<div class="backdrop" role="presentation" onclick={() => onclose(done)}>
  <div class="sheet card stack" role="dialog" aria-modal="true" tabindex="-1" onclick={(e) => e.stopPropagation()} onkeydown={() => {}}>
    {#if done}
      <h2>Danke! 🦉</h2>
      <p>Deine Meldung ist angekommen. Wenn mehrere Leute dieselbe Frage melden, wird sie automatisch pausiert.</p>
      <button class="btn" onclick={() => onclose(true)}>Schließen</button>
    {:else}
      <h2>Frage melden</h2>
      <label class="field">
        Was stimmt nicht?
        <select bind:value={reason}>
          {#each REPORT_REASONS as r (r.value)}<option value={r.value}>{r.label}</option>{/each}
        </select>
      </label>
      {#if reason === "falsche_antwort" || reason === "mehrdeutig"}
        <label class="field">
          Richtig wäre (optional)
          <select bind:value={suggested}>
            <option value={null}>– weiß nicht –</option>
            {#each answers as a, i (i)}<option value={i}>{a}</option>{/each}
          </select>
        </label>
      {/if}
      <label class="field">
        Kommentar / Quelle (optional)
        <textarea rows="3" maxlength="500" bind:value={comment} placeholder="z. B. Link zu einer Quelle"></textarea>
      </label>
      {#if error}<div class="error">{error}</div>{/if}
      <div class="row">
        <button class="btn secondary" onclick={() => onclose(false)}>Abbrechen</button>
        <button class="btn" disabled={busy} onclick={send}>Melden</button>
      </div>
    {/if}
  </div>
</div>

<style>
  .backdrop {
    position: fixed; inset: 0; z-index: 50;
    background: rgba(31, 26, 46, 0.45);
    display: flex; align-items: flex-end; justify-content: center;
    padding: 12px 12px calc(12px + var(--safe-bottom));
  }
  .sheet { width: 100%; max-width: 520px; animation: pop 0.18s ease; border-radius: var(--radius-l); }
</style>
