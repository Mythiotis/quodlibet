-- Sicherheit: RLS-Verbote, Spaltenrechte, Funktionsrechte, Registrierung nur mit Einladung
begin;
select no_plan();

select tests.create_user('alice') as a \gset
select tests.create_user('bob') as b \gset
select tests.create_user('carol') as c \gset

-- Duell alice vs bob, alice spielt Runde 1
select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select tests.logout();
select tests.play_turn(:'duel'::uuid, :'a'::uuid, 't');

-- ---------------------------------------------------------------- questions
select tests.login_as(:'a'::uuid);
select throws_ok('select * from public.questions', '42501', null,
  'authenticated kann questions nicht lesen');
select throws_ok($$select correct_index from public.questions limit 1$$, '42501', null,
  'authenticated kann correct_index nicht lesen');
select throws_ok($$insert into public.questions (category_id, difficulty, text, answers, correct_index)
                   values (1, 1, 'Hack hack hack hack', array['a','b','c','d'], 0)$$, '42501', null,
  'authenticated kann keine Fragen anlegen');
select tests.logout();

select tests.login_anon();
select throws_ok('select * from public.questions', '42501', null, 'anon kann questions nicht lesen');
select throws_ok('select * from public.profiles', '42501', null, 'anon kann profiles nicht lesen');
select throws_ok($$select public.next_question('00000000-0000-0000-0000-000000000000')$$, '42501', null,
  'anon kann next_question nicht aufrufen');
select throws_ok($$select public.list_my_duels()$$, '42501', null, 'anon kann list_my_duels nicht aufrufen');
select tests.logout();

-- ---------------------------------------------------------------- invites / notifications
select tests.login_as(:'a'::uuid);
select throws_ok('select * from public.invites', '42501', null, 'invites nicht lesbar');
select throws_ok('select * from public.notifications', '42501', null, 'notifications nicht lesbar');

-- ---------------------------------------------------------------- profiles
select lives_ok($$update public.profiles set display_name = 'Alice!' where id = auth.uid()$$,
  'eigenen Anzeigenamen ändern erlaubt');
select throws_ok($$update public.profiles set is_admin = true where id = auth.uid()$$, '42501', null,
  'is_admin nicht änderbar');
select throws_ok($$update public.profiles set elo = 3000 where id = auth.uid()$$, '42501', null,
  'elo nicht änderbar');
select throws_ok($$update public.profiles set username = 'admin' where id = auth.uid()$$, '42501', null,
  'username nicht änderbar');
update public.profiles set display_name = 'Gehackt' where id = :'b'::uuid;
select throws_ok($$delete from public.profiles where id = auth.uid()$$, '42501', null, 'profil nicht löschbar');
select tests.logout();
select is((select display_name from public.profiles where id = :'b'::uuid), 'bob',
  'fremdes Profil wurde nicht verändert');

-- ---------------------------------------------------------------- duels
select tests.login_as(:'c'::uuid);
select is((select count(*)::int from public.duels), 0, 'carol sieht fremde Duelle nicht');
select is((select count(*)::int from public.duel_rounds), 0, 'carol sieht fremde Runden nicht');
select is((select count(*)::int from public.duel_answers), 0, 'carol sieht fremde Antworten nicht');
select throws_ok($$select public.get_duel('$$ || :'duel' || $$')$$, 'P0001', 'DUEL_NOT_FOUND',
  'carol kann fremdes Duell nicht per RPC laden');
select tests.logout();

select tests.login_as(:'b'::uuid);
select is((select count(*)::int from public.duels), 1, 'bob sieht sein Duell');
select is((select count(*)::int from public.duel_answers), 0, 'bob sieht alices Antworten nicht direkt');
select throws_ok($$insert into public.duels (player_a, player_b) values (auth.uid(), '$$ || :'c' || $$')$$,
  '42501', null, 'Duelle nicht direkt anlegbar');
select throws_ok($$update public.duels set winner = auth.uid()$$, '42501', null, 'Duelle nicht direkt änderbar');
select throws_ok($$update public.duel_answers set is_correct = true$$, '42501', null,
  'Antworten nicht direkt änderbar');
select throws_ok($$delete from public.duel_rounds$$, '42501', null, 'Runden nicht löschbar');
select tests.logout();

-- ---------------------------------------------------------------- interne Funktionen
select tests.login_as(:'a'::uuid);
select throws_ok($$select public.process_deadlines()$$, '42501', null, 'process_deadlines nicht aufrufbar');
select throws_ok($$select public._finish_duel('$$ || :'duel' || $$', 'completed', null)$$, '42501', null,
  '_finish_duel nicht aufrufbar');
select throws_ok($$select public._pick_questions(1::smallint, auth.uid(), auth.uid(), null)$$, '42501', null,
  '_pick_questions nicht aufrufbar');
select throws_ok($$select public.invite_precheck('X', 'y')$$, '42501', null, 'invite_precheck nicht aufrufbar');
select throws_ok($$select public.admin_create_invite('x')$$, '42501', 'FORBIDDEN',
  'Admin-RPC für Nicht-Admin verboten');
select throws_ok($$select public.admin_list_reports()$$, '42501', 'FORBIDDEN', 'admin_list_reports verboten');
select tests.logout();

-- ---------------------------------------------------------------- next_question gibt keine Lösung preis
select tests.login_as(:'b'::uuid);
select public.next_question(:'duel'::uuid) as q \gset
select is((:'q'::jsonb) ->> 'state', 'question', 'bob bekommt eine Frage');
select ok(not ((:'q'::jsonb) ? 'correct_index'), 'Payload ohne correct_index');
select ok(not ((:'q'::jsonb)::text ilike '%correct%'), 'Payload enthält nirgends correct');
select is(jsonb_array_length((:'q'::jsonb) -> 'answers'), 4, '4 Antworten');
select tests.logout();

-- ---------------------------------------------------------------- push_subscriptions
select tests.login_as(:'a'::uuid);
select lives_ok($$insert into public.push_subscriptions (user_id, endpoint, p256dh, auth)
                  values (auth.uid(), 'https://push.example/a', 'k', 's')$$, 'eigenes Push-Abo anlegen');
select throws_ok($$insert into public.push_subscriptions (user_id, endpoint, p256dh, auth)
                   values ('$$ || :'b' || $$', 'https://push.example/b', 'k', 's')$$, '42501', null,
  'Push-Abo für andere nicht anlegbar');
select tests.logout();
select tests.login_as(:'b'::uuid);
select is((select count(*)::int from public.push_subscriptions), 0, 'fremde Push-Abos unsichtbar');
select tests.logout();

-- ---------------------------------------------------------------- Registrierung
select throws_ok($$insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
                   values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
                           'authenticated', 'x@users.quodlibet.invalid',
                           '{"username":"eve","invite_code":"FALSCH1234"}')$$,
  'P0001', 'INVITE_INVALID', 'Registrierung ohne gültigen Code scheitert');

insert into public.invites (code) values ('GUELTIG123');
select lives_ok($$insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
                  values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
                          'authenticated', 'dave@users.quodlibet.invalid',
                          '{"username":"Dave","invite_code":"gueltig123"}')$$, 'Registrierung mit Code klappt');
select is((select username from public.profiles where username = 'dave'), 'dave', 'Username kleingeschrieben');
select throws_ok($$insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
                   values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
                           'authenticated', 'dave2@users.quodlibet.invalid',
                           '{"username":"dave2","invite_code":"GUELTIG123"}')$$,
  'P0001', 'INVITE_USED', 'Code ist nur einmal verwendbar');

insert into public.invites (code) values ('ZWEITER12');
select throws_ok($$insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
                   values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
                           'authenticated', 'dave3@users.quodlibet.invalid',
                           '{"username":"dave","invite_code":"ZWEITER12"}')$$,
  'P0001', 'USERNAME_TAKEN', 'Username schon vergeben');
select throws_ok($$insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
                   values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated',
                           'authenticated', 'dave4@users.quodlibet.invalid',
                           '{"username":"x!","invite_code":"ZWEITER12"}')$$,
  'P0001', 'USERNAME_INVALID', 'Ungültiger Username');
insert into public.invites (code, expires_at) values ('ABGELAUFEN', now() - interval '1 day');
select is(public.invite_precheck('abgelaufen', 'neu'), 'INVITE_EXPIRED', 'precheck: abgelaufen');
select is(public.invite_precheck('ZWEITER12', 'neu_user'), 'OK', 'precheck: ok');
select is(public.invite_precheck('ZWEITER12', 'alice'), 'USERNAME_TAKEN', 'precheck: vergeben');

select * from finish();
rollback;
