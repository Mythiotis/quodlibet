// Registrierung mit Einmal-Einladungscode.
// Öffentliche Registrierung ist in Supabase abgeschaltet; nur diese Funktion legt Konten an
// (mit dem Secret Key). Zusätzlich erzwingt der DB-Trigger _handle_new_user einen gültigen Code.
import { adminClient, corsHeaders, EMAIL_DOMAIN, json } from "../_shared/util.ts";

const USERNAME_RE = /^[a-z0-9_]{3,20}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "INVALID_REQUEST" }, 400);
  }

  const code = String(body.code ?? "").trim().toUpperCase();
  const username = String(body.username ?? "").trim().toLowerCase();
  const displayName = String(body.display_name ?? "").trim() || username;
  const password = String(body.password ?? "");

  if (!USERNAME_RE.test(username)) return json({ error: "USERNAME_INVALID" }, 400);
  if (displayName.length < 1 || displayName.length > 30) return json({ error: "DISPLAY_NAME_INVALID" }, 400);
  if (password.length < 8 || password.length > 72) return json({ error: "PASSWORD_INVALID" }, 400);

  const admin = adminClient();

  const { data: check, error: checkErr } = await admin.rpc("invite_precheck", {
    p_code: code,
    p_username: username,
  });
  if (checkErr) {
    console.error("invite_precheck", checkErr.message);
    return json({ error: "SERVER_ERROR" }, 500);
  }
  if (check !== "OK") return json({ error: check }, 400);

  const { error } = await admin.auth.admin.createUser({
    email: `${username}@${EMAIL_DOMAIN}`,
    password,
    email_confirm: true,
    user_metadata: { username, display_name: displayName, invite_code: code },
  });
  if (error) {
    // Typisch: Code wurde zwischenzeitlich verbraucht (Trigger lehnt ab)
    console.error("createUser", error.message);
    return json({ error: "REGISTRATION_FAILED" }, 409);
  }

  return json({ ok: true });
});
