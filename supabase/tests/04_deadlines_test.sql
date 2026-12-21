-- Fristen: Erinnerungen 24 h / 48 h, Timeout nach 72 h, Verfall, Ruhezeiten
begin;
select no_plan();

select tests.create_user('ida') as a \gset
select tests.create_user('jan') as b \gset
select tests.create_user('kai') as c \gset
select tests.create_user('lea') as d \gset

-- ---------------------------------------------------------------- Ruhezeiten
select is(public._next_send_time('2026-12-21 12:00:00+01'), '2026-12-21 12:00:00+01'::timestamptz, 'mittags sofort');
select is(public._next_send_time('2026-12-21 23:30:00+01'), '2026-12-22 08:00:00+01'::timestamptz, '23:30 → 8:00');
select is(public._next_send_time('2026-12-22 06:59:00+01'), '2026-12-22 08:00:00+01'::timestamptz, '6:59 → 8:00');
select is(public._next_send_time('2026-07-01 21:59:00+02'), '2026-07-01 21:59:00+02'::timestamptz, 'Sommerzeit 21:59 sofort');
select is(public._next_send_time('2026-07-01 22:00:00+02'), '2026-07-02 08:00:00+02'::timestamptz, 'Sommerzeit 22:00 → 8:00');

-- ---------------------------------------------------------------- Duell 1: Ida vs Jan, Jan hat schon gespielt
select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as d1 \gset
select tests.logout();
select tests.play_turn(:'d1'::uuid, :'a'::uuid, 't');
select tests.play_turn(:'d1'::uuid, :'b'::uuid, 't');   -- jetzt ist Ida dran
delete from public.notifications;

update public.duels set turn_started_at = now() - interval '25 hours' where id = :'d1';
select public.process_deadlines();
select is((select reminders_sent from public.duels where id = :'d1'), 1::smallint, '24 h: 1. Erinnerung');
select is((select count(*)::int from public.notifications where user_id = :'a'::uuid and kind = 'reminder'), 1,
  'Ida bekommt Erinnerung');
select public.process_deadlines();
select is((select count(*)::int from public.notifications where kind = 'reminder'), 1, 'keine doppelte Erinnerung');

update public.duels set turn_started_at = now() - interval '49 hours' where id = :'d1';
select public.process_deadlines();
select is((select reminders_sent from public.duels where id = :'d1'), 2::smallint, '48 h: 2. Erinnerung');
select is((select (payload ->> 'hours_left')::int from public.notifications where kind = 'reminder'), 24,
  'noch 24 h');

update public.duels set turn_started_at = now() - interval '73 hours' where id = :'d1';
select public.process_deadlines();
select is((select status from public.duels where id = :'d1'), 'finished'::public.duel_status, '72 h: beendet');
select is((select finish_reason from public.duels where id = :'d1'), 'timeout', 'Grund: timeout');
select is((select winner from public.duels where id = :'d1'), :'b'::uuid, 'Jan gewinnt kampflos');
select ok((select elo from public.profiles where id = :'b'::uuid) > 1000, 'Elo wird gewertet');

-- ---------------------------------------------------------------- Duell 2: Kai fordert Lea, Lea spielt nie
select tests.login_as(:'c'::uuid);
select public.create_duel(:'d'::uuid) as d2 \gset
select tests.logout();
select tests.play_turn(:'d2'::uuid, :'c'::uuid, 't');
update public.duels set turn_started_at = now() - interval '73 hours' where id = :'d2';
select public.process_deadlines();
select is((select status from public.duels where id = :'d2'), 'expired'::public.duel_status, 'verfällt');
select is((select elo from public.profiles where id = :'c'::uuid), 1000, 'ohne Elo-Wertung');
select is((select kind from public.notifications where user_id = :'c'::uuid and duel_id = :'d2'), 'duel_expired',
  'Kai wird informiert');

-- ---------------------------------------------------------------- Duell 3: Kai fordert Ida, spielt Runde 1 nie zu Ende
select tests.login_as(:'c'::uuid);
select public.create_duel(:'a'::uuid) as d3 \gset
select tests.logout();
update public.duels set turn_started_at = now() - interval '73 hours' where id = :'d3';
select public.process_deadlines();
select is((select status from public.duels where id = :'d3'), 'expired'::public.duel_status,
  'Herausforderer spielt nicht: verfällt');
select is((select count(*)::int from public.notifications where duel_id = :'d3'), 0,
  'Ida bekommt nichts (wusste nie davon)');

-- Ruhezeit greift beim Einreihen
select ok((select bool_and(not_before >= created_at) from public.notifications), 'not_before nie vor created_at');

select * from finish();
rollback;
