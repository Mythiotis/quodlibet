-- Quodlibet – Spiellogik (SECURITY DEFINER RPCs), Fristen, Elo
--
-- Alle Funktionen: SECURITY DEFINER + `search_path = ''` (voll qualifizierte Namen).
-- Rechte werden am Ende explizit vergeben: nur die öffentliche API für `authenticated`.
--
-- Konstanten: 6 Runden × 3 Fragen · 60 s pro Frage (+5 s Kulanz) · 72 h pro Zug.

-- ===========================================================================
-- Hilfsfunktionen (intern)
-- ===========================================================================

create function public._uid() returns uuid
language plpgsql stable set search_path = '' as $$
declare v uuid := auth.uid();
begin
  if v is null then
    raise exception 'NOT_AUTHENTICATED' using errcode = '28000';
  end if;
  return v;
end $$;

create function public._require_admin() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := public._uid();
begin
  if not exists (select 1 from public.profiles where id = v and is_admin) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  return v;
end $$;

-- Ruhezeit 22–8 Uhr (Europe/Berlin): Versand auf den nächsten 8-Uhr-Zeitpunkt schieben.
create function public._next_send_time(p_at timestamptz) returns timestamptz
language sql stable set search_path = '' as $$
  select case
    when (p_at at time zone 'Europe/Berlin')::time >= time '22:00'
      then (((p_at at time zone 'Europe/Berlin')::date + 1) + time '08:00') at time zone 'Europe/Berlin'
    when (p_at at time zone 'Europe/Berlin')::time < time '08:00'
      then ((p_at at time zone 'Europe/Berlin')::date + time '08:00') at time zone 'Europe/Berlin'
    else p_at
  end
$$;

create function public._enqueue(p_user uuid, p_kind text, p_duel uuid, p_payload jsonb default '{}')
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_user is null then return; end if;
  -- „Du bist dran“-artige Nachrichten zum selben Duell nicht stapeln
  if p_kind in ('new_challenge', 'your_turn', 'reminder') then
    delete from public.notifications
     where user_id = p_user and duel_id = p_duel and sent_at is null
       and kind in ('new_challenge', 'your_turn', 'reminder');
  end if;
  insert into public.notifications (user_id, kind, duel_id, payload, not_before)
  values (p_user, p_kind, p_duel, coalesce(p_payload, '{}'), public._next_send_time(now()));
end $$;

create function public._profile_json(p_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name,
                            'avatar_emoji', p.avatar_emoji, 'avatar_color', p.avatar_color, 'elo', p.elo)
  from public.profiles p where p.id = p_id
$$;

create function public._category_json(p_id smallint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'emoji', c.emoji)
  from public.categories c where c.id = p_id
$$;

create function public._answered_count(p_duel uuid, p_round smallint, p_user uuid) returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.duel_answers
   where duel_id = p_duel and round_no = p_round and user_id = p_user and answered_at is not null
$$;

create function public._answered_total(p_duel uuid, p_user uuid) returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.duel_answers
   where duel_id = p_duel and user_id = p_user and answered_at is not null
$$;

-- 3 zufällige Kategorien mit genug Fragen; bevorzugt solche mit ≥ 3 Fragen,
-- die beide Spieler noch nie gesehen haben.
create function public._pick_categories(p_a uuid, p_b uuid) returns smallint[]
language sql volatile security definer set search_path = '' as $$
  with stats as (
    select q.category_id,
           count(*) filter (where not exists (
             select 1 from public.duel_answers da
              where da.question_id = q.id and da.user_id in (p_a, p_b))) as unseen
      from public.questions q
      join public.categories c on c.id = q.category_id and c.active
     where q.status = 'active'
     group by q.category_id
    having count(*) >= 3
  )
  select coalesce(array_agg(category_id), '{}')
    from (select category_id from stats order by (unseen >= 3) desc, random() limit 3) s
$$;

-- 3 Fragen einer Kategorie: bevorzugt ungesehen und je eine pro Schwierigkeit,
-- sonst am längsten nicht gesehene. Nie eine Frage, die schon in diesem Duell vorkam.
create function public._pick_questions(p_cat smallint, p_a uuid, p_b uuid, p_exclude bigint[])
returns bigint[] language sql volatile security definer set search_path = '' as $$
  with c as (
    select q.id, q.difficulty,
           (select max(da.served_at) from public.duel_answers da
             where da.question_id = q.id and da.user_id in (p_a, p_b)) as last_seen,
           random() as r
      from public.questions q
     where q.category_id = p_cat and q.status = 'active'
       and not (q.id = any (coalesce(p_exclude, '{}')))
  ), ranked as (
    select *, row_number() over (partition by difficulty order by last_seen nulls first, r) as rn
      from c
  ), picked as (
    select id, difficulty from ranked
     order by (last_seen is not null), rn, last_seen nulls first, r
     limit 3
  )
  select coalesce(array_agg(id order by difficulty, id), '{}') from picked
$$;

create function public._create_round(p_duel uuid, p_round smallint, p_chooser uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  d public.duels;
  v_offered smallint[];
begin
  select * into d from public.duels where id = p_duel;
  v_offered := public._pick_categories(d.player_a, d.player_b);
  if cardinality(v_offered) = 0 then
    raise exception 'NOT_ENOUGH_QUESTIONS';
  end if;
  insert into public.duel_rounds (duel_id, round_no, chooser_id, offered_category_ids)
  values (p_duel, p_round, p_chooser, v_offered);
end $$;

-- Antwort verbuchen. p_choice NULL oder Abgabe nach 65 s = Zeit abgelaufen (falsch, 60 s).
create function public._record_answer(a public.duel_answers, p_choice smallint)
returns public.duel_answers language plpgsql security definer set search_path = '' as $$
declare
  v_correct_idx smallint;
  v_timeout     boolean := p_choice is null or now() > a.served_at + interval '65 seconds';
  v_ms          int := greatest(0, (extract(epoch from (now() - a.served_at)) * 1000)::int);
  r             public.duel_answers;
begin
  select correct_index into v_correct_idx from public.questions where id = a.question_id;
  update public.duel_answers
     set answered_at = least(now(), a.served_at + interval '65 seconds'),
         choice      = case when v_timeout then null else p_choice end,
         is_correct  = (not v_timeout and p_choice = v_correct_idx),
         time_ms     = case when v_timeout then 60000 else least(v_ms, 60000) end
   where duel_id = a.duel_id and round_no = a.round_no and q_no = a.q_no and user_id = a.user_id
  returning * into r;
  return r;
end $$;

-- Duell beenden: Endstand, Sieger, Elo (atomar), Benachrichtigungen.
create function public._finish_duel(p_duel uuid, p_reason text, p_loser uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  d        public.duels;
  v_sa     int; v_sb int; v_ta int; v_tb int;
  v_winner uuid;
  v_s_a    numeric;
  v_ra     int; v_rb int;
  v_delta  int;
  v_name_a text; v_name_b text;
begin
  select * into d from public.duels where id = p_duel;
  if d.status <> 'active' then return; end if;

  -- offene (ausgelieferte, unbeantwortete) Fragen als Timeout schließen
  update public.duel_answers
     set answered_at = served_at + interval '60 seconds', choice = null, is_correct = false, time_ms = 60000
   where duel_id = p_duel and answered_at is null;

  select coalesce(sum(case when is_correct then 1 else 0 end) filter (where user_id = d.player_a), 0),
         coalesce(sum(case when is_correct then 1 else 0 end) filter (where user_id = d.player_b), 0),
         coalesce(sum(time_ms) filter (where user_id = d.player_a), 0),
         coalesce(sum(time_ms) filter (where user_id = d.player_b), 0)
    into v_sa, v_sb, v_ta, v_tb
    from public.duel_answers where duel_id = p_duel;

  if p_reason = 'timeout' then
    v_winner := case when p_loser = d.player_a then d.player_b else d.player_a end;
  elsif v_sa > v_sb then v_winner := d.player_a;
  elsif v_sb > v_sa then v_winner := d.player_b;
  elsif v_ta < v_tb then v_winner := d.player_a;   -- Gleichstand: schneller gewinnt
  elsif v_tb < v_ta then v_winner := d.player_b;
  else v_winner := null;                           -- Remis
  end if;

  v_s_a := case when v_winner = d.player_a then 1 when v_winner = d.player_b then 0 else 0.5 end;

  -- Profile in fester Reihenfolge sperren (keine Deadlocks)
  perform 1 from public.profiles where id in (d.player_a, d.player_b) order by id for update;
  select elo, display_name into v_ra, v_name_a from public.profiles where id = d.player_a;
  select elo, display_name into v_rb, v_name_b from public.profiles where id = d.player_b;
  v_delta := round(32 * (v_s_a - 1 / (1 + power(10::numeric, (v_rb - v_ra) / 400.0))))::int;

  update public.profiles set elo = elo + v_delta where id = d.player_a;
  update public.profiles set elo = elo - v_delta where id = d.player_b;

  update public.duels
     set status = 'finished', current_turn = null, finished_at = now(),
         score_a = v_sa, score_b = v_sb, time_a_ms = v_ta, time_b_ms = v_tb,
         winner = v_winner, finish_reason = p_reason,
         elo_delta_a = v_delta, elo_delta_b = -v_delta
   where id = p_duel;

  perform public._enqueue(d.player_a, 'duel_finished', p_duel, jsonb_build_object(
    'opponent', v_name_b, 'reason', p_reason,
    'result', case when v_winner = d.player_a then 'won' when v_winner is null then 'draw' else 'lost' end));
  perform public._enqueue(d.player_b, 'duel_finished', p_duel, jsonb_build_object(
    'opponent', v_name_a, 'reason', p_reason,
    'result', case when v_winner = d.player_b then 'won' when v_winner is null then 'draw' else 'lost' end));
end $$;

-- Nach jeder verbuchten Antwort: Runden-/Zugwechsel bestimmen. Duell ist vom Aufrufer gesperrt.
-- Rückgabe: 'continue' (weitere Frage) | 'choose' (Kategorie wählen) | 'turn_over' | 'finished'
create function public._advance(p_duel uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  d       public.duels;
  v_me    uuid;
  v_other uuid;
  v_max   smallint;
  v_next  uuid;
begin
  select * into d from public.duels where id = p_duel;
  if d.status <> 'active' then return 'finished'; end if;
  v_me    := d.current_turn;
  v_other := case when v_me = d.player_a then d.player_b else d.player_a end;

  -- noch offene Fragen in einer bereits gewählten Runde?
  if exists (select 1 from public.duel_rounds r
              where r.duel_id = p_duel and r.question_ids is not null
                and public._answered_count(p_duel, r.round_no, v_me) < 3) then
    return 'continue';
  end if;

  -- wartet eine Runde auf meine Kategoriewahl?
  if exists (select 1 from public.duel_rounds r
              where r.duel_id = p_duel and r.category_id is null and r.chooser_id = v_me) then
    return 'choose';
  end if;

  select max(round_no) into v_max from public.duel_rounds where duel_id = p_duel;

  if public._answered_count(p_duel, v_max, v_other) = 3 then
    -- beide haben die letzte Runde gespielt
    if v_max = 6 then
      perform public._finish_duel(p_duel, 'completed', null);
      return 'finished';
    end if;
    -- Runden 1,3,5 wählt A, 2,4,6 wählt B (= immer wer die Vorrunde als Zweiter beendet)
    v_next := case when (v_max + 1) % 2 = 1 then d.player_a else d.player_b end;
    perform public._create_round(p_duel, (v_max + 1)::smallint, v_next);
    if v_next = v_me then
      return 'choose';
    end if;
  end if;

  -- Zug abgeben
  update public.duels
     set current_turn = v_other, turn_started_at = now(), reminders_sent = 0
   where id = p_duel;
  perform public._enqueue(
    v_other,
    case when public._answered_total(p_duel, v_other) = 0 then 'new_challenge' else 'your_turn' end,
    p_duel,
    jsonb_build_object('opponent', (select display_name from public.profiles where id = v_me)));
  return 'turn_over';
end $$;

-- Frage für den Client – OHNE Lösung. Antworten in gespeicherter Zufallsreihenfolge,
-- jeweils mit Original-Index (den schickt der Client bei der Abgabe zurück).
create function public._question_payload(a public.duel_answers) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'state', 'question',
    'round_no', a.round_no,
    'q_no', a.q_no,
    'question_id', q.id,
    'category', public._category_json(q.category_id),
    'difficulty', q.difficulty,
    'text', q.text,
    'answers', (select jsonb_agg(jsonb_build_object('index', o, 'text', q.answers[o + 1]) order by ord)
                  from unnest(a.answer_order) with ordinality as t(o, ord)),
    'served_at', a.served_at,
    'deadline_at', a.served_at + interval '60 seconds',
    'server_now', now(),
    'time_limit_s', 60)
  from public.questions q where q.id = a.question_id
$$;

-- Sichtbarer Spielstand: nur Runden, die beide gespielt haben (bzw. alles nach Duellende).
create function public._visible_scores(p_duel uuid, p_me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with d as (select * from public.duels where id = p_duel),
  vis as (
    select r.round_no from public.duel_rounds r, d
     where r.duel_id = p_duel
       and (d.status <> 'active'
            or (public._answered_count(p_duel, r.round_no, d.player_a) = 3
                and public._answered_count(p_duel, r.round_no, d.player_b) = 3))
  )
  select jsonb_build_object(
    'me',  count(*) filter (where a.user_id = p_me and a.is_correct),
    'opp', count(*) filter (where a.user_id <> p_me and a.is_correct))
  from public.duel_answers a
  where a.duel_id = p_duel and a.round_no in (select round_no from vis)
$$;

-- ===========================================================================
-- Öffentliche Spiel-API (authenticated)
-- ===========================================================================

create function public.touch_activity() returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.profiles set last_active_at = now() where id = public._uid();
end $$;

-- Neues Duell. p_opponent NULL = Zufallsgegner (aktiv in den letzten 14 Tagen).
-- p_rematch_of = Revanche gegen den Gegner dieses Duells.
create function public.create_duel(p_opponent uuid default null, p_rematch_of uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := public._uid();
  v_opp uuid := p_opponent;
  v_id  uuid;
  src   public.duels;
begin
  if p_rematch_of is not null then
    select * into src from public.duels where id = p_rematch_of;
    if not found or v_me not in (src.player_a, src.player_b) then
      raise exception 'DUEL_NOT_FOUND';
    end if;
    v_opp := case when src.player_a = v_me then src.player_b else src.player_a end;
  end if;

  if v_opp is null then
    select p.id into v_opp
      from public.profiles p
     where p.id <> v_me
       and p.last_active_at > now() - interval '14 days'
       and not exists (
         select 1 from public.duels d
          where d.status = 'active'
            and least(d.player_a, d.player_b) = least(p.id, v_me)
            and greatest(d.player_a, d.player_b) = greatest(p.id, v_me))
     order by random() limit 1;
    if v_opp is null then
      raise exception 'NO_OPPONENT_AVAILABLE';
    end if;
  end if;

  if v_opp = v_me then raise exception 'CANNOT_CHALLENGE_SELF'; end if;
  if not exists (select 1 from public.profiles where id = v_opp) then
    raise exception 'USER_NOT_FOUND';
  end if;

  begin
    insert into public.duels (player_a, player_b, current_turn, rematch_of)
    values (v_me, v_opp, v_me, p_rematch_of)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'DUEL_ALREADY_ACTIVE';
  end;

  perform public._create_round(v_id, 1::smallint, v_me);
  update public.profiles set last_active_at = now() where id = v_me;
  return v_id;
end $$;

-- Herausforderung ablehnen: nur B, nur solange B noch nichts gespielt hat.
create function public.decline_duel(p_duel uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._uid();
  d    public.duels;
begin
  select * into d from public.duels where id = p_duel for update;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  if d.player_b <> v_me or d.status <> 'active' or public._answered_total(p_duel, v_me) > 0 then
    raise exception 'CANNOT_DECLINE';
  end if;
  update public.duels set status = 'declined', current_turn = null, finished_at = now() where id = p_duel;
  perform public._enqueue(d.player_a, 'duel_declined', p_duel,
    jsonb_build_object('opponent', (select display_name from public.profiles where id = v_me)));
end $$;

-- Nächster Schritt im eigenen Zug. Idempotent: Reload liefert dieselbe offene Frage
-- mit derselben Restzeit; abgelaufene Fragen werden als falsch verbucht.
-- Rückgabe state: 'question' | 'choose_category' | 'waiting' | 'finished'
create function public.next_question(p_duel uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := public._uid();
  d       public.duels;
  a       public.duel_answers;
  r       public.duel_rounds;
  v_qno   smallint;
  v_order smallint[];
begin
  select * into d from public.duels where id = p_duel for update;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  update public.profiles set last_active_at = now() where id = v_me;

  loop
    if d.status <> 'active' then
      return jsonb_build_object('state', 'finished');
    end if;
    if d.current_turn is distinct from v_me then
      return jsonb_build_object('state', 'waiting');
    end if;

    -- bereits ausgelieferte, offene Frage?
    select * into a from public.duel_answers
     where duel_id = p_duel and user_id = v_me and answered_at is null;
    if found then
      if now() > a.served_at + interval '65 seconds' then
        perform public._record_answer(a, null);
        perform public._advance(p_duel);
        select * into d from public.duels where id = p_duel;
        continue;
      end if;
      return public._question_payload(a);
    end if;

    -- nächste Frage in einer gewählten, noch nicht fertigen Runde
    select * into r from public.duel_rounds rr
     where rr.duel_id = p_duel and rr.question_ids is not null
       and public._answered_count(p_duel, rr.round_no, v_me) < 3
     order by rr.round_no limit 1;
    if found then
      v_qno := public._answered_count(p_duel, r.round_no, v_me) + 1;
      select array_agg(i::smallint order by random()) into v_order from generate_series(0, 3) i;
      insert into public.duel_answers (duel_id, round_no, q_no, user_id, question_id, answer_order)
      values (p_duel, r.round_no, v_qno, v_me, r.question_ids[v_qno], v_order)
      returning * into a;
      return public._question_payload(a);
    end if;

    -- Kategoriewahl ausstehend?
    select * into r from public.duel_rounds rr
     where rr.duel_id = p_duel and rr.category_id is null and rr.chooser_id = v_me;
    if found then
      return jsonb_build_object(
        'state', 'choose_category',
        'round_no', r.round_no,
        'categories', (select jsonb_agg(public._category_json(c) order by ord)
                         from unnest(r.offered_category_ids) with ordinality as t(c, ord)));
    end if;

    return jsonb_build_object('state', 'waiting');
  end loop;
end $$;

-- Kategorie wählen → zieht 3 Fragen und liefert direkt die erste aus.
create function public.choose_category(p_duel uuid, p_category smallint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._uid();
  d    public.duels;
  r    public.duel_rounds;
  v_qs bigint[];
begin
  select * into d from public.duels where id = p_duel for update;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  if d.status <> 'active' or d.current_turn is distinct from v_me then raise exception 'NOT_YOUR_TURN'; end if;

  select * into r from public.duel_rounds
   where duel_id = p_duel and category_id is null and chooser_id = v_me
   for update;
  if not found then raise exception 'NO_CHOICE_PENDING'; end if;
  if not (p_category = any (r.offered_category_ids)) then raise exception 'CATEGORY_NOT_OFFERED'; end if;

  v_qs := public._pick_questions(p_category, d.player_a, d.player_b,
            (select coalesce(array_agg(x), '{}')
               from public.duel_rounds rr, unnest(rr.question_ids) x
              where rr.duel_id = p_duel));
  if cardinality(v_qs) <> 3 then raise exception 'NOT_ENOUGH_QUESTIONS'; end if;

  update public.duel_rounds
     set category_id = p_category, question_ids = v_qs, chosen_at = now()
   where duel_id = p_duel and round_no = r.round_no;

  return public.next_question(p_duel);
end $$;

-- Antwort abgeben. Erst NACH dem Speichern gibt es Lösung, Erklärung und Quelle.
create function public.submit_answer(p_duel uuid, p_round smallint, p_q smallint, p_choice smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := public._uid();
  d       public.duels;
  a       public.duel_answers;
  q       public.questions;
  v_next  text;
begin
  if p_choice is not null and p_choice not between 0 and 3 then raise exception 'INVALID_CHOICE'; end if;

  select * into d from public.duels where id = p_duel for update;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  if d.status <> 'active' or d.current_turn is distinct from v_me then raise exception 'NOT_YOUR_TURN'; end if;

  select * into a from public.duel_answers
   where duel_id = p_duel and round_no = p_round and q_no = p_q and user_id = v_me;
  if not found then raise exception 'QUESTION_NOT_SERVED'; end if;
  if a.answered_at is not null then raise exception 'ALREADY_ANSWERED'; end if;

  a := public._record_answer(a, p_choice);
  v_next := public._advance(p_duel);

  select * into q from public.questions where id = a.question_id;
  return jsonb_build_object(
    'question_id', q.id,
    'is_correct', a.is_correct,
    'timed_out', a.choice is null,
    'chosen_index', a.choice,
    'correct_index', q.correct_index,
    'time_ms', a.time_ms,
    'explanation', q.explanation,
    'source_url', q.source_url,
    'source_note', q.source_note,
    'next', v_next);
end $$;

-- Gesamtzustand eines Duells für die UI.
create function public.get_duel(p_duel uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := public._uid();
  d     public.duels;
  v_opp uuid;
begin
  select * into d from public.duels where id = p_duel;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  v_opp := case when d.player_a = v_me then d.player_b else d.player_a end;

  return jsonb_build_object(
    'id', d.id,
    'status', d.status,
    'my_turn', d.status = 'active' and d.current_turn = v_me,
    'i_am_challenger', d.player_a = v_me,
    'me', public._profile_json(v_me),
    'opponent', public._profile_json(v_opp),
    'created_at', d.created_at,
    'turn_started_at', d.turn_started_at,
    'turn_deadline', case when d.status = 'active' then d.turn_started_at + interval '72 hours' end,
    'finished_at', d.finished_at,
    'finish_reason', d.finish_reason,
    'result', case when d.status <> 'finished' then null
                   when d.winner = v_me then 'won' when d.winner is null then 'draw' else 'lost' end,
    'elo_delta', case when d.player_a = v_me then d.elo_delta_a else d.elo_delta_b end,
    'rematch_of', d.rematch_of,
    'score', public._visible_scores(p_duel, v_me),
    'rounds', coalesce((
      select jsonb_agg(jsonb_build_object(
        'round_no', r.round_no,
        'chooser_is_me', r.chooser_id = v_me,
        'category', case when r.category_id is not null then public._category_json(r.category_id) end,
        'me_done', public._answered_count(p_duel, r.round_no, v_me) = 3,
        'opp_done', public._answered_count(p_duel, r.round_no, v_opp) = 3,
        'questions', coalesce((
          select jsonb_agg(jsonb_build_object(
            'q_no', my.q_no,
            'question_id', q.id,
            'text', q.text,
            'answers', to_jsonb(q.answers),
            'correct_index', q.correct_index,
            'explanation', q.explanation,
            'source_url', q.source_url,
            'source_note', q.source_note,
            'my_choice', my.choice,
            'my_correct', my.is_correct,
            'my_time_ms', my.time_ms,
            -- Gegner erst sichtbar, wenn beide die Runde gespielt haben (oder Duell vorbei)
            'opp', case when (d.status <> 'active'
                              or (public._answered_count(p_duel, r.round_no, v_me) = 3
                                  and public._answered_count(p_duel, r.round_no, v_opp) = 3))
                             and op.answered_at is not null
                        then jsonb_build_object('choice', op.choice, 'correct', op.is_correct, 'time_ms', op.time_ms)
                   end
          ) order by my.q_no)
          from public.duel_answers my
          join public.questions q on q.id = my.question_id
          left join public.duel_answers op
                 on op.duel_id = my.duel_id and op.round_no = my.round_no
                and op.q_no = my.q_no and op.user_id = v_opp
          where my.duel_id = p_duel and my.round_no = r.round_no
            and my.user_id = v_me and my.answered_at is not null), '[]'::jsonb)
      ) order by r.round_no)
      from public.duel_rounds r where r.duel_id = p_duel), '[]'::jsonb));
end $$;

-- Startbildschirm. Herausforderungen, deren Runde 1 der Herausforderer noch nicht
-- fertig gespielt hat, sind für den Herausgeforderten unsichtbar.
create function public.list_my_duels() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := public._uid();
begin
  return coalesce((
    select jsonb_agg(x.j order by x.sort1, x.sort2 desc)
    from (
      select jsonb_build_object(
               'id', d.id,
               'status', d.status,
               'my_turn', d.status = 'active' and d.current_turn = v_me,
               'is_new_challenge', d.status = 'active' and d.player_b = v_me
                                   and public._answered_total(d.id, v_me) = 0,
               'opponent', public._profile_json(case when d.player_a = v_me then d.player_b else d.player_a end),
               'score', public._visible_scores(d.id, v_me),
               'round_no', (select max(round_no) from public.duel_rounds where duel_id = d.id),
               'turn_deadline', case when d.status = 'active' then d.turn_started_at + interval '72 hours' end,
               'finished_at', d.finished_at,
               'finish_reason', d.finish_reason,
               'result', case when d.status <> 'finished' then null
                              when d.winner = v_me then 'won' when d.winner is null then 'draw' else 'lost' end,
               'elo_delta', case when d.player_a = v_me then d.elo_delta_a else d.elo_delta_b end
             ) as j,
             case when d.status = 'active' and d.current_turn = v_me then 0
                  when d.status = 'active' then 1 else 2 end as sort1,
             coalesce(d.finished_at, d.turn_started_at) as sort2
        from public.duels d
       where v_me in (d.player_a, d.player_b)
         and not (d.player_b = v_me and public._answered_count(d.id, 1::smallint, d.player_a) < 3)
         and (d.status = 'active' or d.finished_at > now() - interval '30 days')
    ) x), '[]'::jsonb);
end $$;

create function public.leaderboard()
returns table (user_id uuid, username text, display_name text, avatar_emoji text, avatar_color text,
               elo int, games int, wins int, losses int, draws int)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._uid();
  return query
  select p.id, p.username, p.display_name, p.avatar_emoji, p.avatar_color, p.elo,
         count(d.id)::int,
         count(d.id) filter (where d.winner = p.id)::int,
         count(d.id) filter (where d.winner is not null and d.winner <> p.id)::int,
         count(d.id) filter (where d.winner is null and d.id is not null)::int
    from public.profiles p
    left join public.duels d on d.status = 'finished' and p.id in (d.player_a, d.player_b)
   group by p.id
   order by p.elo desc, p.display_name;
end $$;

-- Eigene Statistik: pro Kategorie, Bilanz pro Gegner, Siegesserien.
create function public.my_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me      uuid := public._uid();
  v_cur     int := 0;
  v_best    int := 0;
  v_run     int := 0;
  v_counting boolean := true;
  rec       record;
begin
  -- Serien: aktuelle (von neu nach alt) und beste
  for rec in
    select (d.winner = v_me) as won from public.duels d
     where d.status = 'finished' and v_me in (d.player_a, d.player_b)
     order by d.finished_at desc
  loop
    if coalesce(rec.won, false) then
      v_run := v_run + 1;
      if v_counting then v_cur := v_cur + 1; end if;
    else
      v_counting := false;
      v_run := 0;
    end if;
    v_best := greatest(v_best, v_run);
  end loop;

  return jsonb_build_object(
    'elo', (select elo from public.profiles where id = v_me),
    'rank', (select count(*) + 1 from public.profiles p
              where p.elo > (select elo from public.profiles where id = v_me)),
    'current_streak', v_cur,
    'best_streak', v_best,
    'totals', (select jsonb_build_object('answered', count(*), 'correct', count(*) filter (where is_correct))
                 from public.duel_answers where user_id = v_me and answered_at is not null),
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object('category', public._category_json(c.id),
                                          'answered', s.answered, 'correct', s.correct)
                       order by c.id)
        from public.categories c
        left join lateral (
          select count(*) as answered, count(*) filter (where a.is_correct) as correct
            from public.duel_answers a join public.questions q on q.id = a.question_id
           where a.user_id = v_me and a.answered_at is not null and q.category_id = c.id) s on true
       where c.active), '[]'::jsonb),
    'opponents', coalesce((
      select jsonb_agg(jsonb_build_object('opponent', public._profile_json(o.opp),
                                          'games', o.games, 'wins', o.wins, 'losses', o.losses, 'draws', o.draws)
                       order by o.games desc)
        from (select case when d.player_a = v_me then d.player_b else d.player_a end as opp,
                     count(*) as games,
                     count(*) filter (where d.winner = v_me) as wins,
                     count(*) filter (where d.winner is not null and d.winner <> v_me) as losses,
                     count(*) filter (where d.winner is null) as draws
                from public.duels d
               where d.status = 'finished' and v_me in (d.player_a, d.player_b)
               group by 1) o), '[]'::jsonb));
end $$;

-- Frage melden. Ab 2 offenen Meldungen verschiedener Personen (ohne „zu leicht“)
-- wird die Frage automatisch gesperrt.
create function public.report_question(p_question bigint, p_reason public.report_reason,
                                       p_suggested smallint default null, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me        uuid := public._uid();
  v_n         int;
  v_suspended boolean := false;
begin
  if not exists (select 1 from public.duel_answers
                  where user_id = v_me and question_id = p_question and answered_at is not null) then
    raise exception 'NOT_ANSWERED';
  end if;
  if p_suggested is not null and p_suggested not between 0 and 3 then raise exception 'INVALID_CHOICE'; end if;

  begin
    insert into public.question_reports (question_id, reporter_id, reason, suggested_index, comment)
    values (p_question, v_me, p_reason, p_suggested, nullif(btrim(p_comment), ''));
  exception when unique_violation then
    raise exception 'ALREADY_REPORTED';
  end;

  select count(distinct reporter_id) into v_n from public.question_reports
   where question_id = p_question and resolved_at is null and reason <> 'zu_leicht';
  if v_n >= 2 then
    update public.questions set status = 'suspended', updated_at = now()
     where id = p_question and status = 'active';
    v_suspended := found;
  end if;
  return jsonb_build_object('suspended', v_suspended);
end $$;

-- ===========================================================================
-- Fristen (pg_cron alle 10 Minuten)
-- ===========================================================================
create function public.process_deadlines() returns int
language plpgsql security definer set search_path = '' as $$
declare
  d     record;
  v_age interval;
  v_n   int := 0;
begin
  for d in
    select * from public.duels
     where status = 'active' and turn_started_at < now() - interval '24 hours'
     for update skip locked
  loop
    v_age := now() - d.turn_started_at;
    if v_age >= interval '72 hours' then
      if public._answered_total(d.id, d.player_b) = 0 then
        -- B hat nie gespielt (oder A hat Runde 1 nie beendet): verfällt ohne Wertung
        update public.duels set status = 'expired', current_turn = null, finished_at = now() where id = d.id;
        if d.current_turn = d.player_b then
          perform public._enqueue(d.player_a, 'duel_expired', d.id,
            jsonb_build_object('opponent', (select display_name from public.profiles where id = d.player_b)));
        end if;
      else
        perform public._finish_duel(d.id, 'timeout', d.current_turn);
      end if;
      v_n := v_n + 1;
    elsif v_age >= interval '48 hours' and d.reminders_sent < 2 then
      update public.duels set reminders_sent = 2 where id = d.id;
      perform public._enqueue(d.current_turn, 'reminder', d.id, jsonb_build_object(
        'opponent', (select display_name from public.profiles
                      where id = case when d.current_turn = d.player_a then d.player_b else d.player_a end),
        'hours_left', 24));
      v_n := v_n + 1;
    elsif v_age >= interval '24 hours' and d.reminders_sent < 1 then
      update public.duels set reminders_sent = 1 where id = d.id;
      perform public._enqueue(d.current_turn, 'reminder', d.id, jsonb_build_object(
        'opponent', (select display_name from public.profiles
                      where id = case when d.current_turn = d.player_a then d.player_b else d.player_a end),
        'hours_left', 48));
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;

select cron.schedule('quodlibet-deadlines', '*/10 * * * *', $$select public.process_deadlines()$$);
