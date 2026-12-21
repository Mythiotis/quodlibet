<script lang="ts">
  import { router } from "../lib/router.svelte";
  import { auth } from "../lib/session.svelte";

  let items = $derived([
    { href: "/", name: "home", icon: "⚔️", label: "Duelle" },
    { href: "/ranking", name: "ranking", icon: "🏆", label: "Rangliste" },
    { href: "/stats", name: "stats", icon: "📊", label: "Statistik" },
    { href: "/profile", name: "profile", icon: "🦉", label: "Profil" },
    ...(auth.profile?.is_admin ? [{ href: "/admin", name: "admin", icon: "🛠️", label: "Admin" }] : []),
  ]);
</script>

<nav>
  {#each items as it (it.name)}
    <a href={"#" + it.href} class:active={router.route.name === it.name}>
      <span class="icon">{it.icon}</span>
      <span class="label">{it.label}</span>
    </a>
  {/each}
</nav>

<style>
  nav {
    position: fixed;
    left: 0; right: 0; bottom: 0;
    display: flex;
    justify-content: space-around;
    background: var(--surface);
    border-top: 1px solid var(--line);
    padding: 6px 4px calc(6px + var(--safe-bottom));
    z-index: 10;
  }
  a {
    flex: 1;
    display: flex; flex-direction: column; align-items: center;
    text-decoration: none;
    color: var(--text-soft);
    font-size: 0.72rem; font-weight: 700;
    padding: 4px 0;
    border-radius: 14px;
  }
  .icon { font-size: 1.35rem; line-height: 1.3; filter: grayscale(0.6); }
  a.active { color: var(--lilac-strong); background: var(--surface-2); }
  a.active .icon { filter: none; }
</style>
