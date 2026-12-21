-- Quodlibet – Row Level Security & Rechte
--
-- Prinzip: Der Client (Rolle `anon` bzw. `authenticated`, öffentlicher anon key)
-- darf nur lesen, was er sehen soll, und schreibt NIE direkt in Spieltabellen.
-- Alle spielrelevanten Änderungen laufen über SECURITY-DEFINER-RPCs (Migration 0003).
-- `service_role` (nur Edge Functions / Import-Skript, Key nie im Repo) umgeht RLS.

-- 1) Supabase vergibt standardmäßig ALLE Tabellenrechte an anon/authenticated.
--    Wir entziehen alles und vergeben gezielt neu (Defense in Depth zusätzlich zu RLS).
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke execute on functions from anon, authenticated;
alter default privileges for role postgres revoke execute on functions from public;

-- 2) RLS überall aktivieren. Tabelle ohne Policy = kein Zugriff für anon/authenticated.
alter table public.profiles           enable row level security;
alter table public.invites            enable row level security;
alter table public.categories         enable row level security;
alter table public.questions          enable row level security;
alter table public.duels              enable row level security;
alter table public.duel_rounds        enable row level security;
alter table public.duel_answers       enable row level security;
alter table public.question_reports   enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.notifications      enable row level security;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
grant select on public.profiles to authenticated;
-- Nur diese drei Spalten sind für Nutzer änderbar. elo / is_admin / username sind
-- per Spaltenrecht gesperrt – sonst könnte man sich selbst zum Admin machen.
grant update (display_name, avatar_emoji, avatar_color) on public.profiles to authenticated;

-- Begründung: Spielerliste, Rangliste und Gegneranzeige brauchen alle Profile;
-- sie enthalten nur unkritische Felder. Anonyme Besucher sehen nichts.
create policy profiles_select_all_members on public.profiles
  for select to authenticated using (true);

-- Begründung: Jeder pflegt nur sein eigenes Profil (Name, Avatar).
create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
-- Kein INSERT/DELETE: Profile entstehen nur über den Registrierungs-Trigger.

-- ---------------------------------------------------------------------------
-- invites – KEINE Policy, keine Rechte.
-- Begründung: Codes dürfen nicht auslesbar sein. Admin nutzt admin_*-RPCs,
-- das Einlösen erfolgt serverseitig (Edge Function + Trigger).
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- categories
-- ---------------------------------------------------------------------------
grant select on public.categories to authenticated;
-- Begründung: Öffentliche Stammdaten (Name, Emoji), nichts Geheimes.
create policy categories_select_active on public.categories
  for select to authenticated using (active);

-- ---------------------------------------------------------------------------
-- questions – KEINE Policy, keine Rechte.
-- Begründung: Kernanforderung. Fragen + Lösungen gibt es nur über RPCs, die genau
-- eine Frage OHNE correct_index ausliefern und die Lösung erst nach Abgabe zeigen.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- duels / duel_rounds / duel_answers – nur lesen, nie schreiben
-- ---------------------------------------------------------------------------
grant select on public.duels, public.duel_rounds, public.duel_answers to authenticated;

-- Begründung: Duelle anderer gehen niemanden etwas an. Kein INSERT/UPDATE,
-- sonst könnte man Punkte, Sieger oder current_turn manipulieren.
create policy duels_select_participant on public.duels
  for select to authenticated
  using ((select auth.uid()) in (player_a, player_b));

-- Begründung: UI zeigt Rundenstand/Kategorien. Enthält nur Frage-IDs, keine Inhalte.
create policy duel_rounds_select_participant on public.duel_rounds
  for select to authenticated
  using (exists (
    select 1 from public.duels d
    where d.id = duel_id and (select auth.uid()) in (d.player_a, d.player_b)));

-- Begründung: Nur eigene Antworten direkt lesbar. Gegnerantworten liefert get_duel
-- erst, wenn beide die Runde gespielt haben – sonst könnte man vorher spicken.
create policy duel_answers_select_own on public.duel_answers
  for select to authenticated
  using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- question_reports
-- ---------------------------------------------------------------------------
grant select on public.question_reports to authenticated;
-- Begründung: UI zeigt „bereits gemeldet“. Melden selbst nur per RPC report_question,
-- die prüft, ob man die Frage wirklich beantwortet hat. Fremde Meldungen: nur Admin (RPC).
create policy question_reports_select_own on public.question_reports
  for select to authenticated
  using (reporter_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- push_subscriptions
-- ---------------------------------------------------------------------------
grant select, insert, delete on public.push_subscriptions to authenticated;
-- Begründung: Geräteverwaltung durch den Nutzer selbst. Endpoints sind faktisch
-- Zugangs-URLs zum Push-Kanal eines Geräts – daher nie fremde lesbar.
create policy push_subscriptions_select_own on public.push_subscriptions
  for select to authenticated using (user_id = (select auth.uid()));
create policy push_subscriptions_insert_own on public.push_subscriptions
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy push_subscriptions_delete_own on public.push_subscriptions
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- notifications – KEINE Policy, keine Rechte.
-- Begründung: rein serverinterne Outbox (pg_cron + Edge Function mit service_role).
-- ---------------------------------------------------------------------------
