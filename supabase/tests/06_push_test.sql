-- Push: Outbox-Abarbeitung, Ruhezeiten, Registrierung von Geräten, Rechte
begin;
select no_plan();

-- unabhängig von lokalen Daten (wird am Ende zurückgerollt)
delete from public.push_subscriptions;
delete from public.notifications;

select tests.create_user('paula') as a \gset
select tests.create_user('quirin') as b \gset

-- ---------------------------------------------------------------- Registrierung
select tests.login_as(:'a'::uuid);
select lives_ok($$select public.register_push_subscription('https://push.example/dev1', repeat('k', 87), repeat('a', 22), 'Testgerät')$$,
  'Gerät registrieren');
select is((select count(*)::int from public.push_subscriptions), 1, 'eigenes Abo sichtbar');
select lives_ok($$select public.register_push_subscription('https://push.example/dev1', repeat('k', 87), repeat('a', 22))$$,
  'erneutes Registrieren desselben Geräts ist idempotent');
select is((select count(*)::int from public.push_subscriptions), 1, 'kein doppeltes Abo');
select throws_ok($$select public.register_push_subscription('http://unsicher.example', repeat('k', 87), repeat('a', 22))$$,
  'P0001', 'INVALID_ENDPOINT', 'nur https-Endpoints');
select throws_ok($$select public.push_claim_batch(10)$$, '42501', null, 'Client darf keine Nachrichten beanspruchen');
select throws_ok($$select public.kick_push_dispatch()$$, '42501', null, 'Client darf Versand nicht anstoßen');
select tests.logout();

-- Gerät wechselt den Besitzer (anderer Nutzer meldet sich am selben Gerät an)
select tests.login_as(:'b'::uuid);
select public.register_push_subscription('https://push.example/dev1', repeat('k', 87), repeat('a', 22));
select tests.logout();
select is((select user_id from public.push_subscriptions where endpoint = 'https://push.example/dev1'), :'b'::uuid,
  'Abo gehört jetzt Quirin');
select is((select count(*)::int from public.push_subscriptions), 1, 'weiterhin nur ein Abo pro Gerät');

select tests.login_as(:'b'::uuid);
select public.unregister_push_subscription('https://push.example/dev1');
select tests.logout();
select is((select count(*)::int from public.push_subscriptions), 0, 'Abmelden löscht das Abo');

-- ---------------------------------------------------------------- Outbox beanspruchen
delete from public.notifications;
insert into public.notifications (user_id, kind, payload, not_before) values
  (:'a'::uuid, 'your_turn', '{"opponent":"Quirin"}', now() - interval '1 minute'),
  (:'b'::uuid, 'reminder', '{}', now() + interval '3 hours');   -- noch in der Ruhezeit

select is((select count(*)::int from public.push_claim_batch(100)), 1, 'nur fällige Nachrichten werden beansprucht');
select is((select attempts from public.notifications where user_id = :'a'::uuid), 1::smallint, 'Versuch gezählt');
select ok((select not_before > now() from public.notifications where user_id = :'a'::uuid),
  'beanspruchte Nachricht ist für 5 Minuten zurückgestellt');
select is((select count(*)::int from public.push_claim_batch(100)), 0, 'zweiter Aufruf bekommt sie nicht erneut');

-- nach 5 Fehlversuchen wird aufgegeben
update public.notifications set attempts = 5, not_before = now() - interval '1 minute' where user_id = :'a'::uuid;
select is((select count(*)::int from public.push_claim_batch(100)), 0, 'nach 5 Versuchen nicht mehr beansprucht');
select public.kick_push_dispatch();
select ok((select sent_at is not null from public.notifications where user_id = :'a'::uuid),
  'kick_push_dispatch markiert aufgegebene Nachrichten als erledigt');

-- ohne Vault-Einträge passiert beim Anstoßen nichts (kein Fehler)
select lives_ok($$select public.kick_push_dispatch()$$, 'Anstoßen ohne Konfiguration ist harmlos');

-- ---------------------------------------------------------------- Einreihen aus dem Spiel
select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select tests.logout();
select tests.play_turn(:'duel'::uuid, :'a'::uuid, 't');
select is((select kind from public.notifications where user_id = :'b'::uuid and duel_id = :'duel'::uuid),
  'new_challenge', 'Spielzug reiht „Neue Herausforderung“ ein');

-- Cron-Job ist eingerichtet
select is((select schedule from cron.job where jobname = 'quodlibet-push'), '* * * * *', 'Push-Cron jede Minute');

select * from finish();
rollback;
