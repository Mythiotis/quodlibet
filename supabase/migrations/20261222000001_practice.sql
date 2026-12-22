-- Übungsmodus („Play to learn“): Fragen ohne Gegner, zählt für nichts
-- (kein Elo, keine Statistik, beeinflusst nicht die Fragenauswahl in Duellen).
-- Vorerst nur für Admins (zum Durchsehen/Debuggen der Fragen). Ablauf wie im
-- echten Spiel: Frage kommt OHNE Lösung, die Lösung erst nach der Antwort.

create table public.practice_answers (
  id           bigint generated always as identity primary key,
  user_id      uuid not null references public.profiles(id) on delete cascade,
  question_id  bigint not null references public.questions(id) on delete cascade,
  answer_order smallint[] not null,
  served_at    timestamptz not null default now(),
  answered_at  timestamptz,
  choice       smallint check (choice between 0 and 3),
  is_correct   boolean
);
create index practice_answers_user_idx on public.practice_answers (user_id, question_id);

-- RLS an, keine Policy: Zugriff nur über die RPCs unten (die Tabelle verrät,
-- welche Antwort richtig war).
alter table public.practice_answers enable row level security;
grant all on public.practice_answers to service_role;

-- Nächste Übungsfrage. Offene (servierte, unbeantwortete) Frage zuerst, damit
-- Neuladen nicht neu würfelt; sonst bevorzugt noch nie geübte Fragen.
create function public.practice_next(p_category smallint default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._require_admin();
  p public.practice_answers;
  v_q bigint;
begin
  select pa.* into p from public.practice_answers pa
   join public.questions q on q.id = pa.question_id
   where pa.user_id = v_me and pa.answered_at is null
     and q.status = 'active'
     and (p_category is null or q.category_id = p_category)
   order by pa.served_at desc limit 1;

  if not found then
    select q.id into v_q from public.questions q
     where q.status = 'active'
       and (p_category is null or q.category_id = p_category)
     order by exists (select 1 from public.practice_answers x
                       where x.user_id = v_me and x.question_id = q.id and x.answered_at is not null),
              random()
     limit 1;
    if v_q is null then
      raise exception 'NO_QUESTIONS' using errcode = 'P0001';
    end if;
    insert into public.practice_answers (user_id, question_id, answer_order)
    values (v_me, v_q,
            (select array_agg(i::smallint order by random()) from generate_series(0, 3) i))
    returning * into p;
  end if;

  return (
    select jsonb_build_object(
      'practice_id', p.id,
      'question_id', q.id,
      'category', public._category_json(q.category_id),
      'difficulty', q.difficulty,
      'text', q.text,
      'answers', (select jsonb_agg(jsonb_build_object('index', o, 'text', q.answers[o + 1]) order by ord)
                    from unnest(p.answer_order) with ordinality as t(o, ord)),
      'time_limit_s', 60,
      'progress', (
        select jsonb_build_object(
          'done', count(distinct x.question_id) filter (where x.answered_at is not null),
          'correct', count(*) filter (where x.is_correct),
          'answered', count(*) filter (where x.answered_at is not null))
        from public.practice_answers x
        join public.questions qq on qq.id = x.question_id
        where x.user_id = v_me and (p_category is null or qq.category_id = p_category)),
      'total', (select count(*) from public.questions qq
                 where qq.status = 'active' and (p_category is null or qq.category_id = p_category)))
    from public.questions q where q.id = p.question_id);
end $$;

-- Antwort abgeben (NULL = Zeit abgelaufen / übersprungen). Liefert die Lösung.
create function public.practice_answer(p_id bigint, p_choice smallint)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._require_admin();
  p public.practice_answers;
  q public.questions;
begin
  if p_choice is not null and p_choice not between 0 and 3 then
    raise exception 'INVALID_CHOICE' using errcode = 'P0001';
  end if;
  select * into p from public.practice_answers where id = p_id and user_id = v_me for update;
  if not found then
    raise exception 'NOT_FOUND' using errcode = 'P0001';
  end if;
  if p.answered_at is not null then
    raise exception 'ALREADY_ANSWERED' using errcode = 'P0001';
  end if;
  select * into q from public.questions where id = p.question_id;

  update public.practice_answers
     set answered_at = now(), choice = p_choice,
         is_correct = coalesce(p_choice = q.correct_index, false)
   where id = p_id;

  return jsonb_build_object(
    'question_id', q.id,
    'is_correct', coalesce(p_choice = q.correct_index, false),
    'timed_out', p_choice is null,
    'chosen_index', p_choice,
    'correct_index', q.correct_index,
    'time_ms', least(60000, (extract(epoch from now() - p.served_at) * 1000)::int),
    'explanation', q.explanation,
    'source_url', q.source_url,
    'source_note', q.source_note);
end $$;

-- Übungsfortschritt zurücksetzen (alle Fragen gelten wieder als „neu“).
create function public.practice_reset()
returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := public._require_admin();
begin
  delete from public.practice_answers where user_id = v_me;
end $$;

revoke execute on function public.practice_next(smallint), public.practice_answer(bigint, smallint),
  public.practice_reset() from public, anon;
grant execute on function public.practice_next(smallint), public.practice_answer(bigint, smallint),
  public.practice_reset() to authenticated, service_role;

-- Melden geht auch nach dem Üben: so landen beim Durchsehen gefundene Fehler
-- direkt im normalen Meldungs-Workflow (Admin → Meldungen).
create or replace function public.report_question(p_question bigint, p_reason public.report_reason,
                                       p_suggested smallint default null, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me        uuid := public._uid();
  v_n         int;
  v_suspended boolean := false;
begin
  if not exists (select 1 from public.duel_answers
                  where user_id = v_me and question_id = p_question and answered_at is not null)
     and not exists (select 1 from public.practice_answers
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
