-- Kategorien: im selben Duell keine Wiederholung, mit Notlösung bei Fragenmangel
begin;
select no_plan();

select tests.create_user('wanda') as a \gset
select tests.create_user('xaver') as b \gset

select tests.login_as(:'a'::uuid);
select public.create_duel(:'b'::uuid) as duel \gset
select tests.logout();
select tests.play_full_duel(:'duel'::uuid, :'a'::uuid, :'b'::uuid);

select is((select status::text from public.duels where id = :'duel'::uuid), 'finished', 'Duell zu Ende gespielt');
select is((select count(distinct category_id)::int from public.duel_rounds where duel_id = :'duel'::uuid), 6,
  '6 Runden, 6 verschiedene Kategorien');
select ok((select bool_and(not (r.category_id = any (
             select category_id from public.duel_rounds p
              where p.duel_id = r.duel_id and p.round_no < r.round_no and p.category_id is not null)))
             and bool_and(not exists (
               select 1 from public.duel_rounds p
                where p.duel_id = r.duel_id and p.round_no < r.round_no
                  and p.category_id = any (r.offered_category_ids)))
             from public.duel_rounds r where r.duel_id = :'duel'::uuid),
  'gespielte Kategorien werden später nicht mehr angeboten');

-- Notlösung: alles bis auf eine Kategorie ausgeschlossen → trotzdem 3 Angebote
select is(cardinality(public._pick_categories(:'a'::uuid, :'b'::uuid,
            (select array_agg(id) from public.categories where id <> 1))), 3,
  'zu wenige freie Kategorien: gespielte werden wieder zugelassen');
select ok(1::smallint = any (public._pick_categories(:'a'::uuid, :'b'::uuid,
            (select array_agg(id) from public.categories where id <> 1))),
  'die freie Kategorie ist dabei');

select tests.login_as(:'a'::uuid);
select throws_ok($$select public._pick_categories(gen_random_uuid(), gen_random_uuid(), '{}')$$,
  '42501', null, 'interne Funktion für Clients gesperrt');
select tests.logout();

select * from finish();
rollback;
