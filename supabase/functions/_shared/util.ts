// Gemeinsame Helfer für Edge Functions.
// Secrets kommen ausschließlich aus der Laufzeitumgebung (Supabase), nie aus dem Repo.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

export const EMAIL_DOMAIN = "users.quodlibet.invalid";

export const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** Secret Key: neues Format (SUPABASE_SECRET_KEYS) mit Fallback auf den Legacy-service_role-Key. */
function secretKey(): string {
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try {
      const k = JSON.parse(raw)?.default;
      if (typeof k === "string" && k) return k;
    } catch { /* ignorieren, Fallback */ }
  }
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  throw new Error("Kein Secret Key in der Umgebung");
}

export function adminClient(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, secretKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** Prüft das Benutzer-JWT aus dem Authorization-Header. Gibt die User-ID zurück oder null. */
export async function callerId(req: Request, admin: SupabaseClient): Promise<string | null> {
  const auth = req.headers.get("Authorization") ?? "";
  const token = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return null;
  return data.user.id;
}
