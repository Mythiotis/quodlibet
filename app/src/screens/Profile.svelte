<script lang="ts">
  import { supabase } from "../lib/supabase";
  import { auth, loadProfile } from "../lib/session.svelte";
  import { errorMessage } from "../lib/api";
  import Avatar from "../components/Avatar.svelte";
  import InstallHint from "../components/InstallHint.svelte";
  import PushToggle from "../components/PushToggle.svelte";
  import { disablePush } from "../lib/push";

  const EMOJIS = ["🦉", "🦊", "🐻", "🐼", "🐨", "🐯", "🦁", "🐸", "🐙", "🦄", "🐝", "🐢",
                  "🐧", "🦔", "🐳", "🦜", "🌻", "🍀", "🍄", "⭐", "🎓", "📚", "🧠", "☕"];
  const COLORS = ["#F7C8D0", "#FFD8B5", "#FFE59A", "#CFF0D9", "#C6E7FF", "#D9CCF5", "#F3D1F4", "#E8E2D6"];

  let name = $state(auth.profile?.display_name ?? "");
  let emoji = $state(auth.profile?.avatar_emoji ?? "🦉");
  let color = $state(auth.profile?.avatar_color ?? COLORS[0]);
  let msg = $state("");
  let error = $state("");
  let pw = $state("");
  let pw2 = $state("");

  async function save() {
    msg = error = "";
    const { error: err } = await supabase
      .from("profiles")
      .update({ display_name: name.trim(), avatar_emoji: emoji, avatar_color: color })
      .eq("id", auth.profile!.id);
    if (err) error = errorMessage(err);
    else {
      msg = "Gespeichert ✓";
      await loadProfile();
    }
  }

  async function changePw() {
    msg = error = "";
    if (pw.length < 8) return (error = errorMessage("PASSWORD_INVALID"));
    if (pw !== pw2) return (error = "Die Passwörter stimmen nicht überein.");
    const { error: err } = await supabase.auth.updateUser({ password: pw });
    if (err) error = errorMessage(err);
    else {
      msg = "Passwort geändert ✓";
      pw = pw2 = "";
    }
  }

  async function logout() {
    // Benachrichtigungen dieses Geräts gehören zum Konto – beim Abmelden lösen
    await disablePush().catch(() => {});
    await supabase.auth.signOut();
  }
</script>

<div class="page stack">
  <h1>Profil</h1>
  {#if auth.profile}
    <div class="card stack center">
      <Avatar {emoji} {color} size={88} />
      <span class="muted small">@{auth.profile.username}</span>
    </div>

    <div class="card stack">
      <label class="field">
        Anzeigename
        <input bind:value={name} maxlength="30" />
      </label>
      <div class="field">
        Tier / Symbol
        <div class="grid">
          {#each EMOJIS as e (e)}
            <button class="pick" class:sel={e === emoji} onclick={() => (emoji = e)}>{e}</button>
          {/each}
        </div>
      </div>
      <div class="field">
        Farbe
        <div class="grid">
          {#each COLORS as c (c)}
            <button class="pick swatch" class:sel={c === color} style="background:{c}" onclick={() => (color = c)} aria-label="Farbe {c}"></button>
          {/each}
        </div>
      </div>
      <button class="btn" onclick={save}>Speichern</button>
    </div>

    {#if msg}<div class="notice">{msg}</div>{/if}
    {#if error}<div class="error">{error}</div>{/if}

    <PushToggle />

    <InstallHint />

    <details class="card">
      <summary><strong>Passwort ändern</strong></summary>
      <div class="stack" style="margin-top:12px">
        <input type="password" placeholder="Neues Passwort (mind. 8 Zeichen)" bind:value={pw} autocomplete="new-password" />
        <input type="password" placeholder="Wiederholen" bind:value={pw2} autocomplete="new-password" />
        <button class="btn secondary" onclick={changePw}>Passwort ändern</button>
      </div>
    </details>

    <button class="btn secondary" onclick={logout}>Abmelden</button>
  {/if}
</div>

<style>
  .grid { display: grid; grid-template-columns: repeat(8, 1fr); gap: 6px; }
  .pick {
    aspect-ratio: 1; border-radius: 12px; border: 2px solid transparent;
    background: var(--surface-2); font-size: 1.3rem; cursor: pointer; padding: 0;
  }
  .pick.sel { border-color: var(--lilac-strong); transform: scale(1.08); }
  .swatch { border: 2px solid var(--line); }
  summary { cursor: pointer; }
</style>
