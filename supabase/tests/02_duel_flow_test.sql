-- Duellablauf: Rundenwechsel, Kategoriewahl, Punkte, Sieger, Elo, Sichtbarkeit, Revanche
begin;
select no_plan();

select tests.create_user('anna') as a \gset
select tests.create_user('ben') as b \gset

-- ------------------------------------------------------------------ Start
select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select public.next_question(:'duel'::uuid) as st \gset
select is((:'st'::jsonb) ->> 'state', 'choose_category', 'Anna muss zuerst Kategorie wählen');
select is(jsonb_array_length((:'st'::jsonb) -> 'categories'), 3, '3 Kategorien angeboten');
select throws_ok($$select public.create_duel('$$ || :'b' || $$')$$, 'P0001', 'DUEL_ALREADY_ACTIVE',
  'max. 1 offenes Duell pro Paar');
select throws_ok($$select public.create_duel(auth.uid())$$, 'P0001', 'CANNOT_CHALLENGE_SELF',
  'nicht gegen sich selbst');
select throws_ok($$select public.choose_category('$$ || :'duel' || $$', 99::smallint)$$, 'P0001',
  'CATEGORY_NOT_OFFERED', 'nur angebotene Kategorien wählbar');
select tests.logout();

-- Ben sieht die Herausforderung erst, wenn Anna Runde 1 gespielt hat
select tests.login_as(:'b'::uuid);
select is(jsonb_array_length(public.list_my_duels()), 0, 'Herausforderung vor Annas Runde 1 unsichtbar');
select throws_ok($$select public.submit_answer('$$ || :'duel' || $$', 1::smallint, 1::smallint, 0::smallint)$$,
  'P0001', 'NOT_YOUR_TURN', 'Ben darf nicht, solange Anna dran ist');
select tests.logout();

-- ------------------------------------------------------------------ Zug 1: Anna spielt R1
select is(tests.play_turn(:'duel'::uuid, :'a'::uuid, 't'), 3, 'Anna spielt 3 Fragen (R1)');
select is((select current_turn from public.duels where id = :'duel'), :'b'::uuid, 'danach ist Ben dran');
select is((select kind from public.notifications where user_id = :'b'::uuid and sent_at is null),
  'new_challenge', 'Ben bekommt „Neue Herausforderung“');

select tests.login_as(:'b'::uuid);
select is((public.list_my_duels() -> 0 ->> 'is_new_challenge')::boolean, true, 'Ben sieht neue Herausforderung');
select tests.logout();

-- Anna sieht Bens Antworten für R1 noch nicht, und Ben sieht Annas Ergebnis noch nicht
select tests.login_as(:'a'::uuid);
select is(public.get_duel(:'duel'::uuid) -> 'rounds' -> 0 -> 'questions' -> 0 -> 'opp', 'null'::jsonb,
  'Gegnerantwort vor Bens Runde unsichtbar');
select is((public.get_duel(:'duel'::uuid) -> 'score' ->> 'me')::int, 0, 'Punktestand erst nach beidseitiger Runde');
select tests.logout();

-- ------------------------------------------------------------------ Gegnerantwort direkt nach eigener Antwort
select tests.login_as(:'b'::uuid);
select public.next_question(:'duel'::uuid) as bq \gset
select tests.logout();
select correct_index as bc from public.questions where id = ((:'bq'::jsonb) ->> 'question_id')::bigint \gset
select tests.login_as(:'b'::uuid);
select ok(not ((:'bq'::jsonb) ? 'opp'), 'vor der Abgabe keine Gegnerantwort');
select public.submit_answer(:'duel'::uuid, 1::smallint, 1::smallint, ((:'bc'::int + 1) % 4)::smallint) as br \gset
select is(((:'br'::jsonb) -> 'opp' ->> 'correct')::boolean, true, 'nach der Abgabe: Annas (richtige) Antwort sofort sichtbar');
select is((:'br'::jsonb) -> 'opp' ->> 'name', 'anna', 'mit Gegnernamen');
select is(((:'br'::jsonb) -> 'opp' ->> 'choice')::int, :'bc'::int, 'Annas gewählter Index');
select is(jsonb_array_length(public.get_duel(:'duel'::uuid) -> 'rounds' -> 0 -> 'questions'), 1,
  'Ben sieht nur die schon beantwortete Frage');
select isnt(public.get_duel(:'duel'::uuid) -> 'rounds' -> 0 -> 'questions' -> 0 -> 'opp', 'null'::jsonb,
  'Duell-Übersicht zeigt Annas Antwort auf Frage 1');
select tests.logout();
-- Anna (erste Spielerin) hat bei ihrer Abgabe nichts vom Gegner gesehen
select tests.login_as(:'a'::uuid);
select is((public.get_duel(:'duel'::uuid) -> 'rounds' -> 0 -> 'questions' -> 1 -> 'opp'), 'null'::jsonb,
  'Anna sieht Bens Frage 2 noch nicht (nicht beantwortet)');
select tests.logout();

-- ------------------------------------------------------------------ Zug 2: Ben spielt R1 + wählt/spielt R2
select is(tests.play_turn(:'duel'::uuid, :'b'::uuid, 'f'), 5, 'Ben spielt Rest von R1 und R2 (5 Fragen)');
select is((select current_turn from public.duels where id = :'duel'), :'a'::uuid, 'danach ist Anna dran');
select is((select chooser_id from public.duel_rounds where duel_id = :'duel' and round_no = 2), :'b'::uuid,
  'R2 wählt Ben');
select is((select kind from public.notifications where user_id = :'a'::uuid and sent_at is null),
  'your_turn', 'Anna bekommt „Du bist dran“');

select tests.login_as(:'a'::uuid);
select is((public.get_duel(:'duel'::uuid) -> 'rounds' -> 0 -> 'questions' -> 0 -> 'opp' ->> 'correct')::boolean,
  false, 'nach beiden: Bens (falsche) Antwort für R1 sichtbar');
select is((public.get_duel(:'duel'::uuid) -> 'score' ->> 'me')::int, 3, 'sichtbarer Stand Anna 3');
select is((public.get_duel(:'duel'::uuid) -> 'score' ->> 'opp')::int, 0, 'sichtbarer Stand Ben 0');
select is(public.get_duel(:'duel'::uuid) -> 'rounds' -> 1 -> 'questions', '[]'::jsonb,
  'R2-Fragen für Anna unsichtbar, solange sie R2 nicht gespielt hat');
select tests.logout();

-- ------------------------------------------------------------------ Rest des Duells
select is(tests.play_turn(:'duel'::uuid, :'a'::uuid, 't'), 6, 'Anna: R2 + R3');
select is(tests.play_turn(:'duel'::uuid, :'b'::uuid, 'f'), 6, 'Ben: R3 + R4');
select is(tests.play_turn(:'duel'::uuid, :'a'::uuid, 't'), 6, 'Anna: R4 + R5');
select is(tests.play_turn(:'duel'::uuid, :'b'::uuid, 'f'), 6, 'Ben: R5 + R6');
select is((select status from public.duels where id = :'duel'), 'active'::public.duel_status,
  'vor Annas letzter Runde noch aktiv');
select is(tests.play_turn(:'duel'::uuid, :'a'::uuid, 't'), 3, 'Anna: R6');

select is((select status from public.duels where id = :'duel'), 'finished'::public.duel_status, 'Duell beendet');
select is((select count(*)::int from public.duel_answers where duel_id = :'duel'), 36, '36 Antworten');
select is((select count(distinct question_id)::int from public.duel_answers where duel_id = :'duel'), 18,
  '18 verschiedene Fragen');
select is((select count(*)::int from public.duel_rounds where duel_id = :'duel'), 6, '6 Runden');
select is((select array_agg(chooser_id = :'a'::uuid order by round_no) from public.duel_rounds where duel_id = :'duel'),
  array[true, false, true, false, true, false], 'Wähler abwechselnd A,B,A,B,A,B');
select is((select score_a from public.duels where id = :'duel'), 18::smallint, 'Anna 18 Punkte');
select is((select score_b from public.duels where id = :'duel'), 0::smallint, 'Ben 0 Punkte');
select is((select winner from public.duels where id = :'duel'), :'a'::uuid, 'Anna gewinnt');
select is((select elo from public.profiles where id = :'a'::uuid), 1016, 'Elo Anna 1000 → 1016');
select is((select elo from public.profiles where id = :'b'::uuid), 984, 'Elo Ben 1000 → 984');
select is((select (elo_delta_a + elo_delta_b)::int from public.duels where id = :'duel'), 0, 'Elo-Summe 0');
select is((select count(*)::int from public.notifications where duel_id = :'duel' and kind = 'duel_finished'), 2,
  'beide bekommen „Duell beendet“');

select tests.login_as(:'b'::uuid);
select is(public.get_duel(:'duel'::uuid) ->> 'result', 'lost', 'Ben: Ergebnis verloren');
select is((public.get_duel(:'duel'::uuid) -> 'score' ->> 'opp')::int, 18, 'Ben sieht Endstand');
select is(public.next_question(:'duel'::uuid) ->> 'state', 'finished', 'next_question nach Ende: finished');

-- ------------------------------------------------------------------ Revanche
select public.create_duel(null, :'duel'::uuid) as rematch \gset
select is((select player_b from public.duels where id = :'rematch'), :'a'::uuid, 'Revanche gegen Anna');
select is((select rematch_of from public.duels where id = :'rematch'), :'duel'::uuid, 'rematch_of gesetzt');
select tests.logout();

-- ------------------------------------------------------------------ Remis & Zeit-Tiebreak
select tests.create_user('clara') as c \gset
select tests.create_user('dora') as d \gset
select tests.login_as(:'c'::uuid);
select public.create_duel(:'d'::uuid) as draw \gset
select tests.logout();
select tests.play_full_duel(:'draw'::uuid, :'c'::uuid, :'d'::uuid, 't', 't');
select is((select winner from public.duels where id = :'draw'), null, 'gleiche Punkte + gleiche Zeit = Remis');
select is((select elo_delta_a from public.duels where id = :'draw'), 0::smallint, 'Remis bei gleichem Elo: ±0');

select tests.create_user('emil') as e \gset
select tests.create_user('fritz') as f \gset
select tests.login_as(:'e'::uuid);
select public.create_duel(:'f'::uuid) as tb \gset
select tests.logout();
-- bis vor Emils letzte Runde spielen
select tests.play_turn(:'tb'::uuid, :'e'::uuid, 't');
select tests.play_turn(:'tb'::uuid, :'f'::uuid, 't');
select tests.play_turn(:'tb'::uuid, :'e'::uuid, 't');
select tests.play_turn(:'tb'::uuid, :'f'::uuid, 't');
select tests.play_turn(:'tb'::uuid, :'e'::uuid, 't');
select tests.play_turn(:'tb'::uuid, :'f'::uuid, 't');
update public.duel_answers set time_ms = 5000 where duel_id = :'tb' and user_id = :'f'::uuid;
select tests.play_turn(:'tb'::uuid, :'e'::uuid, 't');
select is((select winner from public.duels where id = :'tb'), :'e'::uuid, 'Gleichstand: schnellerer gewinnt');

-- ------------------------------------------------------------------ Zufallsgegner
select tests.create_user('gina') as g \gset
update public.profiles set last_active_at = null;
select tests.login_as(:'g'::uuid);
select throws_ok($$select public.create_duel()$$, 'P0001', 'NO_OPPONENT_AVAILABLE', 'kein aktiver Gegner');
select tests.logout();
update public.profiles set last_active_at = now() where id = :'c'::uuid;
select tests.login_as(:'g'::uuid);
select public.create_duel() as rnd \gset
select tests.logout();
select is((select player_b from public.duels where id = :'rnd'), :'c'::uuid, 'Zufallsgegner = einzig aktiver');

-- ------------------------------------------------------------------ Ablehnen
select tests.play_turn(:'rnd'::uuid, :'g'::uuid, 't');
select tests.login_as(:'c'::uuid);
select lives_ok($$select public.decline_duel('$$ || :'rnd' || $$')$$, 'Clara lehnt ab');
select tests.logout();
select is((select status from public.duels where id = :'rnd'), 'declined'::public.duel_status, 'Status declined');
select is((select kind from public.notifications where user_id = :'g'::uuid and duel_id = :'rnd'),
  'duel_declined', 'Gina wird informiert');

-- ------------------------------------------------------------------ Statistik & Rangliste
select tests.login_as(:'a'::uuid);
select is((public.my_stats() -> 'totals' ->> 'correct')::int, 18, 'Anna: 18 richtige');
select is((public.my_stats() ->> 'current_streak')::int, 1, 'Anna: Serie 1');
select is((select wins from public.leaderboard() where user_id = :'a'::uuid), 1, 'Rangliste: Anna 1 Sieg');
select is((select user_id from public.leaderboard() limit 1), :'a'::uuid, 'Anna führt die Rangliste an');
select tests.logout();

select * from finish();
rollback;
