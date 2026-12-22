<script lang="ts">
  import { adminApi, errorMessage, REPORT_REASONS, type AdminQuestion, type AdminUser, type Invite, type QuestionStats } from "../lib/api";
  import { LETTERS, relDate } from "../lib/format";
  import Avatar from "../components/Avatar.svelte";

  let tab = $state<"reports" | "invites" | "users" | "questions">("reports");
  let error = $state("");
  let info = $state("");

  let reports = $state<AdminQuestion[]>([]);
  let invites = $state<Invite[]>([]);
  let users = $state<AdminUser[]>([]);
  let stats = $state<QuestionStats>([]);
  let note = $state("");
  let editing = $state<AdminQuestion | null>(null);

  const reasonLabel = (r: string) => REPORT_REASONS.find((x) => x.value === r)?.label ?? r;
  const appUrl = location.origin + location.pathname;

  async function run(fn: () => Promise<unknown>) {
    error = "";
    try {
      await fn();
    } catch (e) {
      error = errorMessage(e);
    }
  }

  const loaders = {
    reports: async () => (reports = await adminApi.listReports()),
    invites: async () => (invites = await adminApi.listInvites()),
    users: async () => (users = await adminApi.listUsers()),
    questions: async () => (stats = await adminApi.questionStats()),
  };
  $effect(() => {
    const t = tab;
    info = "";
    run(loaders[t]);
  });

  async function createInvite() {
    await run(async () => {
      const code = await adminApi.createInvite(note.trim() || null);
      note = "";
      await loaders.invites();
      await copyLink(code);
    });
  }
  async function copyLink(code: string) {
    const link = `${appUrl}#/join?code=${code}`;
    try {
      if (navigator.share) await navigator.share({ title: "Einladung zu Quodlibet", text: `Dein Einladungscode: ${code}`, url: link });
      else {
        await navigator.clipboard.writeText(`Einladung zu Quodlibet – Code ${code}: ${link}`);
        info = "Einladungslink kopiert ✓";
      }
    } catch { /* abgebrochen */ }
  }
  async function resetPw(u: AdminUser) {
    if (!confirm(`Neues Passwort für ${u.display_name} erzeugen?`)) return;
    await run(async () => {
      const pw = await adminApi.resetPassword(u.id);
      prompt(`Neues Passwort für @${u.username} (bitte weitergeben, ${u.display_name} sollte es danach im Profil ändern):`, pw);
    });
  }
  async function setStatus(q: AdminQuestion, s: AdminQuestion["status"]) {
    await run(async () => {
      await adminApi.setQuestionStatus(q.id, s);
      if (s === "active" || s === "retired") await adminApi.resolveReports(q.id, s === "active" ? "geprüft, ok" : "entfernt");
      await loaders.reports();
    });
  }
  async function saveEdit() {
    if (!editing) return;
    const q = editing;
    await run(async () => {
      await adminApi.updateQuestion(q);
      await adminApi.setQuestionStatus(q.id, "active");
      await adminApi.resolveReports(q.id, "korrigiert");
      editing = null;
      await loaders.reports();
    });
  }
</script>

<div class="page stack">
  <h1>Admin</h1>
  <div class="tabs">
    {#each [["reports", "🚩 Meldungen"], ["invites", "✉️ Einladungen"], ["users", "👥 Nutzer"], ["questions", "❓ Fragen"]] as [k, l] (k)}
      <button class:active={tab === k} onclick={() => (tab = k as typeof tab)}>{l}</button>
    {/each}
  </div>
  {#if error}<div class="error">{error}</div>{/if}
  {#if info}<div class="notice">{info}</div>{/if}

  {#if tab === "reports"}
    {#each reports as q (q.id)}
      <div class="card stack">
        <div class="row small">
          <span>{q.category.emoji} {q.category.name} · Stufe {q.difficulty} · #{q.id}</span>
          <span class="spacer"></span>
          <span class="pill" class:susp={q.status === "suspended"}>{q.status === "suspended" ? "pausiert" : q.status}</span>
        </div>
        <strong>{q.text}</strong>
        <ol class="ans">
          {#each q.answers as a, i (i)}<li class:correct={i === q.correct_index}>{a}</li>{/each}
        </ol>
        {#if q.explanation}<p class="small muted">💡 {q.explanation}</p>{/if}
        {#if q.source_url}<a class="small" href={q.source_url} target="_blank" rel="noopener noreferrer">Quelle ↗</a>{/if}
        <p class="small muted">{q.times_correct}/{q.times_answered} richtig beantwortet</p>
        {#each q.reports ?? [] as r (r.id)}
          <div class="notice small">
            <b>{r.reporter.display_name}</b>: {reasonLabel(r.reason)}
            {#if r.suggested_index !== null} · schlägt <b>{LETTERS[r.suggested_index]}</b> vor{/if}
            {#if r.comment}<br />„{r.comment}“{/if}
            <span class="muted"> · {relDate(r.created_at)}</span>
          </div>
        {/each}
        <div class="row wrap">
          <button class="btn small" onclick={() => setStatus(q, "active")}>✓ Passt so</button>
          <button class="btn small secondary" onclick={() => (editing = JSON.parse(JSON.stringify(q)))}>✎ Korrigieren</button>
          {#if q.status !== "suspended"}<button class="btn small secondary" onclick={() => setStatus(q, "suspended")}>⏸ Pausieren</button>{/if}
          <button class="btn small danger" onclick={() => setStatus(q, "retired")}>🗑 Entfernen</button>
        </div>
      </div>
    {:else}
      <p class="muted">Keine offenen Meldungen. 🎉</p>
    {/each}
  {:else if tab === "invites"}
    <div class="card stack">
      <label class="field">Notiz (für wen?)<input bind:value={note} maxlength="100" placeholder="z. B. Onkel Paul" /></label>
      <button class="btn peach" onclick={createInvite}>Einladung erstellen & teilen</button>
      <p class="small muted">Codes gelten 14 Tage und nur einmal.</p>
    </div>
    {#each invites as i (i.code)}
      <div class="card row">
        <div class="spacer">
          <code>{i.code}</code> {i.note ? `· ${i.note}` : ""}
          <div class="small muted">
            {#if i.used_by}eingelöst von {i.used_by.display_name}
            {:else if new Date(i.expires_at) < new Date()}abgelaufen
            {:else}offen bis {new Date(i.expires_at).toLocaleDateString("de-DE")}{/if}
          </div>
        </div>
        {#if !i.used_by}
          <button class="btn small ghost" onclick={() => copyLink(i.code)}>Teilen</button>
          <button class="btn small ghost" onclick={() => run(async () => { await adminApi.deleteInvite(i.code); await loaders.invites(); })}>✕</button>
        {/if}
      </div>
    {/each}
  {:else if tab === "users"}
    {#each users as u (u.id)}
      <div class="card row">
        <Avatar emoji={u.avatar_emoji} color={u.avatar_color} size={38} />
        <div class="spacer">
          <strong>{u.display_name}</strong> {u.is_admin ? "🛠️" : ""}
          <div class="small muted">@{u.username} · {u.games} Spiele · aktiv {relDate(u.last_active_at) || "nie"}</div>
        </div>
        <button class="btn small ghost" onclick={() => resetPw(u)}>🔑 PW</button>
      </div>
    {/each}
  {:else if tab === "questions"}
    <a href="#/practice" class="btn secondary">🎓 Üben ohne Gegner</a>
    <p class="small muted">Zählt für nichts (kein Elo, keine Statistik). Fehler beim Üben über „Frage melden“ – landen hier unter Meldungen.</p>
    <p class="small muted">Aktive Fragen pro Kategorie (Stufe 1 / 2 / 3). Für ein Duell braucht eine Kategorie mindestens 3.</p>
    {#each stats as s (s.category.id)}
      <div class="card row small">
        <span class="spacer">{s.category.emoji} {s.category.name}</span>
        <span>{s.active_by_difficulty["1"]} / {s.active_by_difficulty["2"]} / {s.active_by_difficulty["3"]}</span>
        <b class:low={s.active < 3}>{s.active}</b>
        {#if s.suspended}<span class="pill susp">{s.suspended} pausiert</span>{/if}
      </div>
    {/each}
    <p class="small muted">Neue Fragen kommen per Import-Skript (siehe README).</p>
  {/if}
</div>

{#if editing}
  {@const e = editing}
  <div class="backdrop" role="presentation">
    <div class="sheet card stack">
      <h2>Frage #{e.id} korrigieren</h2>
      <label class="field">Frage<textarea rows="3" bind:value={e.text}></textarea></label>
      {#each [0, 1, 2, 3] as i (i)}
        <label class="field row">
          <input type="radio" name="correct" checked={e.correct_index === i} onchange={() => (e.correct_index = i)} style="width:auto" />
          <input bind:value={e.answers[i]} />
        </label>
      {/each}
      <label class="field">Erklärung<textarea rows="3" bind:value={e.explanation}></textarea></label>
      <label class="field">Quelle (URL)<input bind:value={e.source_url} /></label>
      <label class="field">Schwierigkeit
        <select bind:value={e.difficulty}><option value={1}>1</option><option value={2}>2</option><option value={3}>3</option></select>
      </label>
      <p class="small muted">Bereits gespielte Duelle werden nicht neu bewertet.</p>
      <div class="row">
        <button class="btn secondary" onclick={() => (editing = null)}>Abbrechen</button>
        <button class="btn" onclick={saveEdit}>Speichern & freigeben</button>
      </div>
    </div>
  </div>
{/if}

<style>
  .tabs { display: flex; gap: 6px; overflow-x: auto; }
  .tabs button {
    border: 0; border-radius: 999px; padding: 8px 14px; font: inherit; font-weight: 700; font-size: 0.9rem;
    background: var(--surface); color: var(--text-soft); white-space: nowrap; cursor: pointer;
  }
  .tabs button.active { background: var(--lilac-strong); color: #fff; }
  .ans { margin: 0; padding-left: 1.4em; list-style: upper-alpha; }
  .ans li.correct { color: var(--correct-fg); font-weight: 800; }
  .wrap { flex-wrap: wrap; }
  .pill.susp { background: var(--wrong-bg); color: var(--wrong-fg); }
  .low { color: var(--rose-strong); }
  code { font-weight: 800; letter-spacing: 1px; }
  .backdrop {
    position: fixed; inset: 0; z-index: 50; background: rgba(31, 26, 46, 0.45);
    display: flex; align-items: flex-end; justify-content: center;
    padding: 12px 12px calc(12px + var(--safe-bottom));
  }
  .sheet { width: 100%; max-width: 520px; max-height: 90dvh; overflow: auto; border-radius: var(--radius-l); }
</style>
