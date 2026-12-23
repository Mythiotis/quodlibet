# Spezifikation & Architektur – Quodlibet

Status: **freigegeben** · Stand 2026-12-21

---

## 1. Zusammenfassung der Entscheidungen

| Thema | Entscheidung |
|---|---|
| Plattform | Statische PWA auf GitHub Pages (`<user>.github.io/<repo>`), Backend Supabase Free |
| Login | Benutzername + Passwort, intern Supabase Auth mit synthetischer Mail-Adresse, keine Mails |
| Beitritt | Einmal-Einladungscodes, nur der Admin erzeugt sie. Öffentliche Registrierung ist in Supabase **abgeschaltet** |
| Passwort vergessen | Admin setzt im Admin-Bereich ein temporäres Passwort |
| Admin | Genau einer (`profiles.is_admin`, einmalig per SQL gesetzt) |
| Profil | Anzeigename + Emoji-Avatar + Farbe, kein Upload |
| Frontend | Svelte 5 + Vite + TypeScript, Hash-Routing, `vite-plugin-pwa` |
| Design | Pastell, rund, Eulen-Maskottchen, Dark Mode, keine Sounds, keine Vibration |
| Duell | 6 Runden × 3 Fragen, Kategoriewahl aus 3 zufälligen, abwechselnd |
| Timer | 60 s pro Frage, serverseitig geprüft (+5 s Netz-Kulanz) |
| Punkte | 1 pro richtiger Antwort. Gleichstand: geringere Gesamtantwortzeit gewinnt, sonst Remis |
| Joker / Aufgeben / Chat | gibt es nicht |
| Fristen | 72 h pro Zug, Erinnerung nach 24 h und 48 h, danach verliert der Säumige |
| Parallelität | Max. 1 offenes Duell pro Spielerpaar |
| Gegner | Spielerliste, Zufallsgegner (aktiv in den letzten 14 Tagen), Revanche |
| Gegner-Antworten | Sichtbar, sobald beide die Runde gespielt haben |
| Erklärung + Quelle | Nach jeder Frage sichtbar (Kern-Mehrwert) |
| Rangliste | Elo (Start 1000, K = 32), dazu Siege/Niederlagen |
| Statistiken | Trefferquote pro Kategorie, Bilanz pro Gegner, Siegesserie |
| Push | „Neue Herausforderung“, „Du bist dran“, Erinnerung 24 h/48 h, „Duell beendet“. Ruhezeit 22–8 Uhr (Europe/Berlin), Nachrichten werden morgens nachgeholt |
| Melden | Gründe + Kommentar + optional „richtig wäre…“. **Auto-Sperre ab 2 Meldungen** verschiedener Personen |
| Fragen-Generierung | Nicht in V1. Später in Claude Code (in deinem Pro-Abo enthalten, kein API-Key nötig), quellenbasiert |
| Betrieb | Zweites, **privates** Repo `quodlibet-ops` für Keepalive + Backup (siehe §8) |

---

## 2. Kategorien & Inhaltsregeln

16 Kategorien:

1. Antike & Mythologie
2. Geschichte
3. Geografie
4. Politik & Recht
5. Wirtschaft
6. Physik & Chemie
7. Biologie & Medizin
8. Mathematik & Logik
9. Technik & Informatik
10. Literatur
11. Sprache & Etymologie
12. Philosophie
13. **Kirche & Theologie**: katholischer Schwerpunkt mit Liturgie, Kirchengeschichte, Konzilien, Heiligen, Kirchenrecht und Bibel
14. Kunst & Architektur
15. Klassische Musik & Oper
16. **Weltreligionen**: Lehre, Geschichte, Praxis, Konflikte; auch kritische Themen, sachlich und belegt

Film/Theater und Sport fallen weg.

**Inhaltsregeln** (gelten später für die Generierung, das Import-Skript prüft nur Formales):

- **Zeitlos:** keine Popkultur, keine Prominenten-Trivia, keine Sportergebnisse, keine Ereignisse der letzten ~10 Jahre. Ausnahme: Fakten, die sich nicht mehr ändern werden.
- Genau eine richtige Antwort. Die falschen Antworten sind plausibel, aber eindeutig falsch.
- Schwierigkeit 1–3. Jede Runde mischt nach Möglichkeit 1 + 2 + 3.
- Jede Frage hat eine Erklärung (1–3 Sätze) und möglichst eine Quelle (URL).
- **Gleicher Maßstab für alle Religionen und Gruppen.** Kritische Themen sind erlaubt, zum Beispiel Inquisition, Kreuzzüge, Missbrauch und seine Vertuschung, Scharia-Recht und religiöse Konflikte. „Gleicher Maßstab“ heißt nicht gleich viele kritische Fragen pro Religion. Es heißt, dass bei jeder Religion dieselben Prüfungen angelegt werden:
  1. **Ebene benennen.** Jede kritische Frage gehört zu genau einer Ebene, und die Erklärung macht diese Ebene klar:
     - **Norm:** Was Lehre, Recht oder heilige Texte gebieten oder erlauben, zum Beispiel ein Gesetz zum Heiratsalter, ein Koranvers oder ein Kirchenrecht.
     - **Institution:** Wie die Leitung handelt, zum Beispiel wenn sie Täter versetzt, Akten verschwinden lässt oder Andersgläubige verfolgen lässt.
     - **Einzelne:** Taten einzelner Mitglieder gegen die Regeln ihrer eigenen Religion.

     Eine Tat von Einzelnen wird nie als Norm dargestellt. Wo eine Norm Schaden erlaubt, ist das schwerer, als wenn Einzelne gegen eine Norm verstoßen, und die Frage darf das auch so sagen.
  2. **Tauschprobe.** Würde die Frage mit derselben Wortwahl, demselben Ton und derselben Quellenstrenge geschrieben, wenn man die Religion austauscht? Wenn nicht, wird sie umformuliert oder gestrichen. Beschönigungen („umstritten“, „im Kontext“) und Zuspitzungen („Skandal“, „Gräuel“) werden für alle Religionen gleich behandelt.
  3. **Vergleichsbasis.** Wo es Daten gibt, nennt die Erklärung, wie häufig etwas anderswo vorkommt, etwa in anderen Institutionen, in der Gesamtbevölkerung oder in anderen Ländern. Eine Häufigkeit ist kein Beleg für eine Eigenschaft der Religion, wenn sie nicht höher liegt als anderswo.
  4. **Gegenstimmen aus der eigenen Tradition.** Wo es sie gibt, erwähnt die Erklärung Kritik oder Reformen aus derselben Religion, etwa Gelehrte, Konzilien oder Gerichtsurteile. Das gilt für alle Religionen gleich.
  5. **Quellen.** Für kritische Aussagen gelten bei allen Religionen dieselben Anforderungen: Primärtext, Gesetzestext, Studie oder Umfrage mit Land, Jahr und Herausgeber. Stammt eine Bewertung von einer Interessenorganisation wie HRW oder einer Kirche, nennt die Erklärung sie als deren Bewertung und nicht als Tatsache.

  Nicht erlaubt sind Fragen, deren Zweck es ist, eine Gruppe als Ganzes herabzusetzen, und Verallgemeinerungen von einer Teilgruppe auf alle („die Muslime“, „die Priester“).

**Startmenge:** Ein Duell braucht 18 verschiedene Fragen. Eine Kategorie wird nur angeboten, wenn sie mindestens 3 Fragen enthält, die beide Spieler noch nicht gesehen haben.
- Für die Entwicklung kommt ein **lokaler Seed mit Dummy-Fragen** („Testfrage 7 …“) ins Repo. Das ist unkritisch, weil diese Fragen produktiv nie auftauchen.
- Echte Fragen liegen nur in `content/`. Der Ordner ist per `.gitignore` ausgeschlossen und wird nie committet.
- Sind alle ungesehenen Fragen verbraucht, nimmt der Server bereits gesehene, die am längsten zurückliegen.

---

## 3. Architektur-Überblick

```
 Handy (PWA, Svelte)                    Supabase (Free)
 ┌───────────────────────┐   HTTPS    ┌──────────────────────────────────────┐
 │ supabase-js (anon key)│──────────▶ │ Auth (Passwort-Login, Signup AUS)     │
 │  - Login              │            │ Postgres                              │
 │  - RPC-Aufrufe        │──────────▶ │  - Tabellen mit RLS                   │
 │  - SELECT auf eigene  │            │  - SECURITY DEFINER RPCs (Spiellogik) │
 │    Duelle/Profile     │            │  - pg_cron: Fristen, Erinnerungen,    │
 │ Service Worker        │◀── Push ── │    Push-Versand anstoßen (pg_net)     │
 └───────────────────────┘            │ Edge Functions (Deno)                 │
                                      │  - redeem-invite  (Registrierung)     │
   GitHub Pages ◀─ Actions ─ Repo     │  - admin-users    (Passwort-Reset)    │
   (öffentlich, nur Build)            │  - push-dispatch  (Web Push / VAPID)  │
                                      └──────────────────────────────────────┘
   Privates Repo quodlibet-ops ── Actions (täglich): Keepalive-Query + pg_dump
```

**Grundsatz:** Der Client schreibt **nie direkt** in Spieltabellen. Jede spielrelevante Änderung läuft über eine `SECURITY DEFINER`-Funktion. Diese Funktionen setzen `search_path = ''`, sind für `anon` und `public` gesperrt und nur für `authenticated` freigegeben.

---

## 4. Datenbankschema

Alle Tabellen liegen im Schema `public`, RLS ist **überall aktiv**.

```sql
profiles (
  id             uuid PK → auth.users(id) ON DELETE CASCADE,
  username       citext UNIQUE NOT NULL,   -- 3–20 Zeichen [a-z0-9_]
  display_name   text NOT NULL,
  avatar_emoji   text NOT NULL DEFAULT '🦉',
  avatar_color   text NOT NULL DEFAULT '#F7C8D0',
  elo            int  NOT NULL DEFAULT 1000,
  is_admin       bool NOT NULL DEFAULT false,
  last_active_at timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now()
)

invites (
  code        text PK,                 -- 10 Zeichen, zufällig, ohne verwechselbare Zeichen
  note        text,                    -- „für Tante Maria“
  created_at  timestamptz, expires_at timestamptz,   -- Standard: 14 Tage
  used_by     uuid → profiles, used_at timestamptz
)

categories (id smallint PK, slug text UNIQUE, name text, emoji text, active bool)

questions (
  id            bigint PK (identity),
  category_id   smallint → categories,
  difficulty    smallint CHECK (1..3),
  text          text  CHECK (length 10..300),
  answers       text[] CHECK (array_length = 4, je 1..120 Zeichen, paarweise verschieden),
  correct_index smallint CHECK (0..3),
  explanation   text, source_url text, source_note text,
  status        question_status  -- 'active' | 'suspended' | 'retired'
  content_hash  text UNIQUE,     -- normalisierter Fragetext → Duplikatschutz
  created_at    timestamptz
)

duels (
  id            uuid PK,
  player_a      uuid → profiles,   -- Herausforderer
  player_b      uuid → profiles,
  status        duel_status        -- 'active' | 'finished' | 'expired' | 'declined'
  current_turn  uuid,              -- wer ist dran (NULL wenn nicht aktiv)
  turn_started_at timestamptz,
  reminders_sent  smallint DEFAULT 0,
  score_a, score_b        smallint DEFAULT 0,
  time_a_ms, time_b_ms    int DEFAULT 0,
  winner        uuid NULL,         -- NULL + finished = Remis
  finish_reason text NULL,         -- 'completed' | 'timeout'
  elo_delta_a, elo_delta_b smallint NULL,
  rematch_of    uuid NULL → duels,
  created_at, finished_at timestamptz
)
-- UNIQUE (least(player_a,player_b), greatest(...)) WHERE status = 'active'

duel_rounds (
  duel_id uuid → duels, round_no smallint (1..6), PK (duel_id, round_no),
  chooser_id            uuid,         -- Runden 1,3,5: A · Runden 2,4,6: B
  offered_category_ids  smallint[3],  -- beim Anlegen festgelegt → kein Neuwürfeln per Reload
  category_id           smallint NULL,
  question_ids          bigint[3] NULL  -- bei Kategoriewahl gezogen
)

duel_answers (
  duel_id, round_no, q_no (1..3), user_id, PK (duel_id, round_no, q_no, user_id),
  question_id bigint,
  served_at   timestamptz NOT NULL,   -- Server-Zeitstempel beim Ausliefern
  answered_at timestamptz NULL,
  choice      smallint NULL,          -- NULL = Zeit abgelaufen
  is_correct  bool NULL,
  time_ms     int NULL                -- min(answered_at - served_at, 60000)
)

question_reports (
  id bigint PK, question_id → questions, reporter_id → profiles,
  reason report_reason,   -- 'falsche_antwort' | 'mehrdeutig' | 'veraltet' | 'tippfehler' | 'zu_leicht' | 'sonstiges'
  suggested_index smallint NULL, comment text (≤ 500),
  created_at, resolved_at, resolution text,
  UNIQUE (question_id, reporter_id)
)

push_subscriptions (
  id bigint PK, user_id → profiles, endpoint text UNIQUE,
  p256dh text, auth text, user_agent text,
  created_at, last_success_at, failure_count smallint
)

notifications (  -- Outbox, nur serverintern
  id bigint PK, user_id, kind text, duel_id uuid,
  payload jsonb, not_before timestamptz,   -- Ruhezeiten → nächster 8:00-Zeitpunkt
  sent_at timestamptz NULL, attempts smallint, last_error text
)
```

Statistiken und die Rangliste werden aus `duels` und `duel_answers` **berechnet** (RPCs mit Indizes). Bei maximal 30 Leuten braucht es keine eigenen Statistik-Tabellen.

---

## 5. Row Level Security: Policies mit Begründung

| Tabelle | Policy | Begründung |
|---|---|---|
| `profiles` | SELECT für `authenticated`: alle Zeilen | Spielerliste, Rangliste und Gegneranzeige brauchen das. Enthält nur unkritische Felder |
| `profiles` | UPDATE nur `id = auth.uid()`, **Spaltenrechte** nur für `display_name`, `avatar_emoji`, `avatar_color` | Jeder pflegt sein eigenes Profil. `elo`, `is_admin` und `username` sind per Spalten-GRANT gesperrt, sonst könnte man sich selbst zum Admin machen |
| `profiles` | kein INSERT/DELETE | Profile entstehen nur über `redeem-invite` (Service-Rolle) |
| `invites` | **keine Policy** = kein Zugriff | Codes dürfen nicht auslesbar sein. Admin-Zugriff läuft über eine RPC mit `is_admin`-Prüfung, das Einlösen über eine Edge Function |
| `categories` | SELECT für `authenticated` | Öffentliche Stammdaten, nichts Geheimes |
| `questions` | **keine Policy** = kein Zugriff | Kernanforderung: Fragen und Lösungen nur über RPCs, die genau eine Frage ohne `correct_index` ausliefern und die Lösung erst nach der Abgabe zeigen |
| `duels` | SELECT nur wenn `auth.uid() IN (player_a, player_b)` | Duelle anderer gehen niemanden etwas an. Keine Schreib-Policies, sonst könnte man Punkte oder `current_turn` manipulieren |
| `duel_rounds` | SELECT nur für Teilnehmer | Die UI zeigt Rundenstand und Kategorien. Enthält nur Frage-IDs, keine Inhalte |
| `duel_answers` | SELECT nur eigene Zeilen (`user_id = auth.uid()`) | Gegnerantworten liefert `get_duel` erst, wenn beide die Runde abgeschlossen haben. Mit direktem Lesen könnte man sonst vorher spicken, ob der Gegner richtig lag |
| `question_reports` | SELECT nur eigene | Für „schon gemeldet“ in der UI. Anlegen läuft per RPC, die prüft, ob man die Frage wirklich gesehen hat |
| `push_subscriptions` | SELECT/INSERT/DELETE nur eigene | Geräteverwaltung. Endpoints sind faktisch Zugangs-URLs zum Push-Kanal, darum nie fremde lesbar |
| `notifications` | **keine Policy** | Nur Server-intern (pg_cron, Edge Function mit Service-Rolle) |

Automatische Tests prüfen jede „Verboten“-Zeile: Ein Nutzer versucht es und bekommt 0 Zeilen oder einen Fehler.

---

## 6. RPCs (Postgres-Funktionen)

**Spieler** (`authenticated`):

| Funktion | Zweck |
|---|---|
| `create_duel(opponent uuid NULL, rematch_of uuid NULL)` | `NULL` heißt Zufallsgegner. Prüft „max. 1 offenes Duell pro Paar“. Legt Runde 1 mit 3 angebotenen Kategorien an |
| `decline_duel(duel_id)` | Nur B, nur bevor B etwas gespielt hat |
| `choose_category(duel_id, category_id)` | Nur der Wählende der aktuellen Runde. Zieht 3 Fragen (Schwierigkeit 1/2/3, von beiden ungesehen, aktiv) |
| `next_question(duel_id)` | Liefert die nächste offene Frage **ohne Lösung** und setzt `served_at`. **Idempotent:** Nach einem Reload kommt dieselbe Frage mit derselben Restzeit. Abgelaufene Fragen werden automatisch als falsch verbucht |
| `submit_answer(duel_id, round_no, q_no, choice)` | Prüft Zug und Reihenfolge, prüft `now() - served_at ≤ 65 s` (sonst Timeout = falsch), speichert und zählt Punkte. **Erst dann** kommen `correct_index`, Erklärung und Quelle zurück. Nach der 3. Frage einer Runde folgt der Rundenwechsel bzw. Zugwechsel (siehe §7) |
| `get_duel(duel_id)` | Gesamtzustand für die UI, inkl. Gegnerantworten abgeschlossener Runden und Fragetexte bereits beantworteter Fragen |
| `list_my_duels()` | Startbildschirm: Du bist dran / Warten / Beendet |
| `leaderboard()`, `my_stats()`, `head_to_head(other uuid)` | Rangliste und Statistiken |
| `report_question(question_id, reason, suggested_index, comment)` | Nur für Fragen, die man selbst beantwortet hat. Ab 2 Meldungen verschiedener Personen setzt sie automatisch `status = 'suspended'` |
| `touch_activity()` | Aktualisiert `last_active_at` (für den Zufallsgegner) |

**Admin** (prüfen `is_admin`, sonst Fehler): `admin_list_reports()`, `admin_set_question_status(id, status)`, `admin_update_question(id, …)`, `admin_resolve_report(id, resolution)`, `admin_create_invite(note)`, `admin_list_invites()`, `admin_list_users()`.

**Intern** (für keinen Client freigegeben): `process_deadlines()` (pg_cron alle 10 min: Erinnerungen, Zeitüberschreitungen, verfallene Herausforderungen), `finish_duel()` mit Elo-Berechnung, `enqueue_notification()`, `kick_push_dispatch()` (pg_cron jede Minute, ruft die Edge Function nur auf, wenn fällige Nachrichten vorliegen).

**Edge Functions:**
- **`redeem-invite`** (ohne Login): prüft Code, Benutzernamen und Passwortlänge. Legt den Nutzer per Admin-API mit `<username>@users.quodlibet.invalid` und `email_confirm: true` an, erstellt das Profil und markiert den Code als benutzt.
- **`admin-users`**: Passwort-Reset. Prüft das JWT des Aufrufers auf `is_admin`.
- **`push-dispatch`**: Wird nur mit einem geheimen Header aus Supabase Vault akzeptiert. Versendet Web Push, löscht tote Abos (HTTP 404/410).

**Push-Bibliothek:** `npm:web-push` hängt an Node-Krypto-APIs und ist auf Edge-Laufzeiten nicht verlässlich. Ich nehme deshalb **`@pushforge/builder`**: keine Abhängigkeiten, Web Crypto, offiziell mit Deno-Beispiel. Fallback ist `jsr:@negrel/webpush`. Ob es wirklich funktioniert, verifiziere ich in Phase 3 mit einem echten Deploy auf Android und iOS, bevor der Rest darauf aufbaut.

---

## 7. Ablauf eines Duells

```
A fordert B heraus ─ create_duel ─▶ Runde 1 angelegt (Wähler A, 3 Kategorien angeboten)
                                     current_turn = A, Push an B erst wenn A fertig ist
A: choose_category(R1) → 3× next_question/submit_answer      ┐ Zug A
   R1 fertig → current_turn = B, Push „Neue Herausforderung“ ┘
B: spielt R1 (dieselben Fragen)                              ┐
   wählt Kategorie R2 → spielt R2                            │ Zug B
   → current_turn = A, Push „Du bist dran“                   ┘
A: spielt R2, wählt + spielt R3 → B
B: spielt R3, wählt + spielt R4 → A
A: spielt R4, wählt + spielt R5 → B
B: spielt R5, wählt + spielt R6 → A
A: spielt R6 → finish_duel(): Sieger, Elo, Push „Duell beendet“ an beide
```

- **Zugwechsel:** Ein Zug endet, wenn der Spieler alles beantwortet hat, was er gerade spielen kann. `submit_answer` erkennt das und setzt `current_turn`, `turn_started_at` und `reminders_sent = 0`.
- **Fristen** (`process_deadlines`):
  - Zug älter als 24 h bzw. 48 h: Erinnerung.
  - Zug älter als 72 h: Der Säumige verliert (`finish_reason = 'timeout'`), offene Fragen zählen als falsch, Elo wird gewertet.
  - Hat B noch nie gespielt: Das Duell verfällt (`expired`) **ohne** Elo.
  - Hat A Runde 1 nicht fertig gespielt: ebenfalls `expired`.
- **Timer:** Die Frist beginnt mit `served_at` beim Ausliefern. Wer die App mitten in einer Frage schließt, verliert nur diese Frage. Beim nächsten Öffnen wird sie als Timeout verbucht und es geht weiter.
- **Sieg:** mehr Punkte, bei Gleichstand geringere Gesamtzeit (Timeouts zählen 60 s), sonst Remis (Elo 0,5).
- **Elo:** `E = 1 / (1 + 10^((Rb − Ra)/400))`, `ΔA = round(32 × (S − E))`. Wird beim Duellende atomar in derselben Transaktion gebucht.
- **Nebenläufigkeit:** Jede Spiel-RPC sperrt die Duell-Zeile (`SELECT … FOR UPDATE`). Doppelklicks und zwei Geräte können so keine doppelten Antworten erzeugen.

**Testfälle (pgTAP, automatisch in CI):** kompletter Duell-Durchlauf inkl. Wählerwechsel, Punktezählung, Gleichstand und Remis, Timeout einer Frage (Antwort nach 66 s ist falsch), Idempotenz von `next_question`, falscher Spieler oder falsche Reihenfolge wird abgelehnt, Zug-Timeout nach 72 h und Erinnerungen, Verfall, max. 1 Duell pro Paar, Elo-Summe = 0, alle RLS-Verbote aus §5, Auto-Sperre nach 2 Meldungen, Admin-RPCs für Nicht-Admins verboten, `questions` für `anon`/`authenticated` unlesbar.

---

## 8. Betrieb: Keepalive, Backup, Fristen

**Problem:**
- Supabase Free pausiert Projekte nach ~7 Tagen geringer Aktivität. Du bekommst vorher eine Warnmail. Ein pausiertes Projekt lässt sich 90 Tage lang per Klick wiederherstellen, die Daten bleiben erhalten.
- GitHub deaktiviert geplante Workflows nach 60 Tagen ohne Aktivität, laut Doku **nur in öffentlichen Repos**.
- Artefakte in öffentlichen Repos kann jeder angemeldete GitHub-Nutzer herunterladen. Backups gehören dort also nie hin.

**Lösung, wartungsarm und gratis:** Das öffentliche App-Repo enthält **keine** geplanten Workflows, nur Deploy und Tests bei Push. Ein zweites, **privates** Repo `quodlibet-ops` (bei GitHub Free kostenlos, 2.000 Action-Minuten pro Monat, Verbrauch hier < 60) enthält:
- `keepalive.yml`: täglich eine echte Abfrage (`select count(*) from profiles`) über den Session Pooler. Das ist wichtig, weil die direkte DB-Verbindung im Free Tier nur IPv6 kann und GitHub-Runner kein IPv6 haben.
- `backup.yml`: täglich ein `pg_dump` (Schema `public` + Auth-Nutzer), gzip, als Artefakt mit 30 Tagen Aufbewahrung. Unverschlüsselt im privaten Repo, weil die Daten wenig sensibel sind (Passwörter sind gehasht) und kein Schlüssel verloren gehen kann. Die Vorlagen dafür liegen im App-Repo unter `ops-template/`. Du kopierst sie einmal ins private Repo und setzt ein Secret.
- **Fehlerfall:** GitHub schickt dir bei einem fehlgeschlagenen Lauf automatisch eine Mail. Fällt der Keepalive ganz aus, warnt Supabase eine Woche vorher per Mail. Schlimmstenfalls ist die App pausiert, bis du im Supabase-Dashboard auf „Restore“ klickst. Es gehen keine Daten verloren.

**Fristen und Push** laufen über `pg_cron` direkt in Supabase und hängen nicht an GitHub.

---

## 9. Frontend

- **Bildschirme:** Login · Beitreten (Code) · Install-Anleitung (iOS/Android, wird erkannt) · Start (Duelle nach Status) · Neues Duell (Liste / Zufall) · Kategoriewahl · Frage (60-s-Ring, 4 Buttons) · Auflösung (richtig/falsch, Erklärung, Quelle, „Frage melden“) · Rundenübersicht (du vs. Gegner) · Duell-Ende (Ergebnis, Elo ±, Revanche) · Rangliste · Statistiken · Profil (Avatar, Push an/aus, Abmelden) · Admin (Meldungen, Fragen, Einladungen, Nutzer).
- **„Frage melden“** ist auf dem Auflösungsbildschirm und in der Rundenübersicht verfügbar, also ohne Zeitdruck.
- **Push-Einwilligung** wird nur per Button im Profil oder nach dem ersten Duell abgefragt. Auf iOS ist der Button deaktiviert, bis die App vom Home-Bildschirm gestartet ist (`display-mode: standalone`), und daneben steht die Anleitung.
- **Service Worker:** `vite-plugin-pwa` im Modus `injectManifest`. Eigener SW für `push` und `notificationclick` (öffnet das betreffende Duell), App-Shell im Cache. Spielfunktionen brauchen Netz.
- Der **anon key und die Supabase-URL** kommen zur Build-Zeit über Variablen der GitHub Actions ins Bundle. Sie sind öffentlich gedacht, Schutz bietet RLS. Der **öffentliche VAPID-Key** kommt ebenfalls ins Bundle, der private nur in die Supabase Secrets.

---

## 10. Fragen-Import

`scripts/import-questions.ts` (Node, mit `tsx` ausgeführt), lokal mit `.env.local` (Service-Role-Key, per gitignore ausgeschlossen):

- **Eingabe:** JSON oder CSV mit `question, answers[4] (bzw. a1..a4), correct_index, category (slug), difficulty, explanation?, source_url?, source_note?`.
- **Validierung:**
  - Pflichtfelder vorhanden.
  - Genau 4 nicht-leere, paarweise verschiedene Antworten.
  - `correct_index` ist eine ganze Zahl 0–3, also genau eine richtige Antwort.
  - Längen: Frage 10–300 Zeichen, Antwort ≤ 120 Zeichen, Erklärung ≤ 600 Zeichen.
  - Kategorie existiert.
  - URL ist gültig.
  - **Duplikate** innerhalb der Datei und gegenüber der DB, über `content_hash` (Kleinschreibung, ohne Satzzeichen und Leerraum).
- **Modi:** `--dry-run` (nur Bericht), dann der echte Import mit Zusammenfassung (neu / Duplikat / Fehler mit Zeilennummer). Antworten werden beim Import **nicht** gemischt. Die Reihenfolge wird pro Auslieferung serverseitig gemischt, damit „richtig ist meist A“ nicht auffällt.
- Tests mit Vitest für den Validator.

---

## 11. Dateistruktur (öffentliches Repo)

```
quodlibet/
├─ .github/workflows/
│  ├─ ci.yml               # bei Push/PR: Supabase lokal starten, pgTAP, Vitest, Build
│  └─ deploy.yml           # bei Push auf main: Build → GitHub Pages
├─ supabase/
│  ├─ config.toml
│  ├─ migrations/          # 0001_schema.sql, 0002_rls.sql, 0003_game_rpcs.sql, …
│  ├─ functions/
│  │  ├─ redeem-invite/index.ts
│  │  ├─ admin-users/index.ts
│  │  ├─ push-dispatch/index.ts
│  │  └─ _shared/          # CORS, Supabase-Client
│  ├─ tests/               # pgTAP: duel_flow, timer, scoring, rls, admin, reports
│  └─ seed.sql             # nur Kategorien + DUMMY-Testfragen + Testnutzer (lokal)
├─ app/
│  ├─ index.html, vite.config.ts, package.json
│  ├─ public/              # manifest icons, Eulen-SVGs
│  └─ src/
│     ├─ main.ts, App.svelte, router.ts
│     ├─ lib/              # supabase.ts, api.ts (RPC-Wrapper), push.ts, install.ts
│     ├─ screens/          # Login, Join, Home, Play, Result, Leaderboard, Stats, Profile, Admin/…
│     ├─ components/       # Owl, TimerRing, AnswerButton, Avatar, …
│     ├─ styles/           # Tokens (Farben, Radien), Light/Dark
│     └─ sw.ts             # Service Worker
├─ scripts/
│  ├─ import-questions.ts
│  └─ validate.ts (+ .test.ts)
├─ ops-template/           # zum Kopieren ins private Repo quodlibet-ops
│  ├─ keepalive.yml
│  └─ backup.yml
├─ content/                # .gitignore! echte Fragen, nie committen
├─ docs/SPEC.md
├─ .gitignore              # content/, .env*, *.dump, node_modules, dist
└─ README.md               # Setup Schritt für Schritt
```

---

## 12. Umsetzungsphasen (jede lauffähig und getestet)

0. **Voraussetzungen:** Node 22 und Docker auf deinem Rechner (ich gebe dir die Befehle, sie brauchen `sudo`), git init, Supabase CLI über npm.
1. **Schema + RLS + RPCs + pgTAP-Tests** (lokale Supabase). Abnahme: alle Tests grün.
2. **Minimal-App ohne Push:** Login, Beitritt, Duelle spielen, Ergebnis, minimaler Admin (Einladungen), Import-Skript, Deploy auf Pages, README Teil 1. Danach kannst du selbst ein echtes Duell spielen.
3. **Push:** VAPID, Edge Function, Outbox, Ruhezeiten, Erinnerungen. Test auf echtem Android und iPhone.
4. **Melden + Admin-Ansicht, Rangliste, Statistiken, Revanche, Zufallsgegner.**
5. **Betrieb:** `ops-template`, README Teil 2 (privates Repo, Secrets).
6. **Feinschliff:** Design-System, Eule, Animationen, Dark Mode, Install-Anleitung, Empty States.
7. **Später, separat:** quellenbasierte Fragen-Generierung in Claude Code, Emoji-Reaktionen, Abzeichen.

---

## 13. Namensvorschläge

- **Quodlibet** *(Favorit)*: Die scholastischen *quaestiones quodlibetales* waren öffentliche Disputationen „über alles Beliebige“. Das passt zu einem Bildungsquiz mit katholischem Einschlag. Maskottchen wäre die Eule **Minerva**.
- **Eulenduell**: niedlich, sofort verständlich.
- **Disputatio**: gelehrter, etwas strenger.
- **Kauzig**: verspielt (Kauz = Eule = schrulliger Schlaukopf).
- **Gelehrtenstreit**: augenzwinkernd.

---

## 14. Entscheidungen zur Freigabe

1. Kategorien wie in §2, inkl. Klassische Musik & Oper und Weltreligionen.
2. Name **Quodlibet**, Maskottchen Eule Minerva. Repo `quodlibet` → `https://<user>.github.io/quodlibet/`.
3. Auto-Sperre ab 2 Meldungen.
4. Backups unverschlüsselt im privaten Repo `quodlibet-ops`.
