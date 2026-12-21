import type { Session } from "@supabase/supabase-js";
import { supabase } from "./supabase";
import type { Profile } from "./api";
import { resyncPush } from "./push";

type MyProfile = Profile & { is_admin: boolean };

export const auth = $state<{ ready: boolean; session: Session | null; profile: MyProfile | null }>({
  ready: false,
  session: null,
  profile: null,
});

export async function loadProfile() {
  const uid = auth.session?.user.id;
  if (!uid) {
    auth.profile = null;
    return;
  }
  const { data, error } = await supabase
    .from("profiles")
    .select("id, username, display_name, avatar_emoji, avatar_color, elo, is_admin")
    .eq("id", uid)
    .maybeSingle();
  auth.profile = (data as MyProfile) ?? null;
  // Sitzung zu einem nicht (mehr) existierenden Konto → sauber abmelden
  // (nur wenn die Abfrage selbst geklappt hat – nicht bei Netzwerkfehlern)
  if (!data && !error) await supabase.auth.signOut();
}

export async function initAuth() {
  const { data } = await supabase.auth.getSession();
  auth.session = data.session;
  await loadProfile();
  auth.ready = true;
  supabase.auth.onAuthStateChange((event, session) => {
    auth.session = session;
    if (event === "SIGNED_IN" || event === "SIGNED_OUT" || event === "USER_UPDATED") {
      // außerhalb des Callbacks laden (supabase-js-Empfehlung)
      setTimeout(loadProfile, 0);
    }
    if (event === "SIGNED_IN") setTimeout(resyncPush, 0);
  });
}
