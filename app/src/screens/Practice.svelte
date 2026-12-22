<script lang="ts">
  // Übungsmodus („Play to learn“, nur Admin): Fragen ohne Gegner zum Durchsehen.
  // Zählt für nichts. Die Lösung kommt wie im Duell erst nach der Antwort vom Server.
  import { adminApi, errorMessage, type Category, type PracticeQuestion, type PracticeResult } from "../lib/api";
  import { LETTERS } from "../lib/format";
  import Owl from "../components/Owl.svelte";
  import TimerRing from "../components/TimerRing.svelte";
  import AnswerReview from "../components/AnswerReview.svelte";

  const TIMER_KEY = "quodlibet.practice.timer";

  let categories = $state<Category[]>([]);
  let category = $state<number | null>(null);
  let useTimer = $state(localStorage.getItem(TIMER_KEY) !== "off");
  let q = $state<PracticeQuestion | null>(null);
  let result = $state<PracticeResult | null>(null);
  let chosen = $state<number | null>(null);
  let remaining = $state(60);
  let busy = $state(false);
  let error = $state("");
  let deadline = 0;
  let timer: ReturnType<typeof setInterval> | undefined;

  function stopTimer() {
    if (timer) clearInterval(timer);
    timer = undefined;
  }
  function startTimer() {
    stopTimer();
    if (!q || !useTimer) return;
    deadline = Date.now() + q.time_limit_s * 1000;
    tick();
    timer = setInterval(tick, 250);
  }
  function tick() {
    remaining = Math.max(0, (deadline - Date.now()) / 1000);
    if (remaining <= 0 && q && !result && !busy) answer(null);
  }

  async function load() {
    busy = true;
    error = "";
    try {
      const next = await adminApi.practiceNext(category);
      q = next;
      result = null;
      chosen = null;
      window.scrollTo(0, 0);
    } catch (e) {
      q = null;
      error = errorMessage(e);
    } finally {
      busy = false;
    }
    startTimer();
  }

  async function answer(idx: number | null) {
    if (!q || result || busy) return;
    busy = true;
    chosen = idx;
    stopTimer();
    try {
      result = await adminApi.practiceAnswer(q.practice_id, idx);
      // Fortschritt sofort mitzählen (Server zählt beim nächsten Laden genauso)
      q.progress.answered += 1;
      if (q.progress.done < q.total) q.progress.done += 1; // neue Fragen kommen zuerst
      if (result.is_correct) q.progress.correct += 1;
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }

  function toggleTimer() {
    useTimer = !useTimer;
    localStorage.setItem(TIMER_KEY, useTimer ? "on" : "off");
    if (q && !result) startTimer();
    if (!useTimer) stopTimer();
  }

  async function reset() {
    if (!confirm("Übungsfortschritt zurücksetzen? Alle Fragen gelten dann wieder als neu.")) return;
    try {
      await adminApi.practiceReset();
      await load();
    } catch (e) {
      error = errorMessage(e);
    }
  }

  $effect(() => {
    adminApi.questionStats().then((s) => (categories = s.map((x) => x.category))).catch(() => {});
    load();
    return stopTimer;
  });

  let answersInOriginalOrder = $derived(
    q ? [...q.answers].sort((a, b) => a.index - b.index).map((a) => a.text) : [],
  );
</script>

<div class="page stack play">
  <div class="row">
    <a href="#/admin" class="btn ghost small" aria-label="Zurück">✕</a>
    <select bind:value={category} onchange={load} aria-label="Kategorie">
      <option value={null}>Alle Kategorien</option>
      {#each categories as c (c.id)}<option value={c.id}>{c.emoji} {c.name}</option>{/each}
    </select>
    <button class="btn ghost small" onclick={toggleTimer} title="Timer an/aus">{useTimer ? "⏱️" : "⏸️"}</button>
  </div>

  {#if q}
    <div class="row small muted">
      <span>🎓 Üben · {q.progress.done}/{q.total} geübt{q.progress.answered ? ` · ${q.progress.correct}/${q.progress.answered} richtig` : ""}</span>
    </div>
  {/if}

  {#if error}
    <div class="error">{error}</div>
    <button class="btn secondary" onclick={load}>Nochmal versuchen</button>
  {/if}

  {#if q && !result}
    {#if useTimer}<div class="center"><TimerRing {remaining} total={q.time_limit_s} /></div>{/if}
    <div class="card question">
      <div class="meta small muted">{q.category.emoji} {q.category.name} · Stufe {q.difficulty} · #{q.question_id}</div>
      <p>{q.text}</p>
    </div>
    <div class="answers">
      {#each q.answers as a, i (a.index)}
        <button class="answer" disabled={busy} class:picked={chosen === a.index} onclick={() => answer(a.index)}>
          <span class="letter">{LETTERS[i]}</span>{a.text}
        </button>
      {/each}
    </div>
    <button class="btn ghost small" disabled={busy} onclick={() => answer(null)}>Überspringen / Lösung zeigen</button>
  {:else if q && result}
    <div class="verdict">
      <Owl mood={result.is_correct ? "happy" : "sad"} size={56} />
      <h1 class:ok={result.is_correct} class:bad={!result.is_correct}>
        {result.is_correct ? "Richtig!" : result.timed_out ? "Keine Antwort" : "Leider falsch"}
      </h1>
    </div>
    <div class="card">
      <AnswerReview
        questionId={result.question_id}
        text={q.text}
        answers={answersInOriginalOrder}
        correctIndex={result.correct_index}
        myChoice={result.chosen_index}
        explanation={result.explanation}
        sourceUrl={result.source_url}
        sourceNote={result.source_note}
        order={q.answers.map((a) => a.index)}
      />
    </div>
    <button class="btn ghost small" onclick={reset}>Übungsfortschritt zurücksetzen</button>
    <div class="next-bar">
      <button class="btn" disabled={busy} onclick={load}>Nächste Frage →</button>
    </div>
  {:else if busy}
    <p class="center muted">Lade…</p>
  {/if}
</div>

<style>
  .play { padding-bottom: calc(110px + var(--safe-bottom)); }
  select {
    flex: 1; min-width: 0; font: inherit; font-weight: 600; padding: 8px 10px;
    border-radius: var(--radius-s); border: 2px solid var(--line);
    background: var(--surface); color: var(--text);
  }
  .verdict { display: flex; align-items: center; justify-content: center; gap: 12px; }
  .verdict h1 { margin: 0; }
  .next-bar {
    position: fixed; left: 0; right: 0; bottom: 0; z-index: 20;
    padding: 12px 16px calc(12px + var(--safe-bottom));
    background: linear-gradient(to top, var(--bg) 70%, transparent);
  }
  .next-bar .btn { max-width: 528px; margin: 0 auto; display: block; animation: pop 0.2s ease; }
  .question .meta { margin-bottom: 6px; }
  .question p { font-size: 1.15rem; font-weight: 700; margin: 0; }
  .answers { display: flex; flex-direction: column; gap: 10px; }
  .answer {
    display: flex; align-items: center; gap: 12px;
    text-align: left; font: inherit; font-weight: 600;
    padding: 16px; border-radius: var(--radius);
    border: 2px solid var(--line); background: var(--surface); color: var(--text);
    box-shadow: var(--shadow); cursor: pointer; transition: transform 0.1s;
  }
  .answer:active { transform: scale(0.98); }
  .answer.picked { border-color: var(--lilac-strong); }
  .letter {
    display: grid; place-items: center; min-width: 30px; height: 30px; border-radius: 50%;
    background: var(--surface-2); color: var(--lilac-strong); font-weight: 800;
  }
  h1.ok { color: var(--mint-strong); }
  h1.bad { color: var(--rose-strong); }
</style>
