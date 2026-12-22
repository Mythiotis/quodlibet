// Typisierte Wrapper um die Postgres-RPCs. Der Client schreibt nie direkt in Spieltabellen.
import { supabase } from "./supabase";

export type Profile = {
  id: string;
  username: string;
  display_name: string;
  avatar_emoji: string;
  avatar_color: string;
  elo: number;
};

export type Category = { id: number; slug: string; name: string; emoji: string };

export type DuelListItem = {
  id: string;
  status: "active" | "finished" | "expired" | "declined";
  my_turn: boolean;
  is_new_challenge: boolean;
  opponent: Profile;
  score: { me: number; opp: number };
  round_no: number | null;
  turn_deadline: string | null;
  finished_at: string | null;
  finish_reason: "completed" | "timeout" | null;
  result: "won" | "lost" | "draw" | null;
  elo_delta: number | null;
};

export type RoundQuestion = {
  q_no: number;
  question_id: number;
  text: string;
  answers: string[];
  correct_index: number;
  explanation: string | null;
  source_url: string | null;
  source_note: string | null;
  my_choice: number | null;
  my_correct: boolean;
  my_time_ms: number;
  opp: { choice: number | null; correct: boolean; time_ms: number } | null;
};

export type Round = {
  round_no: number;
  chooser_is_me: boolean;
  category: Category | null;
  me_done: boolean;
  opp_done: boolean;
  questions: RoundQuestion[];
};

export type Duel = {
  id: string;
  status: DuelListItem["status"];
  my_turn: boolean;
  i_am_challenger: boolean;
  me: Profile;
  opponent: Profile;
  created_at: string;
  turn_started_at: string;
  turn_deadline: string | null;
  finished_at: string | null;
  finish_reason: DuelListItem["finish_reason"];
  result: DuelListItem["result"];
  elo_delta: number | null;
  rematch_of: string | null;
  score: { me: number; opp: number };
  rounds: Round[];
};

export type QuestionState = {
  state: "question";
  round_no: number;
  q_no: number;
  question_id: number;
  category: Category;
  difficulty: number;
  text: string;
  answers: { index: number; text: string }[];
  served_at: string;
  deadline_at: string;
  server_now: string;
  time_limit_s: number;
};
export type NextState =
  | QuestionState
  | { state: "choose_category"; round_no: number; categories: Category[] }
  | { state: "waiting" }
  | { state: "finished" };

export type AnswerResult = {
  question_id: number;
  is_correct: boolean;
  timed_out: boolean;
  chosen_index: number | null;
  correct_index: number;
  time_ms: number;
  explanation: string | null;
  source_url: string | null;
  source_note: string | null;
  next: "continue" | "choose" | "turn_over" | "finished";
  /** Antwort des Gegners auf dieselbe Frage, falls er sie schon gespielt hat */
  opp: { choice: number | null; correct: boolean; time_ms: number; name: string } | null;
};

/** Übungsmodus (nur Admin): Frage ohne Lösung */
export type PracticeQuestion = {
  practice_id: number;
  question_id: number;
  category: Category;
  difficulty: number;
  text: string;
  answers: { index: number; text: string }[];
  time_limit_s: number;
  progress: { done: number; correct: number; answered: number };
  total: number;
};
export type PracticeResult = Omit<AnswerResult, "next" | "opp">;

export type LeaderboardRow = {
  user_id: string;
  username: string;
  display_name: string;
  avatar_emoji: string;
  avatar_color: string;
  elo: number;
  games: number;
  wins: number;
  losses: number;
  draws: number;
};

export type MyStats = {
  elo: number;
  rank: number;
  current_streak: number;
  best_streak: number;
  totals: { answered: number; correct: number };
  categories: { category: Category; answered: number; correct: number }[];
  opponents: { opponent: Profile; games: number; wins: number; losses: number; draws: number }[];
};

export type ReportReason = "falsche_antwort" | "mehrdeutig" | "veraltet" | "tippfehler" | "zu_leicht" | "sonstiges";

export const REPORT_REASONS: { value: ReportReason; label: string }[] = [
  { value: "falsche_antwort", label: "Die markierte Lösung ist falsch" },
  { value: "mehrdeutig", label: "Mehrere Antworten sind richtig / unklar" },
  { value: "veraltet", label: "Veraltet" },
  { value: "tippfehler", label: "Tippfehler / Formulierung" },
  { value: "zu_leicht", label: "Viel zu leicht" },
  { value: "sonstiges", label: "Sonstiges" },
];

const MESSAGES: Record<string, string> = {
  NOT_AUTHENTICATED: "Bitte melde dich erneut an.",
  DUEL_NOT_FOUND: "Dieses Duell gibt es nicht (mehr).",
  DUEL_ALREADY_ACTIVE: "Mit dieser Person läuft schon ein Duell.",
  CANNOT_CHALLENGE_SELF: "Gegen dich selbst geht leider nicht.",
  USER_NOT_FOUND: "Spieler nicht gefunden.",
  NO_OPPONENT_AVAILABLE: "Gerade ist niemand für ein Zufallsduell verfügbar.",
  NOT_ENOUGH_QUESTIONS: "Es gibt noch zu wenige Fragen. Sag dem Admin Bescheid!",
  NOT_YOUR_TURN: "Du bist gerade nicht dran.",
  NO_CHOICE_PENDING: "Hier ist gerade keine Kategoriewahl offen.",
  CATEGORY_NOT_OFFERED: "Diese Kategorie steht nicht zur Wahl.",
  QUESTION_NOT_SERVED: "Diese Frage ist noch nicht dran.",
  ALREADY_ANSWERED: "Diese Frage hast du schon beantwortet.",
  INVALID_CHOICE: "Ungültige Antwort.",
  NO_QUESTIONS: "In dieser Auswahl gibt es keine aktiven Fragen.",
  CANNOT_DECLINE: "Ablehnen ist nicht mehr möglich.",
  NOT_ANSWERED: "Du kannst nur Fragen melden, die du beantwortet hast.",
  ALREADY_REPORTED: "Du hast diese Frage schon gemeldet. Danke!",
  FORBIDDEN: "Dafür fehlen dir die Rechte.",
  INVITE_INVALID: "Diesen Einladungscode gibt es nicht.",
  INVITE_USED: "Dieser Einladungscode wurde schon benutzt.",
  INVITE_EXPIRED: "Dieser Einladungscode ist abgelaufen.",
  USERNAME_INVALID: "Benutzername: 3–20 Zeichen, nur a–z, 0–9 und _.",
  USERNAME_TAKEN: "Dieser Benutzername ist schon vergeben.",
  DISPLAY_NAME_INVALID: "Anzeigename: 1–30 Zeichen.",
  PASSWORD_INVALID: "Passwort: mindestens 8 Zeichen.",
  REGISTRATION_FAILED: "Registrierung fehlgeschlagen. Bitte versuch es noch einmal.",
  "Invalid login credentials": "Benutzername oder Passwort falsch.",
};

export function errorMessage(e: unknown): string {
  const raw =
    typeof e === "string" ? e : (e as { message?: string })?.message ?? "Unbekannter Fehler";
  for (const [key, msg] of Object.entries(MESSAGES)) {
    if (raw.includes(key)) return msg;
  }
  if (/fetch|network/i.test(raw)) return "Keine Verbindung. Bist du online?";
  return raw;
}

async function rpc<T>(fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const api = {
  touchActivity: () => rpc<void>("touch_activity"),
  listMyDuels: () => rpc<DuelListItem[]>("list_my_duels"),
  getDuel: (id: string) => rpc<Duel>("get_duel", { p_duel: id }),
  createDuel: (opponent: string | null, rematchOf: string | null = null) =>
    rpc<string>("create_duel", { p_opponent: opponent, p_rematch_of: rematchOf }),
  declineDuel: (id: string) => rpc<void>("decline_duel", { p_duel: id }),
  nextQuestion: (id: string) => rpc<NextState>("next_question", { p_duel: id }),
  chooseCategory: (id: string, category: number) =>
    rpc<NextState>("choose_category", { p_duel: id, p_category: category }),
  submitAnswer: (id: string, round: number, q: number, choice: number | null) =>
    rpc<AnswerResult>("submit_answer", { p_duel: id, p_round: round, p_q: q, p_choice: choice }),
  leaderboard: () => rpc<LeaderboardRow[]>("leaderboard"),
  myStats: () => rpc<MyStats>("my_stats"),
  reportQuestion: (q: number, reason: ReportReason, suggested: number | null, comment: string | null) =>
    rpc<{ suspended: boolean }>("report_question", {
      p_question: q, p_reason: reason, p_suggested: suggested, p_comment: comment,
    }),
  async players(): Promise<Profile[]> {
    const { data, error } = await supabase
      .from("profiles")
      .select("id, username, display_name, avatar_emoji, avatar_color, elo")
      .order("display_name");
    if (error) throw new Error(error.message);
    return data as Profile[];
  },
  async myReportedQuestionIds(): Promise<Set<number>> {
    const { data, error } = await supabase.from("question_reports").select("question_id");
    if (error) throw new Error(error.message);
    return new Set((data ?? []).map((r: { question_id: number }) => r.question_id));
  },
  async redeemInvite(body: { code: string; username: string; display_name: string; password: string }) {
    const { data, error } = await supabase.functions.invoke("redeem-invite", { body });
    if (error) {
      // Fehlercode aus der Antwort lesen
      const ctx = (error as { context?: Response }).context;
      if (ctx && typeof ctx.json === "function") {
        const j = await ctx.json().catch(() => null);
        if (j?.error) throw new Error(j.error);
      }
      throw new Error(error.message);
    }
    return data as { ok: true };
  },
};

// ------------------------------------------------------------------ Admin
export type AdminQuestion = {
  id: number;
  category: Category;
  difficulty: number;
  text: string;
  answers: string[];
  correct_index: number;
  explanation: string | null;
  source_url: string | null;
  source_note: string | null;
  status: "active" | "suspended" | "retired";
  times_answered: number;
  times_correct: number;
  open_reports?: number;
  reports?: {
    id: number;
    reason: ReportReason;
    suggested_index: number | null;
    comment: string | null;
    created_at: string;
    resolved_at: string | null;
    resolution: string | null;
    reporter: Profile;
  }[];
};
export type Invite = {
  code: string;
  note: string | null;
  created_at: string;
  expires_at: string;
  used_at: string | null;
  used_by: Profile | null;
};
export type AdminUser = Profile & { is_admin: boolean; created_at: string; last_active_at: string | null; games: number };
export type QuestionStats = {
  category: Category;
  active: number;
  active_by_difficulty: Record<string, number>;
  suspended: number;
}[];

export const adminApi = {
  createInvite: (note: string | null, days = 14) => rpc<string>("admin_create_invite", { p_note: note, p_days: days }),
  listInvites: () => rpc<Invite[]>("admin_list_invites"),
  deleteInvite: (code: string) => rpc<void>("admin_delete_invite", { p_code: code }),
  listUsers: () => rpc<AdminUser[]>("admin_list_users"),
  listReports: (includeResolved = false) =>
    rpc<AdminQuestion[]>("admin_list_reports", { p_include_resolved: includeResolved }),
  resolveReports: (q: number, resolution: string | null) =>
    rpc<void>("admin_resolve_reports", { p_question: q, p_resolution: resolution }),
  setQuestionStatus: (q: number, status: AdminQuestion["status"]) =>
    rpc<void>("admin_set_question_status", { p_question: q, p_status: status }),
  updateQuestion: (q: AdminQuestion) =>
    rpc<AdminQuestion>("admin_update_question", {
      p_question: q.id, p_text: q.text, p_answers: q.answers, p_correct_index: q.correct_index,
      p_explanation: q.explanation, p_source_url: q.source_url, p_source_note: q.source_note,
      p_difficulty: q.difficulty, p_category: q.category.id,
    }),
  questionStats: () => rpc<QuestionStats>("admin_question_stats"),
  practiceNext: (category: number | null) =>
    rpc<PracticeQuestion>("practice_next", { p_category: category }),
  practiceAnswer: (id: number, choice: number | null) =>
    rpc<PracticeResult>("practice_answer", { p_id: id, p_choice: choice }),
  practiceReset: () => rpc<void>("practice_reset"),
  async resetPassword(userId: string): Promise<string> {
    const { data, error } = await supabase.functions.invoke("admin-users", {
      body: { action: "reset_password", user_id: userId },
    });
    if (error) throw new Error(error.message);
    return (data as { password: string }).password;
  },
};
