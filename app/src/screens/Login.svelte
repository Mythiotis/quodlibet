<script lang="ts">
  import { supabase, usernameToEmail } from "../lib/supabase";
  import { errorMessage } from "../lib/api";
  import Owl from "../components/Owl.svelte";
  import InstallHint from "../components/InstallHint.svelte";

  let username = $state("");
  let password = $state("");
  let busy = $state(false);
  let error = $state("");

  async function login(e: SubmitEvent) {
    e.preventDefault();
    busy = true;
    error = "";
    const { error: err } = await supabase.auth.signInWithPassword({
      email: usernameToEmail(username),
      password,
    });
    busy = false;
    if (err) error = errorMessage(err);
  }
</script>

<div class="page stack">
  <div class="hero center">
    <Owl size={130} />
    <h1>Quodlibet</h1>
    <p class="muted">Quiz-Duelle über alles Wissenswerte</p>
  </div>

  <form class="card stack" onsubmit={login}>
    <label class="field">
      Benutzername
      <input bind:value={username} autocomplete="username" autocapitalize="none" spellcheck="false" required />
    </label>
    <label class="field">
      Passwort
      <input type="password" bind:value={password} autocomplete="current-password" required />
    </label>
    {#if error}<div class="error">{error}</div>{/if}
    <button class="btn" disabled={busy}>{busy ? "Moment…" : "Anmelden"}</button>
  </form>

  <a class="btn secondary" href="#/join">Ich habe einen Einladungscode</a>
  <p class="small muted center">Passwort vergessen? Frag den Admin – er setzt dir ein neues.</p>
  <InstallHint />
</div>

<style>
  .hero { padding: 24px 0 8px; }
  a.btn { text-align: center; text-decoration: none; display: block; }
</style>
