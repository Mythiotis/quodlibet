-- Timer: serverseitige Prüfung, Kulanz, Idempotenz, Doppelabgabe
-- Hinweis: now() ist innerhalb der Test-Transaktion konstant – „vergangene Zeit“
-- wird durch Zurücksetzen von served_at simuliert.
begin;
select no_plan();

select tests.create_user('tim') as a \gset
select tests.create_user('tom') as b \gset

select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select public.next_question(:'duel'::uuid) -> 'categories' -> 0 ->> 'id' as cat \gset
select public.choose_category(:'duel'::uuid, :'cat'::smallint) as q1 \gset
select is((:'q1'::jsonb) ->> 'state', 'question', 'choose_category liefert direkt Frage 1');
select is(((:'q1'::jsonb) ->> 'time_limit_s')::int, 60, '60 Sekunden');

-- Idempotenz: erneutes next_question liefert dieselbe Frage mit gleichem served_at
select is(public.next_question(:'duel'::uuid) ->> 'question_id', (:'q1'::jsonb) ->> 'question_id',
  'Reload: gleiche Frage');
select is(public.next_question(:'duel'::uuid) ->> 'served_at', (:'q1'::jsonb) ->> 'served_at',
  'Reload: Timer läuft weiter (gleiches served_at)');
select is((select count(*)::int from public.duel_answers where duel_id = :'duel'), 1, 'nur 1 Zeile');

-- Antwortreihenfolge ist eine Permutation von 0..3
select is((select array_agg(x::int order by x) from jsonb_array_elements_text((:'q1'::jsonb) -> 'answers') e,
                  lateral (select (e::jsonb ->> 'index') as x) _), array[0, 1, 2, 3], 'Antworten sind Permutation');
select tests.logout();

-- ---------------------------------------------------------------- Frage 1: nach 66 s → Timeout
update public.duel_answers set served_at = now() - interval '66 seconds'
 where duel_id = :'duel' and q_no = 1;
select correct_index as c1 from public.questions where id = ((:'q1'::jsonb) ->> 'question_id')::bigint \gset
select tests.login_as(:'a'::uuid);
select public.submit_answer(:'duel'::uuid, 1::smallint, 1::smallint, :'c1'::smallint) as r1 \gset
select is(((:'r1'::jsonb) ->> 'is_correct')::boolean, false, 'richtige Antwort nach 66 s zählt nicht');
select is(((:'r1'::jsonb) ->> 'timed_out')::boolean, true, 'als Timeout markiert');
select is(((:'r1'::jsonb) ->> 'time_ms')::int, 60000, 'Zeit = 60 s');
select is(((:'r1'::jsonb) ->> 'correct_index')::int, :'c1'::int, 'Lösung wird nach Abgabe gezeigt');
select ok((:'r1'::jsonb) ? 'explanation', 'Erklärung wird nach Abgabe gezeigt');
select throws_ok($$select public.submit_answer('$$ || :'duel' || $$', 1::smallint, 1::smallint, 0::smallint)$$,
  'P0001', 'ALREADY_ANSWERED', 'keine Doppelabgabe');
select throws_ok($$select public.submit_answer('$$ || :'duel' || $$', 1::smallint, 3::smallint, 0::smallint)$$,
  'P0001', 'QUESTION_NOT_SERVED', 'nicht ausgelieferte Frage kann nicht beantwortet werden');
select throws_ok($$select public.submit_answer('$$ || :'duel' || $$', 1::smallint, 2::smallint, 7::smallint)$$,
  'P0001', 'INVALID_CHOICE', 'ungültiger Index');

-- ---------------------------------------------------------------- Frage 2: nach 64 s (Kulanz) → zählt
select public.next_question(:'duel'::uuid) as q2 \gset
select tests.logout();
update public.duel_answers set served_at = now() - interval '64 seconds'
 where duel_id = :'duel' and q_no = 2;
select correct_index as c2 from public.questions where id = ((:'q2'::jsonb) ->> 'question_id')::bigint \gset
select tests.login_as(:'a'::uuid);
select public.submit_answer(:'duel'::uuid, 1::smallint, 2::smallint, :'c2'::smallint) as r2 \gset
select is(((:'r2'::jsonb) ->> 'is_correct')::boolean, true, 'Antwort innerhalb der Kulanz zählt');
select is(((:'r2'::jsonb) ->> 'time_ms')::int, 60000, 'Zeit auf 60 s gedeckelt');

-- ---------------------------------------------------------------- Frage 3: nach 10 s
select public.next_question(:'duel'::uuid) as q3 \gset
select tests.logout();
update public.duel_answers set served_at = now() - interval '10 seconds'
 where duel_id = :'duel' and q_no = 3;
select correct_index as c3 from public.questions where id = ((:'q3'::jsonb) ->> 'question_id')::bigint \gset
select tests.login_as(:'a'::uuid);
select public.submit_answer(:'duel'::uuid, 1::smallint, 3::smallint, ((:'c3'::int + 1) % 4)::smallint) as r3 \gset
select is(((:'r3'::jsonb) ->> 'is_correct')::boolean, false, 'falsche Antwort ist falsch');
select is(((:'r3'::jsonb) ->> 'time_ms')::int, 10000, 'Zeit 10 s');
select is((:'r3'::jsonb) ->> 'next', 'turn_over', 'nach Frage 3 ist Zugende');
select tests.logout();

-- ---------------------------------------------------------------- App geschlossen: abgelaufene Frage wird beim nächsten Öffnen verbucht
select tests.login_as(:'b'::uuid);
select public.next_question(:'duel'::uuid) as b1 \gset
select tests.logout();
update public.duel_answers set served_at = now() - interval '5 minutes'
 where duel_id = :'duel' and user_id = :'b'::uuid and q_no = 1;
select tests.login_as(:'b'::uuid);
select public.next_question(:'duel'::uuid) as b2 \gset
select is(((:'b2'::jsonb) ->> 'q_no')::int, 2, 'nach Wiederöffnen geht es mit Frage 2 weiter');
select tests.logout();
select is((select is_correct from public.duel_answers where duel_id = :'duel' and user_id = :'b'::uuid and q_no = 1),
  false, 'abgelaufene Frage als falsch verbucht');
select is((select time_ms from public.duel_answers where duel_id = :'duel' and user_id = :'b'::uuid and q_no = 1),
  60000, 'mit 60 s');

select * from finish();
rollback;
