// Prüft die Web-Push-Nachrichten unabhängig von echten Geräten: Wir spielen den Browser
// (Schlüsselpaar des Abos), lassen web-push mit genau den Optionen der Edge Function
// verschlüsseln und entschlüsseln mit http_ece (Referenz-Implementierung von Mozilla).
// Zusätzlich wird die VAPID-Signatur (RFC 8292) geprüft.
import { createECDH, randomBytes, webcrypto } from "node:crypto";
import { describe, expect, it } from "vitest";
import * as webpush from "web-push";
// @ts-expect-error – http_ece hat keine Typdefinitionen
import * as ece from "http_ece";
import { buildMessage } from "../supabase/functions/push-dispatch/messages";

const APP_URL = "https://mythiotis.github.io/quodlibet/";

describe("Web Push (wie in push-dispatch)", () => {
  for (const endpoint of [
    "https://web.push.apple.com/QGuQyavXutnMH",
    "https://fcm.googleapis.com/fcm/send/abc123",
    "https://updates.push.services.mozilla.com/wpush/v2/xyz",
  ]) {
    it(`verschlüsselt (aes128gcm) und signiert korrekt für ${new URL(endpoint).host}`, async () => {
      const vapid = webpush.generateVAPIDKeys();
      const ua = createECDH("prime256v1");
      ua.generateKeys();
      const auth = randomBytes(16);
      const duelId = "11111111-2222-3333-4444-555555555555";
      const msg = buildMessage("your_turn", { opponent: "Änne" }, APP_URL, duelId);

      const req = webpush.generateRequestDetails(
        { endpoint, keys: { p256dh: ua.getPublicKey().toString("base64url"), auth: auth.toString("base64url") } },
        JSON.stringify(msg),
        {
          vapidDetails: { subject: APP_URL, publicKey: vapid.publicKey, privateKey: vapid.privateKey },
          TTL: 86400,
          urgency: "normal",
          contentEncoding: "aes128gcm",
          topic: duelId.replaceAll("-", ""),
        },
      );
      const h = req.headers as Record<string, string>;
      expect(req.method).toBe("POST");
      expect(h["Content-Encoding"]).toBe("aes128gcm");
      expect(h.TTL).toBe(86400);
      expect(h.Topic).toBe("11111111222233334444555555555555");

      // wie ein Browser entschlüsseln
      const plain = ece.decrypt(Buffer.from(req.body as Uint8Array), {
        version: "aes128gcm",
        privateKey: ua,
        authSecret: auth.toString("base64url"),
      });
      expect(JSON.parse(plain.toString("utf8"))).toEqual(msg);

      // VAPID prüfen
      const m = String(h.Authorization).match(/^vapid t=([^,]+), k=(.+)$/);
      expect(m).not.toBeNull();
      const [hdr, claims, sig] = m![1].split(".");
      const key = await webcrypto.subtle.importKey("raw", Buffer.from(m![2], "base64url"),
        { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
      const valid = await webcrypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key,
        Buffer.from(sig, "base64url"), new TextEncoder().encode(`${hdr}.${claims}`));
      expect(valid).toBe(true);
      const c = JSON.parse(Buffer.from(claims, "base64url").toString());
      expect(c.aud).toBe(new URL(endpoint).origin);
      expect(c.sub).toBe(APP_URL);
      expect(c.exp * 1000).toBeGreaterThan(Date.now());
      expect(c.exp * 1000).toBeLessThanOrEqual(Date.now() + 24 * 3600 * 1000 + 1000);
    });
  }
});

describe("Benachrichtigungstexte", () => {
  it("verlinkt auf das Duell und gruppiert pro Duell", () => {
    const m = buildMessage("new_challenge", { opponent: "Bert" }, APP_URL, "abc");
    expect(m.url).toBe("https://mythiotis.github.io/quodlibet/#/duel/abc");
    expect(m.tag).toBe("duel-abc");
    expect(m.body).toContain("Bert");
  });
  it("unterscheidet Sieg, Niederlage, Remis und Zeitablauf", () => {
    expect(buildMessage("duel_finished", { opponent: "B", result: "won" }, APP_URL, "x").title).toContain("Gewonnen");
    expect(buildMessage("duel_finished", { opponent: "B", result: "lost", reason: "timeout" }, APP_URL, "x").body).toContain("Zeitablauf");
    expect(buildMessage("duel_finished", { opponent: "B", result: "draw" }, APP_URL, "x").title).toContain("Unentschieden");
  });
  it("Erinnerung nennt die Restzeit", () => {
    expect(buildMessage("reminder", { opponent: "B", hours_left: 24 }, APP_URL, "x").body).toContain("24 Stunden");
  });
  it("hat einen Fallback für unbekannte Arten", () => {
    expect(buildMessage("irgendwas", null, APP_URL, null).url).toBe(APP_URL);
  });
});
