// Admin-Aktionen, die den Secret Key brauchen. Aktuell: Passwort zurücksetzen.
// Der Aufrufer muss angemeldet sein und profiles.is_admin = true haben.
import { adminClient, callerId, corsHeaders, json } from "../_shared/util.ts";

// Gut lesbares Einmal-Passwort (ohne verwechselbare Zeichen), zum Weitergeben per Messenger
function tempPassword(): string {
  const alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(12));
  const chars = Array.from(bytes, (b) => alphabet[b % alphabet.length]);
  return `${chars.slice(0, 4).join("")}-${chars.slice(4, 8).join("")}-${chars.slice(8).join("")}`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const admin = adminClient();
  const uid = await callerId(req, admin);
  if (!uid) return json({ error: "NOT_AUTHENTICATED" }, 401);

  const { data: me } = await admin.from("profiles").select("is_admin").eq("id", uid).single();
  if (!me?.is_admin) return json({ error: "FORBIDDEN" }, 403);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "INVALID_REQUEST" }, 400);
  }

  if (body.action === "reset_password") {
    const userId = String(body.user_id ?? "");
    const { data: target } = await admin.from("profiles").select("id").eq("id", userId).maybeSingle();
    if (!target) return json({ error: "USER_NOT_FOUND" }, 404);
    const password = tempPassword();
    const { error } = await admin.auth.admin.updateUserById(userId, { password });
    if (error) {
      console.error("updateUserById", error.message);
      return json({ error: "SERVER_ERROR" }, 500);
    }
    return json({ ok: true, password });
  }

  return json({ error: "UNKNOWN_ACTION" }, 400);
});
