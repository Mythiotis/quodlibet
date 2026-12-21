-- NUR LOKAL / CI: Hilfsfunktionen für pgTAP-Tests (Schema `tests`).
create schema if not exists tests;
grant usage on schema tests to anon, authenticated;

-- Legt Einladung + Auth-Nutzer an; der Registrierungs-Trigger erzeugt das Profil.
create or replace function tests.create_user(p_username text, p_display text default null)
returns uuid language plpgsql as $$
declare
  v_id   uuid := gen_random_uuid();
  v_code text := upper(substr(md5(random()::text), 1, 10));
begin
  insert into public.invites (code) values (v_code);
  -- Token-Spalten als '' statt NULL, sonst scheitert ein echter Login über GoTrue
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated',
          p_username || '@users.quodlibet.invalid',
          extensions.crypt('test1234', extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}',
          jsonb_build_object('username', p_username, 'display_name', coalesce(p_display, p_username),
                             'invite_code', v_code),
          now(), now(), '', '', '', '');
  return v_id;
end $$;

create or replace function tests.login_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create or replace function tests.login_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  execute 'set local role anon';
end $$;

create or replace function tests.logout() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Spielt alles, was p_user gerade spielen kann (inkl. Kategoriewahl = erste angebotene).
-- p_pattern: Zeichenfolge aus 't' (richtig) / 'f' (falsch), zyklisch verwendet.
-- Rückgabe: Anzahl beantworteter Fragen.
create or replace function tests.play_turn(p_duel uuid, p_user uuid, p_pattern text default 't')
returns int language plpgsql as $$
declare
  v       jsonb;
  v_i     int := 0;
  v_corr  smallint;
  v_ch    text;
begin
  loop
    perform tests.login_as(p_user);
    v := public.next_question(p_duel);
    if v ->> 'state' = 'choose_category' then
      v := public.choose_category(p_duel, (v -> 'categories' -> 0 ->> 'id')::smallint);
    end if;
    perform tests.logout();
    if v ->> 'state' <> 'question' then
      return v_i;
    end if;
    select correct_index into v_corr from public.questions where id = (v ->> 'question_id')::bigint;
    v_ch := substr(p_pattern, (v_i % length(p_pattern)) + 1, 1);
    perform tests.login_as(p_user);
    perform public.submit_answer(p_duel, (v ->> 'round_no')::smallint, (v ->> 'q_no')::smallint,
                                 case when v_ch = 't' then v_corr else ((v_corr + 1) % 4)::smallint end);
    perform tests.logout();
    v_i := v_i + 1;
  end loop;
end $$;

-- Kompletten Duellablauf bis kurz vor Schluss / bis Ende spielen.
create or replace function tests.play_full_duel(p_duel uuid, p_a uuid, p_b uuid,
                                                p_pattern_a text default 't', p_pattern_b text default 't')
returns void language plpgsql as $$
declare v_turn uuid; v_guard int := 0;
begin
  loop
    select current_turn into v_turn from public.duels where id = p_duel and status = 'active';
    exit when v_turn is null;
    perform tests.play_turn(p_duel, v_turn, case when v_turn = p_a then p_pattern_a else p_pattern_b end);
    v_guard := v_guard + 1;
    if v_guard > 20 then raise exception 'play_full_duel: Endlosschleife'; end if;
  end loop;
end $$;

grant execute on all functions in schema tests to anon, authenticated;
