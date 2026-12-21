export function timeLeft(deadline: string | null): string {
  if (!deadline) return "";
  const ms = new Date(deadline).getTime() - Date.now();
  if (ms <= 0) return "Zeit abgelaufen";
  const h = Math.floor(ms / 3_600_000);
  if (h >= 24) return `noch ${Math.floor(h / 24)} T ${h % 24} h`;
  if (h >= 1) return `noch ${h} h`;
  return `noch ${Math.max(1, Math.floor(ms / 60_000))} min`;
}

export function relDate(iso: string | null): string {
  if (!iso) return "";
  const d = new Date(iso);
  const days = Math.floor((Date.now() - d.getTime()) / 86_400_000);
  if (days <= 0) return "heute";
  if (days === 1) return "gestern";
  if (days < 7) return `vor ${days} Tagen`;
  return d.toLocaleDateString("de-DE", { day: "numeric", month: "short" });
}

export const pct = (a: number, b: number) => (b > 0 ? Math.round((a / b) * 100) : 0);

export function isIOS(): boolean {
  return /iphone|ipad|ipod/i.test(navigator.userAgent) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
}

export function isStandalone(): boolean {
  return window.matchMedia("(display-mode: standalone)").matches ||
    (navigator as unknown as { standalone?: boolean }).standalone === true;
}

export const LETTERS = ["A", "B", "C", "D"];
