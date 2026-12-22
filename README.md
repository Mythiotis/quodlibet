# 🦉 Quodlibet

Privates Quiz-Duell für Freunde & Familie: asynchrone 1-gegen-1-Duelle, 6 Runden × 3 Fragen,
anspruchsvolle Fragen mit Erklärung und Quelle. Installierbar als App (PWA) auf Android und iPhone.

- **Frontend:** Svelte 5 + Vite, statisch auf GitHub Pages → `https://mythiotis.github.io/quodlibet/`
- **Backend:** Supabase (Postgres mit Row Level Security, Spiellogik als SQL-Funktionen, Edge Functions)
- **Spezifikation & Architektur:** [docs/SPEC.md](docs/SPEC.md)

## Sicherheitsprinzip (öffentliches Repo)

- Fragen und Lösungen liegen **nur in Supabase**, nie im Repo oder im App-Bundle.
  Echte Fragen-Dateien gehören in `content/` (per `.gitignore` ausgeschlossen).
- Die App kennt nur die Supabase-URL und den **publishable key** (`app/.env.production`) –
  beides ist öffentlich gedacht. Geschützt wird alles über RLS und Server-Funktionen.
- **Niemals ins Repo:** Secret Key (`sb_secret_…`), Datenbank-Passwort, privater VAPID-Key.
  Diese liegen nur in Supabase-Secrets, GitHub-Secrets bzw. lokal in `.env.local`.

## Einmalige Einrichtung

### 1. Werkzeuge (lokal)
Node.js ≥ 20 und Docker (nur für lokale Tests). Dann im Projektordner:
```bash
npm install && npm --prefix app install
```

### 2. Supabase-Projekt
1. Auf supabase.com ein Projekt anlegen (Region Europa). Das Datenbank-Passwort im Passwort-Manager speichern.
   „Enable Data API“ an, automatische Tabellenrechte aus.
2. **Authentication → Sign In / Providers:** „Allow new users to sign up“ **ausschalten**
   (Konten entstehen nur über Einladungscodes). Provider „Email“ bleibt an.
3. Verknüpfen und Schema einspielen:
   ```bash
   npx supabase login
   npx supabase link --project-ref <project-ref>
   npx supabase db push --remote
   npx supabase functions deploy redeem-invite admin-users --use-api
   ```
4. URL und publishable key in `app/.env.production` eintragen.

### 3. GitHub Pages
Repo → Settings → Pages → Source: **GitHub Actions**. Jeder Push auf `main`, der `app/` ändert,
baut und veröffentlicht die App automatisch (`.github/workflows/deploy.yml`).

### 4. Erster Admin
Im Supabase-Dashboard → **SQL Editor**:
```sql
insert into public.invites (code, note) values (public._new_invite_code(), 'Admin') returning code;
```
Mit dem Code unter `https://mythiotis.github.io/quodlibet/#/join?code=<CODE>` registrieren, danach:
```sql
update public.profiles set is_admin = true where username = '<dein-benutzername>';
```
Weitere Leute lädst du dann im App-Bereich **Admin → Einladungen** ein.

### 5. Wachhalten & Backups (privates Repo)
Supabase Free pausiert nach ~7 Tagen ohne Datenbankzugriff. Ein täglicher Workflow fragt die
Datenbank ab und legt ein Backup (30 Tage) als Artefakt ab. Er liegt bewusst **nicht** hier,
sondern im privaten Repo `Mythiotis/quodlibet-ops`: Öffentliche Repos verlieren geplante
Workflows nach 60 Tagen ohne Commit, und ihre Artefakte könnte jeder GitHub-Nutzer laden.
Einrichtung und Wiederherstellung: README im Ops-Repo (dort ein Secret `DATABASE_URL` setzen).

## Fragen importieren
1. `.env.example` nach `.env.local` kopieren und den **Secret Key** eintragen
   (Dashboard → Project Settings → API Keys). `.env.local` wird nie committet.
2. Fragen als JSON oder CSV nach `content/` legen. Felder:

   | Feld | Pflicht | Beschreibung |
   |---|---|---|
   | `question` | ✓ | 10–300 Zeichen |
   | `answers` (JSON) bzw. `a1`–`a4` (CSV) | ✓ | genau 4 verschiedene Antworten, je ≤ 120 Zeichen |
   | `correct_index` (0–3) oder `correct` (A–D) | ✓ | genau eine richtige Antwort |
   | `category` | ✓ | Slug, z. B. `kirche-theologie` (Liste: `supabase/migrations/*_categories.sql`) |
   | `difficulty` | ✓ | 1, 2 oder 3 |
   | `explanation`, `source_url`, `source_note` | – | Erklärung (≤ 600), Quelle |

   CSV darf `,` oder `;` als Trennzeichen haben (Excel).
3. Prüfen, dann importieren:
   ```bash
   npm run import -- content/fragen.csv --dry-run
   npm run import -- content/fragen.csv
   ```
   Duplikate (gleicher Text ohne Groß/Klein und Satzzeichen) werden übersprungen.

## Entwicklung & Tests
```bash
npm run db:start                          # lokale Supabase (Docker) inkl. Dummy-Fragen
npm run db:test                           # pgTAP: Spielablauf, Timer, Fristen, RLS-Verbote
npm test                                  # Import-Validator
npx supabase functions serve              # Edge Functions lokal
npm run app:dev                           # App unter http://localhost:5173/quodlibet/
```
Lokal nutzt die App `app/.env.development.local` (`VITE_SUPABASE_URL=http://127.0.0.1:54321`
und den lokalen publishable key aus `npx supabase status`).

Schemaänderungen immer als neue Datei in `supabase/migrations/` – neue Funktionen in der
Migration explizit für `authenticated` freigeben (siehe `*_api_grants.sql`).
