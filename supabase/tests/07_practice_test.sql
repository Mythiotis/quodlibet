-- Übungsmodus: nur Admins, keine Lösung vor der Antwort, zählt für nichts
begin;
select no_plan();

select tests.create_user('ulla') as adm \gset
select tests.create_user('viktor') as usr \gset
update public.profiles set is_admin = true where id = :'adm'::uuid;

-- ---------------------------------------------------------------- Rechte
select tests.login_as(:'usr'::uuid);
select throws_ok($$select public.practice_next()$$, '42501', null, 'Nicht-Admin darf nicht üben');
select throws_ok($$select public.practice_answer(1, 0::smallint)$$, '42501', null, 'Nicht-Admin darf nicht antworten');
select throws_ok($$select count(*) from public.practice_answers$$, '42501', null, 'Tabelle für Clients nicht lesbar');
select tests.logout();

select tests.login_anon();
select throws_ok($$select public.practice_next()$$, '42501', null, 'anonym: kein Zugriff');
select tests.logout();

-- ---------------------------------------------------------------- Ablauf
select tests.login_as(:'adm'::uuid);
select public.practice_next() as q1 \gset
select ok(not (:'q1'::jsonb ? 'correct_index'), 'Frage enthält keine Lösung');
select ok(:'q1'::jsonb::text !~ 'explanation', 'Frage enthält keine Erklärung');
select is(jsonb_array_length(:'q1'::jsonb -> 'answers'), 4, 'vier Antworten');
select is((:'q1'::jsonb -> 'progress' ->> 'answered')::int, 0, 'noch nichts geübt');

select is((public.practice_next() ->> 'practice_id'), :'q1'::jsonb ->> 'practice_id',
  'Neuladen liefert dieselbe offene Frage');

-- richtige Antwort geben (Lösung als Superuser nachschlagen)
select tests.logout();
select correct_index as ci from public.questions where id = (:'q1'::jsonb ->> 'question_id')::bigint \gset
select tests.login_as(:'adm'::uuid);

select public.practice_answer((:'q1'::jsonb ->> 'practice_id')::bigint, :'ci'::smallint) as r1 \gset
select is((:'r1'::jsonb ->> 'is_correct')::boolean, true, 'richtige Antwort erkannt');
select is((:'r1'::jsonb ->> 'correct_index')::int, :'ci'::int, 'Lösung nach der Antwort');
select throws_ok(format('select public.practice_answer(%s, 0::smallint)', :'q1'::jsonb ->> 'practice_id'),
  'P0001', 'ALREADY_ANSWERED', 'keine zweite Antwort');
select lives_ok(format($$select public.report_question(%s, 'mehrdeutig', null, 'beim Üben aufgefallen')$$,
  :'q1'::jsonb ->> 'question_id'), 'geübte Frage kann gemeldet werden');

select public.practice_next() as q2 \gset
select isnt((:'q2'::jsonb ->> 'question_id'), (:'q1'::jsonb ->> 'question_id'), 'nächste Frage ist eine neue');
select is((:'q2'::jsonb -> 'progress' ->> 'correct')::int, 1, 'Fortschritt zählt richtige');

select public.practice_answer((:'q2'::jsonb ->> 'practice_id')::bigint, null) as r2 \gset
select is((:'r2'::jsonb ->> 'timed_out')::boolean, true, 'NULL = Zeit abgelaufen');
select is((:'r2'::jsonb ->> 'is_correct')::boolean, false, 'Zeitablauf ist falsch');

-- Kategorie-Filter
select is((public.practice_next(3::smallint) -> 'category' ->> 'id')::int, 3, 'Kategorie-Filter greift');

-- fremde Übungsfrage nicht beantwortbar
select tests.logout();
insert into public.practice_answers (user_id, question_id, answer_order)
values (:'usr'::uuid, (:'q1'::jsonb ->> 'question_id')::bigint, '{0,1,2,3}') returning id as foreign_id \gset
select tests.login_as(:'adm'::uuid);
select throws_ok(format('select public.practice_answer(%s, 0::smallint)', :'foreign_id'),
  'P0001', 'NOT_FOUND', 'fremde Übungsfrage nicht beantwortbar');

select lives_ok($$select public.practice_reset()$$, 'Fortschritt zurücksetzen');
select is((public.practice_next() -> 'progress' ->> 'answered')::int, 0, 'nach Reset wieder bei 0');
select tests.logout();

-- zählt für nichts
select is((select elo from public.profiles where id = :'adm'::uuid), 1000, 'Elo unverändert');
select is((select count(*)::int from public.duel_answers where user_id = :'adm'::uuid), 0, 'keine Duell-Antworten');

select * from finish();
rollback;
