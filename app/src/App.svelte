<script lang="ts">
  import { router, go } from "./lib/router.svelte";
  import { auth } from "./lib/session.svelte";
  import { api } from "./lib/api";
  import BottomNav from "./components/BottomNav.svelte";
  import Owl from "./components/Owl.svelte";
  import Login from "./screens/Login.svelte";
  import Join from "./screens/Join.svelte";
  import Home from "./screens/Home.svelte";
  import NewDuel from "./screens/NewDuel.svelte";
  import DuelView from "./screens/DuelView.svelte";
  import Play from "./screens/Play.svelte";
  import Ranking from "./screens/Ranking.svelte";
  import Stats from "./screens/Stats.svelte";
  import Profile from "./screens/Profile.svelte";
  import Admin from "./screens/Admin.svelte";
  import Practice from "./screens/Practice.svelte";

  const PUBLIC = new Set(["login", "join"]);

  // Zugangsschutz: ohne Sitzung nur Login/Beitreten
  $effect(() => {
    if (!auth.ready) return;
    const name = router.route.name;
    if (!auth.session && !PUBLIC.has(name)) go("/login", true);
    else if (auth.session && PUBLIC.has(name)) go("/", true);
  });

  // Aktivität melden (für Zufallsgegner)
  $effect(() => {
    if (auth.session) api.touchActivity().catch(() => {});
  });

  let showNav = $derived(auth.session && router.route.name !== "play" && router.route.name !== "practice");
</script>

{#if !auth.ready}
  <div class="splash"><Owl mood="sleepy" size={120} /></div>
{:else}
  {#key router.route.name + (router.route.params.id ?? "")}
    {#if router.route.name === "login"}<Login />
    {:else if router.route.name === "join"}<Join />
    {:else if !auth.session}<div></div>
    {:else if router.route.name === "home"}<Home />
    {:else if router.route.name === "new"}<NewDuel />
    {:else if router.route.name === "duel"}<DuelView id={router.route.params.id} />
    {:else if router.route.name === "play"}<Play id={router.route.params.id} />
    {:else if router.route.name === "ranking"}<Ranking />
    {:else if router.route.name === "stats"}<Stats />
    {:else if router.route.name === "profile"}<Profile />
    {:else if router.route.name === "admin" && auth.profile?.is_admin}<Admin />
    {:else if router.route.name === "practice" && auth.profile?.is_admin}<Practice />
    {:else}
      <div class="page center stack">
        <Owl mood="thinking" />
        <p>Diese Seite gibt es nicht.</p>
        <a href="#/">Zur Startseite</a>
      </div>
    {/if}
  {/key}
  {#if showNav}<BottomNav />{/if}
{/if}

<style>
  .splash { min-height: 100dvh; display: grid; place-items: center; }
</style>
