<script lang="ts">
  import { router } from "../lib/router.svelte";
  import { supabase, usernameToEmail } from "../lib/supabase";
  import { api, errorMessage } from "../lib/api";
  import Owl from "../components/Owl.svelte";

  let code = $state(router.route.query.get("code") ?? "");
  let username = $state("");
  let displayName = $state("");
  let password = $state("");
  let password2 = $state("");
  let busy = $state(false);
  let error = $state("");

  async function join(e: SubmitEvent) {
    e.preventDefault();
    error = "";
    const u = username.trim().toLowerCase();
    if (!/^[a-z0-9_]{3,20}$/.test(u)) return (error = errorMessage("USERNAME_INVALID"));
    if (password.length < 8) return (error = errorMessage("PASSWORD_INVALID"));
    if (password !== password2) return (error = "Die Passwörter stimmen nicht überein.");
    busy = true;
    try {
      await api.redeemInvite({ code: code.trim(), username: u, display_name: displayName.trim() || u, password });
      const { error: err } = await supabase.auth.signInWithPassword({ email: usernameToEmail(u), password });
      if (err) throw err;
    } catch (e) {
      error = errorMessage(e);
    } finally {
      busy = false;
    }
  }
</script>

<div class="page stack">
  <div class="center">
    <Owl mood="happy" size={110} />
    <h1>Willkommen!</h1>
    <p class="muted">Leg dein Konto mit deinem Einladungscode an.</p>
  </div>

  <form class="card stack" onsubmit={join}>
    <label class="field">
      Einladungscode
      <input bind:value={code} autocapitalize="characters" autocomplete="off" spellcheck="false" required />
    </label>
    <label class="field">
      Benutzername <span class="small muted">(zum Anmelden, a–z, 0–9, _)</span>
      <input bind:value={username} autocomplete="username" autocapitalize="none" spellcheck="false" required />
    </label>
    <label class="field">
      Anzeigename <span class="small muted">(sehen die anderen)</span>
      <input bind:value={displayName} maxlength="30" placeholder="z. B. Tante Maria" />
    </label>
    <label class="field">
      Passwort <span class="small muted">(mind. 8 Zeichen)</span>
      <input type="password" bind:value={password} autocomplete="new-password" required />
    </label>
    <label class="field">
      Passwort wiederholen
      <input type="password" bind:value={password2} autocomplete="new-password" required />
    </label>
    {#if error}<div class="error">{error}</div>{/if}
    <button class="btn" disabled={busy}>{busy ? "Moment…" : "Konto anlegen"}</button>
  </form>
  <p class="small muted center">Merk dir Benutzername und Passwort – es gibt keine E-Mail-Wiederherstellung.</p>
  <a href="#/login" class="center">Ich habe schon ein Konto</a>
</div>
