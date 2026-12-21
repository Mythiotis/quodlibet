<script lang="ts">
  // Spielbildschirm: Kategorie wählen → Frage mit Timer → Auflösung → nächste Frage.
  // Der Timer ist nur Anzeige; maßgeblich ist die Prüfung auf dem Server.
  import { api, errorMessage, type AnswerResult, type NextState, type QuestionState } from "../lib/api";
  import { go } from "../lib/router.svelte";
  import { LETTERS } from "../lib/format";
  import Owl from "../components/Owl.svelte";
  import TimerRing from "../components/TimerRing.svelte";
  import AnswerReview from "../components/AnswerReview.svelte";

  let { id }: { id: string } = $props();

  let st = $state<NextState | null>(null);
  let q = $state<QuestionState | null>(null);
  let result = $state<AnswerResult | null>(null);
  let chosen = $state<number | null>(null);
  let remaining = $state(60);
  let busy = $state(false);
  let error = $state("");
  let deadlineLocal = 0; // lokale Uhrzeit des Ablaufs (Server-Uhrversatz eingerechnet)
  let timer: ReturnType<typeof setInterval> | undefined;

  function stopTimer() {
    if (timer) clearInterval(timer);
    timer = undefined;
  }

  function apply(next: NextState) {
    st = next;
    result = null;
    chosen = null;
    if (next.state === "question") {
      q = next;
      const offset = new Date(next.server_now).getTime() - Date.now();
      deadlineLocal = new Date(next.deadline_at).getTime() - offset;
      tick();
      stopTimer();
      timer = setInterval(tick, 250);
    } else {
      q = null;
      stopTimer();
      if (next.state === "waiting" || next.state === "finished") go(`/duel/${id}`, true);
    }
  }

  function tick() {
    remaining = Math.max(0, (deadlineLocal - Date.now()) / 1000);
    if (remaining <= 0 && q && !result && !busy) answer(null);
  }

  async function load() {
    busy = true;
    error = "";
    try {
      apply(await api.nextQuestion(id));
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }

  async function choose(cat: number) {
    busy = true;
    error = "";
    try {
      apply(await api.chooseCategory(id, cat));
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }

  async function answer(idx: number | null) {
    if (!q || result || busy) return;
    busy = true;
    chosen = idx;
    stopTimer();
    try {
      result = await api.submitAnswer(id, q.round_no, q.q_no, idx);
    } catch (e) {
      const msg = errorMessage(e);
      if (msg.includes("schon beantwortet")) return load();
      error = msg;
    } finally {
      busy = false;
    }
  }

  $effect(() => {
    load();
    // Beim Zurückkehren in die App sofort den Serverstand holen
    const onVis = () => {
      if (document.visibilityState === "visible" && q && !result) tick();
    };
    document.addEventListener("visibilitychange", onVis);
    return () => {
      stopTimer();
      document.removeEventListener("visibilitychange", onVis);
    };
  });

  let nextLabel = $derived(
    result?.next === "continue" || result?.next === "choose" ? "Weiter →" : "Zur Übersicht",
  );
  let answersInOriginalOrder = $derived(
    q ? [...q.answers].sort((a, b) => a.index - b.index).map((a) => a.text) : [],
  );
</script>

<div class="page stack play">
  <div class="row">
    <a href={"#/duel/" + id} class="btn ghost small">✕</a>
    <span class="spacer"></span>
    {#if q}<span class="pill">{q.category.emoji} {q.category.name} · Runde {q.round_no} · {q.q_no}/3</span>{/if}
  </div>

  {#if error}
    <div class="error">{error}</div>
    <button class="btn secondary" onclick={load}>Nochmal versuchen</button>
  {/if}

  {#if st?.state === "choose_category"}
    <div class="center stack">
      <Owl mood="thinking" size={110} />
      <h1>Wähle eine Kategorie</h1>
      <p class="muted">Runde {st.round_no} von 6 – dein Gegner bekommt dieselben Fragen.</p>
    </div>
    {#each st.categories as c (c.id)}
      <button class="cat card" disabled={busy} onclick={() => choose(c.id)}>
        <span class="emoji">{c.emoji}</span>
        <span class="name">{c.name}</span>
      </button>
    {/each}
  {:else if q && !result}
    <div class="center"><TimerRing {remaining} total={q.time_limit_s} /></div>
    <div class="card question">
      <p>{q.text}</p>
      <div class="diff" aria-label="Schwierigkeit {q.difficulty} von 3">
        {#each [1, 2, 3] as d (d)}<span class:on={d <= q.difficulty}>●</span>{/each}
      </div>
    </div>
    <div class="answers">
      {#each q.answers as a, i (a.index)}
        <button class="answer" disabled={busy} class:picked={chosen === a.index} onclick={() => answer(a.index)}>
          <span class="letter">{LETTERS[i]}</span>{a.text}
        </button>
      {/each}
    </div>
  {:else if q && result}
    <div class="verdict">
      <Owl mood={result.is_correct ? "happy" : "sad"} size={56} />
      <div>
        <h1 class:ok={result.is_correct} class:bad={!result.is_correct}>
          {result.is_correct ? "Richtig!" : result.timed_out ? "Zeit abgelaufen" : "Leider falsch"}
        </h1>
        {#if result.opp}
          <span class="opp-line" class:ok={result.opp.correct} class:bad={!result.opp.correct}>
            {result.opp.name}: {result.opp.choice === null ? "Zeit abgelaufen ⏰" : result.opp.correct ? (result.is_correct ? "auch richtig ✓" : "richtig ✓") : (result.is_correct ? "falsch ✗" : "auch falsch ✗")}
          </span>
        {/if}
      </div>
    </div>
    <div class="card">
      <AnswerReview
        questionId={result.question_id}
        text={q.text}
        answers={answersInOriginalOrder}
        correctIndex={result.correct_index}
        myChoice={result.chosen_index}
        oppChoice={result.opp ? result.opp.choice : undefined}
        oppName={result.opp?.name ?? ""}
        explanation={result.explanation}
        sourceUrl={result.source_url}
        sourceNote={result.source_note}
        order={q.answers.map((a) => a.index)}
      />
    </div>
    <!-- Weiter-Knopf immer erreichbar, ohne zu scrollen -->
    <div class="next-bar">
      <button class="btn" disabled={busy} onclick={load}>{nextLabel}</button>
    </div>
  {:else if busy}
    <p class="center muted">Lade…</p>
  {/if}
</div>

<style>
  .play { padding-bottom: calc(110px + var(--safe-bottom)); }
  .verdict { display: flex; align-items: center; justify-content: center; gap: 12px; }
  .verdict h1 { margin: 0; }
  .opp-line { font-weight: 700; font-size: 0.95rem; }
  .opp-line.ok { color: var(--mint-strong); }
  .opp-line.bad { color: var(--rose-strong); }
  .next-bar {
    position: fixed; left: 0; right: 0; bottom: 0; z-index: 20;
    padding: 12px 16px calc(12px + var(--safe-bottom));
    background: linear-gradient(to top, var(--bg) 70%, transparent);
  }
  .next-bar .btn { max-width: 528px; margin: 0 auto; display: block; animation: pop 0.2s ease; }
  .cat {
    display: flex; align-items: center; gap: 14px;
    border: 0; font: inherit; color: inherit; cursor: pointer; text-align: left; width: 100%;
    font-weight: 700; font-size: 1.1rem; animation: pop 0.25s ease;
  }
  .cat .emoji { font-size: 2rem; }
  .question p { font-size: 1.15rem; font-weight: 700; margin: 0 0 8px; }
  .diff { font-size: 0.7rem; color: var(--line); letter-spacing: 2px; }
  .diff .on { color: var(--peach); }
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
