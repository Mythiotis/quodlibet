-- Meldungen (inkl. Auto-Sperre) und Admin-Funktionen
begin;
select no_plan();

-- unabhängig von lokalen Spieldaten (alles wird am Ende zurückgerollt)
delete from public.question_reports;
delete from public.duels;
delete from auth.users;

select tests.create_user('mia') as a \gset
select tests.create_user('noah') as b \gset
select tests.create_user('olga') as c \gset

select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select tests.logout();
select tests.play_turn(:'duel'::uuid, :'a'::uuid, 't');
select tests.play_turn(:'duel'::uuid, :'b'::uuid, 't');
select question_ids[1] as qid from public.duel_rounds where duel_id = :'duel' and round_no = 1 \gset

-- ---------------------------------------------------------------- Melden
select tests.login_as(:'c'::uuid);
select throws_ok($$select public.report_question($$ || :'qid' || $$, 'falsche_antwort')$$, 'P0001', 'NOT_ANSWERED',
  'nur selbst beantwortete Fragen meldbar');
select tests.logout();

select tests.login_as(:'a'::uuid);
select is((public.report_question(:'qid'::bigint, 'falsche_antwort', 2::smallint, 'Ist eigentlich C'))
          ->> 'suspended', 'false', 'erste Meldung: noch nicht gesperrt');
select throws_ok($$select public.report_question($$ || :'qid' || $$, 'mehrdeutig')$$, 'P0001', 'ALREADY_REPORTED',
  'nicht doppelt melden');
select is((select count(*)::int from public.question_reports), 1, 'eigene Meldung sichtbar');
select tests.logout();

select tests.login_as(:'b'::uuid);
select is((select count(*)::int from public.question_reports), 0, 'fremde Meldungen unsichtbar');
select is((public.report_question(:'qid'::bigint, 'mehrdeutig')) ->> 'suspended', 'true',
  'zweite Meldung einer anderen Person: automatisch gesperrt');
select tests.logout();
select is((select status from public.questions where id = :'qid'), 'suspended'::public.question_status, 'Status suspended');

-- „zu leicht“ zählt nicht für die Auto-Sperre
select question_ids[2] as qid2 from public.duel_rounds where duel_id = :'duel' and round_no = 1 \gset
select tests.login_as(:'a'::uuid);
select public.report_question(:'qid2'::bigint, 'zu_leicht');
select tests.logout();
select tests.login_as(:'b'::uuid);
select is((public.report_question(:'qid2'::bigint, 'zu_leicht')) ->> 'suspended', 'false',
  '„zu leicht“ sperrt nicht');
select tests.logout();

-- gesperrte Fragen werden nicht mehr gezogen
select ok(not (:'qid'::bigint = any (public._pick_questions(
  (select category_id from public.questions where id = :'qid'), :'c'::uuid, :'c'::uuid, null))),
  'gesperrte Frage wird nicht ausgewählt');

-- ---------------------------------------------------------------- Admin
update public.profiles set is_admin = true where id = :'c'::uuid;
select tests.login_as(:'c'::uuid);
select is(jsonb_array_length(public.admin_list_reports()), 2, 'Admin sieht 2 gemeldete Fragen');
select is((select r -> 'reports' -> 0 ->> 'comment' from jsonb_array_elements(public.admin_list_reports()) r
            where (r ->> 'id')::bigint = :'qid'::bigint), 'Ist eigentlich C', 'Kommentar sichtbar');
select ok(public.admin_list_reports() -> 0 ? 'correct_index', 'Admin sieht die Lösung');

select lives_ok($$select public.admin_update_question($$ || :'qid' || $$, 'Korrigierte Testfrage, welche ist richtig?',
  array['Eins','Zwei','Drei','Vier'], 2::smallint, 'Neu erklärt', 'https://example.org/neu', null,
  2::smallint, 1::smallint)$$, 'Frage korrigieren');
select throws_ok($$select public.admin_update_question($$ || :'qid' || $$, 'Kaputte Frage mit doppelten Antworten',
  array['Eins','eins','Drei','Vier'], 2::smallint, null, null, null, 2::smallint, 1::smallint)$$, '23514', null,
  'doppelte Antworten werden abgelehnt');
select lives_ok($$select public.admin_set_question_status($$ || :'qid' || $$, 'active')$$, 'wieder aktivieren');
select lives_ok($$select public.admin_resolve_reports($$ || :'qid' || $$, 'korrigiert')$$, 'Meldungen erledigen');
select is(jsonb_array_length(public.admin_list_reports()), 1, 'nur noch 1 offene');

select public.admin_create_invite('für Oma') as code \gset
select ok(:'code' ~ '^[A-HJKMNP-Z2-9]{10}$', 'Einladungscode 10 Zeichen ohne verwechselbare');
select is((select i ->> 'note' from jsonb_array_elements(public.admin_list_invites()) i where i ->> 'code' = :'code'),
  'für Oma', 'Einladung gelistet');
select is(jsonb_array_length(public.admin_list_users()), 3, '3 Nutzer');
select is(jsonb_array_length(public.admin_question_stats()), 16, 'Statistik für 16 Kategorien');
select tests.logout();

-- Duplikatschutz auf DB-Ebene
select throws_ok($$insert into public.questions (category_id, difficulty, text, answers, correct_index)
                   values (1, 1, 'KORRIGIERTE testfrage welche ist richtig', array['a','b','c','d'], 0)$$,
  '23505', null, 'Duplikat (Groß/Klein, Satzzeichen ignoriert) wird abgelehnt');

select * from finish();
rollback;
