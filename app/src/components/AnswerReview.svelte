<script lang="ts">
  // Auflösung einer Frage: Antworten mit Markierungen, Erklärung, Quelle, Melden.
  import { LETTERS } from "../lib/format";
  import ReportDialog from "./ReportDialog.svelte";

  let {
    questionId,
    text,
    answers,
    correctIndex,
    myChoice,
    oppChoice = undefined,
    oppName = "",
    explanation,
    sourceUrl,
    sourceNote,
    alreadyReported = false,
    order = [0, 1, 2, 3],
  }: {
    questionId: number;
    text: string;
    answers: string[];
    correctIndex: number;
    myChoice: number | null;
    oppChoice?: number | null | undefined;
    oppName?: string;
    explanation: string | null;
    sourceUrl: string | null;
    sourceNote: string | null;
    alreadyReported?: boolean;
    /** Anzeige-Reihenfolge (Original-Indizes), wie beim Beantworten gezeigt */
    order?: number[];
  } = $props();

  let reporting = $state(false);
  let reported = $state(false);
  $effect(() => { reported = alreadyReported; });
</script>

<div class="stack">
  <p class="q">{text}</p>
  <div class="answers">
    {#each order as i, pos (i)}
      <div class="ans" class:correct={i === correctIndex} class:wrong={i === myChoice && i !== correctIndex}>
        <span class="letter">{LETTERS[pos]}</span>
        <span class="t">{answers[i]}</span>
        <span class="marks">
          {#if i === myChoice}<span class="pill me">Du</span>{/if}
          {#if oppChoice !== undefined && i === oppChoice}<span class="pill opp">{oppName}</span>{/if}
        </span>
      </div>
    {/each}
    {#if myChoice === null}<p class="small muted">⏰ Du hattest keine Antwort gegeben (Zeit abgelaufen).</p>{/if}
    {#if oppChoice === null}<p class="small muted">⏰ {oppName} hatte keine Antwort gegeben.</p>{/if}
  </div>

  {#if explanation}
    <div class="explain">
      <strong>💡 Gut zu wissen</strong>
      <p>{explanation}</p>
      {#if sourceUrl}
        <a href={sourceUrl} target="_blank" rel="noopener noreferrer" class="small">Quelle{sourceNote ? `: ${sourceNote}` : ""} ↗</a>
      {:else if sourceNote}
        <span class="small muted">Quelle: {sourceNote}</span>
      {/if}
    </div>
  {/if}

  <div class="row">
    <span class="spacer"></span>
    {#if reported}
      <span class="small muted">✓ gemeldet</span>
    {:else}
      <button class="btn ghost small" onclick={() => (reporting = true)}>🚩 Frage melden</button>
    {/if}
  </div>
</div>

{#if reporting}
  <ReportDialog {questionId} {answers} onclose={(r) => { reporting = false; if (r) reported = true; }} />
{/if}

<style>
  .q { font-weight: 700; font-size: 1.08rem; }
  .answers { display: flex; flex-direction: column; gap: 8px; }
  .ans {
    display: flex; align-items: center; gap: 10px;
    padding: 10px 12px; border-radius: var(--radius-s);
    background: var(--surface-2); border: 2px solid transparent;
  }
  .ans.correct { background: var(--correct-bg); color: var(--correct-fg); border-color: var(--mint-strong); }
  .ans.wrong { background: var(--wrong-bg); color: var(--wrong-fg); border-color: var(--rose); }
  .letter { font-weight: 800; opacity: 0.6; width: 1.2em; }
  .t { flex: 1; }
  .marks { display: flex; gap: 4px; }
  .pill.me { background: var(--lilac-strong); color: #fff; }
  .pill.opp { background: var(--peach); color: #4a2f10; }
  .explain { background: var(--surface-2); border-radius: var(--radius-s); padding: 12px 14px; }
  .explain p { margin: 6px 0; }
</style>
