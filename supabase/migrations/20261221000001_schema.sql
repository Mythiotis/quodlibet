-- Quodlibet – Grundschema
-- Fragen und Lösungen liegen ausschließlich hier in der DB (nie im Repo / Client-Bundle).

create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_cron;

create type public.duel_status as enum ('active', 'finished', 'expired', 'declined');
create type public.question_status as enum ('active', 'suspended', 'retired');
create type public.report_reason as enum
  ('falsche_antwort', 'mehrdeutig', 'veraltet', 'tippfehler', 'zu_leicht', 'sonstiges');

-- ---------------------------------------------------------------------------
-- Profile
-- ---------------------------------------------------------------------------
create table public.profiles (
  id             uuid primary key references auth.users (id) on delete cascade,
  username       text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name   text not null check (char_length(btrim(display_name)) between 1 and 30),
  avatar_emoji   text not null default '🦉' check (char_length(avatar_emoji) between 1 and 16),
  avatar_color   text not null default '#F7C8D0' check (avatar_color ~ '^#[0-9A-Fa-f]{6}$'),
  elo            int  not null default 1000,
  is_admin       boolean not null default false,
  last_active_at timestamptz,
  created_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Einladungen (Einmal-Codes)
-- ---------------------------------------------------------------------------
create table public.invites (
  code       text primary key check (code ~ '^[A-Z0-9]{6,16}$'),
  note       text check (char_length(note) <= 100),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days',
  used_by    uuid references public.profiles (id) on delete set null,
  used_at    timestamptz
);

-- ---------------------------------------------------------------------------
-- Kategorien & Fragen
-- ---------------------------------------------------------------------------
create table public.categories (
  id     smallint primary key,
  slug   text not null unique check (slug ~ '^[a-z0-9-]+$'),
  name   text not null,
  emoji  text not null,
  active boolean not null default true
);

-- Genau 4 nicht-leere, paarweise verschiedene Antworten (≤ 120 Zeichen).
create function public._answers_valid(a text[]) returns boolean
language sql immutable set search_path = '' as $$
  select a is not null
     and array_ndims(a) = 1
     and cardinality(a) = 4
     and (select bool_and(x is not null and char_length(btrim(x)) between 1 and 120) from unnest(a) x)
     and (select count(distinct lower(btrim(x))) from unnest(a) x) = 4
$$;

create table public.questions (
  id            bigint generated always as identity primary key,
  category_id   smallint not null references public.categories (id),
  difficulty    smallint not null check (difficulty between 1 and 3),
  text          text not null check (char_length(btrim(text)) between 10 and 300),
  answers       text[] not null check (public._answers_valid(answers)),
  correct_index smallint not null check (correct_index between 0 and 3),
  explanation   text check (char_length(explanation) <= 600),
  source_url    text check (source_url ~ '^https?://\S+$'),
  source_note   text check (char_length(source_note) <= 200),
  status        public.question_status not null default 'active',
  -- Duplikatschutz: Fragetext ohne Groß/Klein, Leerraum und Satzzeichen
  content_hash  text generated always as
                  (md5(regexp_replace(lower(text), '[[:space:][:punct:]]+', '', 'g'))) stored unique,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index questions_category_status_idx on public.questions (category_id, status, difficulty);

-- ---------------------------------------------------------------------------
-- Duelle
-- ---------------------------------------------------------------------------
create table public.duels (
  id              uuid primary key default gen_random_uuid(),
  player_a        uuid not null references public.profiles (id) on delete cascade, -- Herausforderer
  player_b        uuid not null references public.profiles (id) on delete cascade,
  status          public.duel_status not null default 'active',
  current_turn    uuid references public.profiles (id) on delete set null,
  turn_started_at timestamptz not null default now(),
  reminders_sent  smallint not null default 0,
  -- Endstand wird erst beim Duellende geschrieben (kein Spoiler während des Spiels)
  score_a         smallint,
  score_b         smallint,
  time_a_ms       int,
  time_b_ms       int,
  winner          uuid references public.profiles (id) on delete set null, -- NULL + finished = Remis
  finish_reason   text check (finish_reason in ('completed', 'timeout')),
  elo_delta_a     smallint,
  elo_delta_b     smallint,
  rematch_of      uuid references public.duels (id) on delete set null,
  created_at      timestamptz not null default now(),
  finished_at     timestamptz,
  check (player_a <> player_b)
);
create unique index duels_one_active_per_pair
  on public.duels (least(player_a, player_b), greatest(player_a, player_b))
  where status = 'active';
create index duels_player_a_idx on public.duels (player_a, status);
create index duels_player_b_idx on public.duels (player_b, status);
create index duels_deadline_idx on public.duels (turn_started_at) where status = 'active';

create table public.duel_rounds (
  duel_id              uuid not null references public.duels (id) on delete cascade,
  round_no             smallint not null check (round_no between 1 and 6),
  chooser_id           uuid not null references public.profiles (id) on delete cascade,
  offered_category_ids smallint[] not null check (cardinality(offered_category_ids) between 1 and 3),
  category_id          smallint references public.categories (id),
  question_ids         bigint[] check (question_ids is null or cardinality(question_ids) = 3),
  created_at           timestamptz not null default now(),
  chosen_at            timestamptz,
  primary key (duel_id, round_no)
);

create table public.duel_answers (
  duel_id      uuid not null,
  round_no     smallint not null,
  q_no         smallint not null check (q_no between 1 and 3),
  user_id      uuid not null references public.profiles (id) on delete cascade,
  question_id  bigint not null references public.questions (id),
  answer_order smallint[] not null,            -- Anzeige-Reihenfolge (Original-Indizes)
  served_at    timestamptz not null default now(),
  answered_at  timestamptz,
  choice       smallint check (choice between 0 and 3), -- Original-Index; NULL = Zeit abgelaufen
  is_correct   boolean,
  time_ms      int check (time_ms between 0 and 60000),
  primary key (duel_id, round_no, q_no, user_id),
  foreign key (duel_id, round_no) references public.duel_rounds (duel_id, round_no) on delete cascade
);
create index duel_answers_user_question_idx on public.duel_answers (user_id, question_id);
create index duel_answers_question_idx on public.duel_answers (question_id);
create index duel_answers_open_idx on public.duel_answers (duel_id, user_id) where answered_at is null;

-- ---------------------------------------------------------------------------
-- Meldungen
-- ---------------------------------------------------------------------------
create table public.question_reports (
  id              bigint generated always as identity primary key,
  question_id     bigint not null references public.questions (id) on delete cascade,
  reporter_id     uuid not null references public.profiles (id) on delete cascade,
  reason          public.report_reason not null,
  suggested_index smallint check (suggested_index between 0 and 3),
  comment         text check (char_length(comment) <= 500),
  created_at      timestamptz not null default now(),
  resolved_at     timestamptz,
  resolution      text check (char_length(resolution) <= 200),
  unique (question_id, reporter_id)
);
create index question_reports_open_idx on public.question_reports (question_id) where resolved_at is null;

-- ---------------------------------------------------------------------------
-- Push
-- ---------------------------------------------------------------------------
create table public.push_subscriptions (
  id              bigint generated always as identity primary key,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  endpoint        text not null unique check (endpoint ~ '^https://'),
  p256dh          text not null,
  auth            text not null,
  user_agent      text check (char_length(user_agent) <= 300),
  created_at      timestamptz not null default now(),
  last_success_at timestamptz,
  failure_count   smallint not null default 0
);
create index push_subscriptions_user_idx on public.push_subscriptions (user_id);

-- Outbox: wird von pg_cron → Edge Function `push-dispatch` abgearbeitet (Phase 3)
create table public.notifications (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  kind       text not null check (kind in
               ('new_challenge', 'your_turn', 'reminder', 'duel_finished', 'duel_expired', 'duel_declined')),
  duel_id    uuid references public.duels (id) on delete cascade,
  payload    jsonb not null default '{}',
  created_at timestamptz not null default now(),
  not_before timestamptz not null default now(),
  sent_at    timestamptz,
  attempts   smallint not null default 0,
  last_error text
);
create index notifications_due_idx on public.notifications (not_before) where sent_at is null;

-- ---------------------------------------------------------------------------
-- Registrierung: nur mit gültigem Einladungscode.
-- Harte Garantie in der DB – selbst ein direkt angelegter Auth-Nutzer ohne
-- gültigen Code scheitert. (Öffentliche Registrierung ist zusätzlich abgeschaltet.)
-- ---------------------------------------------------------------------------
create function public._handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_code     text := upper(btrim(new.raw_user_meta_data ->> 'invite_code'));
  v_username text := lower(btrim(new.raw_user_meta_data ->> 'username'));
  v_display  text := btrim(coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  v_inv      public.invites;
begin
  select * into v_inv from public.invites where code = v_code for update;
  if not found then
    raise exception 'INVITE_INVALID';
  elsif v_inv.used_at is not null then
    raise exception 'INVITE_USED';
  elsif v_inv.expires_at < now() then
    raise exception 'INVITE_EXPIRED';
  end if;
  if v_username is null or v_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'USERNAME_INVALID';
  end if;
  if exists (select 1 from public.profiles where username = v_username) then
    raise exception 'USERNAME_TAKEN';
  end if;

  insert into public.profiles (id, username, display_name)
  values (new.id, v_username, coalesce(nullif(v_display, ''), v_username));

  update public.invites set used_by = new.id, used_at = now() where code = v_code;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public._handle_new_user();
