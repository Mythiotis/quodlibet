<script lang="ts">
  import { api, errorMessage, type Duel, type RoundQuestion } from "../lib/api";
  import { go } from "../lib/router.svelte";
  import { timeLeft } from "../lib/format";
  import Avatar from "../components/Avatar.svelte";
  import Owl from "../components/Owl.svelte";
  import AnswerReview from "../components/AnswerReview.svelte";

  let { id }: { id: string } = $props();

  let duel = $state<Duel | null>(null);
  let error = $state("");
  let busy = $state(false);
  let detail = $state<RoundQuestion | null>(null);
  let reported = $state<Set<number>>(new Set());

  async function load() {
    try {
      [duel, reported] = await Promise.all([api.getDuel(id), api.myReportedQuestionIds()]);
    } catch (e) {
      error = errorMessage(e);
    }
  }
  $effect(() => { load(); });

  async function decline() {
    if (!confirm("Herausforderung wirklich ablehnen?")) return;
    busy = true;
    try {
      await api.declineDuel(id);
      go("/", true);
    } catch (e) {
      error = errorMessage(e);
      busy = false;
    }
  }

  async function rematch() {
    busy = true;
    try {
      const nid = await api.createDuel(null, id);
      go(`/play/${nid}`, true);
    } catch (e) {
      error = errorMessage(e);
      busy = false;
    }
  }

  // Punkte-Kreise: grün/rot/leer; Gegner nur sichtbar, wenn freigegeben
  function dots(r: Duel["rounds"][number], who: "me" | "opp") {
    return [1, 2, 3].map((n) => {
      const q = r.questions.find((x) => x.q_no === n);
      if (who === "me") return q ? (q.my_correct ? "ok" : "bad") : "empty";
      if (!q?.opp) return r.opp_done ? "hidden" : "empty";
      return q.opp.correct ? "ok" : "bad";
    });
  }

  let isNewChallenge = $derived(
    !!duel && duel.status === "active" && !duel.i_am_challenger && duel.my_turn &&
      duel.rounds.every((r) => !r.me_done && r.questions.length === 0),
  );
  const RESULT = { won: "Gewonnen! 🎉", lost: "Verloren", draw: "Unentschieden" };
</script>

<div class="page stack">
  <div class="row"><a href="#/" class="btn ghost small">← Duelle</a></div>
  {#if error}<div class="error">{error}</div>{/if}

  {#if duel}
    <div class="versus card">
      <div class="side">
        <Avatar emoji={duel.me.avatar_emoji} color={duel.me.avatar_color} size={56} />
        <strong>Du</strong>
      </div>
      <div class="big-score">{duel.score.me}<span class="muted"> : </span>{duel.score.opp}</div>
      <div class="side">
        <Avatar emoji={duel.opponent.avatar_emoji} color={duel.opponent.avatar_color} size={56} />
        <strong>{duel.opponent.display_name}</strong>
      </div>
    </div>

    {#if duel.status === "finished"}
      <div class="card center stack">
        <Owl mood={duel.result === "won" ? "happy" : duel.result === "lost" ? "sad" : "neutral"} size={90} />
        <h2>{RESULT[duel.result ?? "draw"]}</h2>
        {#if duel.finish_reason === "timeout"}<p class="small muted">Durch Zeitüberschreitung entschieden.</p>{/if}
        {#if duel.elo_delta !== null}
          <span class="pill">{duel.elo_delta > 0 ? "+" : ""}{duel.elo_delta} Elo</span>
        {/if}
        <button class="btn peach" disabled={busy} onclick={rematch}>🔁 Revanche</button>
      </div>
    {:else if duel.status === "expired"}
      <div class="notice center">Dieses Duell ist verfallen.</div>
    {:else if duel.status === "declined"}
      <div class="notice center">Die Herausforderung wurde abgelehnt.</div>
    {:else if duel.my_turn}
      <a class="btn peach" href={"#/play/" + duel.id}>▶️ {isNewChallenge ? "Herausforderung annehmen" : "Weiterspielen"}</a>
      <p class="small muted center">{timeLeft(duel.turn_deadline)} für deinen Zug</p>
      {#if isNewChallenge}
        <button class="btn ghost small" disabled={busy} onclick={decline}>Ablehnen</button>
      {/if}
    {:else}
      <div class="notice center">⏳ {duel.opponent.display_name} ist dran · {timeLeft(duel.turn_deadline)}</div>
    {/if}

    <div class="rounds">
      {#each [1, 2, 3, 4, 5, 6] as n (n)}
        {@const r = duel.rounds.find((x) => x.round_no === n)}
        <div class="round card">
          <div class="dots">
            {#if r}{#each dots(r, "me") as d, i (i)}
              <button class="dot {d}" disabled={!r.questions[i]} onclick={() => (detail = r.questions[i])} aria-label="Frage {i + 1}"></button>
            {/each}{:else}<span class="dot empty"></span><span class="dot empty"></span><span class="dot empty"></span>{/if}
          </div>
          <div class="cat">
            {#if r?.category}<span class="emoji">{r.category.emoji}</span><span class="small">{r.category.name}</span>
            {:else}<span class="small muted">Runde {n}</span>{/if}
          </div>
          <div class="dots">
            {#if r}{#each dots(r, "opp") as d, i (i)}<span class="dot {d}"></span>{/each}
            {:else}<span class="dot empty"></span><span class="dot empty"></span><span class="dot empty"></span>{/if}
          </div>
        </div>
      {/each}
    </div>
    <p class="small muted center">Tipp: Tippe auf deine Kreise, um Fragen, Lösungen und Erklärungen nachzulesen.</p>
  {/if}
</div>

{#if detail && duel}
  <div class="backdrop" role="presentation" onclick={() => (detail = null)}>
    <div class="sheet card" role="dialog" aria-modal="true" tabindex="-1" onclick={(e) => e.stopPropagation()} onkeydown={() => {}}>
      <AnswerReview
        questionId={detail.question_id}
        text={detail.text}
        answers={detail.answers}
        correctIndex={detail.correct_index}
        myChoice={detail.my_choice}
        oppChoice={detail.opp ? detail.opp.choice : undefined}
        oppName={duel.opponent.display_name}
        explanation={detail.explanation}
        sourceUrl={detail.source_url}
        sourceNote={detail.source_note}
        alreadyReported={reported.has(detail.question_id)}
      />
      <button class="btn secondary" onclick={() => (detail = null)}>Schließen</button>
    </div>
  </div>
{/if}

<style>
  .versus { display: flex; align-items: center; justify-content: space-between; }
  .side { display: flex; flex-direction: column; align-items: center; gap: 4px; width: 33%; text-align: center; }
  .big-score { font-size: 2.2rem; font-weight: 800; }
  .rounds { display: flex; flex-direction: column; gap: 8px; }
  .round { display: flex; align-items: center; justify-content: space-between; padding: 10px 14px; }
  .cat { display: flex; flex-direction: column; align-items: center; text-align: center; flex: 1; }
  .emoji { font-size: 1.4rem; }
  .dots { display: flex; gap: 6px; }
  .dot { width: 18px; height: 18px; border-radius: 50%; border: 0; padding: 0; background: var(--line); }
  button.dot { cursor: pointer; }
  .dot.ok { background: var(--mint-strong); }
  .dot.bad { background: var(--rose-strong); }
  .dot.hidden { background: var(--lilac); opacity: 0.5; }
  .backdrop {
    position: fixed; inset: 0; z-index: 50; background: rgba(31, 26, 46, 0.45);
    display: flex; align-items: flex-end; justify-content: center;
    padding: 12px 12px calc(12px + var(--safe-bottom));
  }
  .sheet { width: 100%; max-width: 520px; max-height: 88dvh; overflow: auto; display: flex; flex-direction: column; gap: 12px; animation: pop 0.18s ease; border-radius: var(--radius-l); }
  a.btn { display: block; text-align: center; text-decoration: none; }
</style>
