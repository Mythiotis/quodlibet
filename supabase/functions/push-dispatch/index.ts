// Versendet fällige Benachrichtigungen aus der Outbox per Web Push (VAPID, RFC 8291/8292).
// Aufruf nur durch die Datenbank (pg_net) mit geheimem Header – nicht öffentlich nutzbar.
//
// Verschlüsselung: aes128gcm (RFC 8291) – von Apple, Google und Mozilla unterstützt.
// Bibliothek: web-push (generateRequestDetails, Versand selbst per fetch).
//
// Benötigte Supabase-Secrets (nie im Repo):
//   VAPID_PUBLIC_KEY      – öffentlicher VAPID-Schlüssel (base64url), auch in app/.env.production
//   VAPID_PRIVATE_KEY     – privater VAPID-Schlüssel (base64url)
//   PUSH_DISPATCH_SECRET  – identisch mit dem Vault-Eintrag quodlibet_push_secret
//   APP_URL               – optional, Standard: https://mythiotis.github.io/quodlibet/
import * as webpush from "npm:web-push@4.0.0";
import { adminClient, json } from "../_shared/util.ts";
import { buildMessage, type NotificationPayload } from "./messages.ts";

const APP_URL = Deno.env.get("APP_URL") ?? "https://mythiotis.github.io/quodlibet/";

type Claimed = { id: number; user_id: string; kind: string; duel_id: string | null; payload: NotificationPayload; attempts: number };
type Sub = { id: number; user_id: string; endpoint: string; p256dh: string; auth: string; failure_count: number };

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_DISPATCH_SECRET") ?? "";
  if (!secret || !timingSafeEqual(req.headers.get("x-dispatch-secret") ?? "", secret)) {
    return json({ error: "FORBIDDEN" }, 403);
  }
  const vapidPublic = Deno.env.get("VAPID_PUBLIC_KEY");
  const vapidPrivate = Deno.env.get("VAPID_PRIVATE_KEY");
  if (!vapidPublic || !vapidPrivate) return json({ error: "VAPID-Schlüssel fehlen" }, 500);

  const db = adminClient();
  const { data: batch, error } = await db.rpc("push_claim_batch", { p_limit: 100 });
  if (error) return json({ error: error.message }, 500);
  const items = (batch ?? []) as Claimed[];
  if (items.length === 0) return json({ processed: 0 });

  const userIds = [...new Set(items.map((n) => n.user_id))];
  const { data: subsData, error: subErr } = await db
    .from("push_subscriptions")
    .select("id, user_id, endpoint, p256dh, auth, failure_count")
    .in("user_id", userIds);
  if (subErr) return json({ error: subErr.message }, 500);
  const subs = (subsData ?? []) as Sub[];

  let delivered = 0;
  for (const n of items) {
    const msg = buildMessage(n.kind, n.payload, APP_URL, n.duel_id);
    const mine = subs.filter((s) => s.user_id === n.user_id);
    if (mine.length === 0) {
      await db.from("notifications").update({ sent_at: new Date().toISOString(), last_error: "kein Gerät registriert" }).eq("id", n.id);
      continue;
    }

    const errors: string[] = [];
    let ok = 0;
    for (const s of mine) {
      try {
        const req = webpush.generateRequestDetails(
          { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          JSON.stringify(msg),
          {
            vapidDetails: { subject: APP_URL, publicKey: vapidPublic, privateKey: vapidPrivate },
            TTL: 86400,
            urgency: "high", // sonst halten Android (Doze) und iOS die Nachricht im Energiesparmodus zurück
            contentEncoding: "aes128gcm",
            ...(n.duel_id ? { topic: n.duel_id.replaceAll("-", "") } : {}),
          },
        );
        const res = await fetch(req.endpoint, { method: "POST", headers: req.headers as Record<string, string>, body: req.body as Uint8Array });
        await res.body?.cancel();
        if (res.ok) {
          ok++;
          await db.from("push_subscriptions").update({ last_success_at: new Date().toISOString(), failure_count: 0 }).eq("id", s.id);
        } else if (res.status === 404 || res.status === 410) {
          // Abo existiert nicht mehr (App gelöscht, Berechtigung entzogen)
          await db.from("push_subscriptions").delete().eq("id", s.id);
        } else {
          errors.push(`HTTP ${res.status}`);
          if (s.failure_count + 1 >= 20) await db.from("push_subscriptions").delete().eq("id", s.id);
          else await db.from("push_subscriptions").update({ failure_count: s.failure_count + 1 }).eq("id", s.id);
        }
      } catch (e) {
        errors.push(e instanceof Error ? e.message : String(e));
      }
    }

    if (ok > 0 || errors.length === 0) {
      delivered++;
      await db.from("notifications")
        .update({ sent_at: new Date().toISOString(), last_error: errors.length ? errors.join("; ").slice(0, 500) : null })
        .eq("id", n.id);
    } else {
      // bleibt offen → wird nach 5 Minuten erneut versucht (max. 5 Versuche)
      await db.from("notifications").update({ last_error: errors.join("; ").slice(0, 500) }).eq("id", n.id);
    }
  }

  return json({ processed: items.length, delivered });
});
