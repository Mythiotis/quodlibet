// Texte der Push-Benachrichtigungen. Reines Modul ohne Laufzeit-Abhängigkeiten (auch mit Vitest testbar).

export type NotificationPayload = {
  opponent?: string;
  result?: "won" | "lost" | "draw";
  reason?: "completed" | "timeout";
  hours_left?: number;
};

export type PushMessage = { title: string; body: string; url: string; tag: string };

export function buildMessage(
  kind: string,
  payload: NotificationPayload | null,
  appUrl: string,
  duelId: string | null,
): PushMessage {
  const p = payload ?? {};
  const who = p.opponent?.trim() || "Dein Gegner";
  const base = appUrl.endsWith("/") ? appUrl : appUrl + "/";
  const url = duelId ? `${base}#/duel/${duelId}` : base;
  const tag = duelId ? `duel-${duelId}` : `quodlibet-${kind}`;

  switch (kind) {
    case "new_challenge":
      return { title: "⚔️ Neue Herausforderung", body: `${who} fordert dich zum Duell heraus!`, url, tag };
    case "your_turn":
      return { title: "🦉 Du bist dran", body: `${who} hat gespielt – jetzt bist du an der Reihe.`, url, tag };
    case "reminder": {
      const h = p.hours_left ?? 24;
      return { title: "⏰ Erinnerung", body: `Dein Zug gegen ${who} – noch ${h} Stunden, sonst ist das Duell verloren.`, url, tag };
    }
    case "duel_finished": {
      const viaTime = p.reason === "timeout" ? " (durch Zeitablauf)" : "";
      if (p.result === "won") return { title: "🎉 Gewonnen!", body: `Du hast gegen ${who} gewonnen${viaTime}.`, url, tag };
      if (p.result === "draw") return { title: "🤝 Unentschieden", body: `Dein Duell gegen ${who} endet unentschieden.`, url, tag };
      return { title: "Duell beendet", body: `${who} hat gewonnen${viaTime}. Revanche?`, url, tag };
    }
    case "duel_expired":
      return { title: "Herausforderung verfallen", body: `${who} hat nicht rechtzeitig reagiert.`, url, tag };
    case "duel_declined":
      return { title: "Herausforderung abgelehnt", body: `${who} hat deine Herausforderung abgelehnt.`, url, tag };
    default:
      return { title: "Quodlibet", body: "Es gibt Neuigkeiten in deinen Duellen.", url, tag };
  }
}
