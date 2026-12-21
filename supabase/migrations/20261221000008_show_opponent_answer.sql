-- Quodlibet – Gegnerantwort sofort zeigen (Feedback 2026-12-21)
--
-- Bisher waren Gegnerantworten erst sichtbar, wenn beide die ganze Runde gespielt hatten.
-- Neu: Sobald ich eine Frage beantwortet habe, sehe ich die Antwort des Gegners auf
-- GENAU DIESE Frage (falls er sie schon gespielt hat). Spätere Fragen bleiben verborgen.
-- Der sichtbare Punktestand zählt weiterhin nur ganz gespielte Runden.

create or replace function public.submit_answer(p_duel uuid, p_round smallint, p_q smallint, p_choice smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := public._uid();
  d       public.duels;
  a       public.duel_answers;
  op      public.duel_answers;
  q       public.questions;
  v_next  text;
begin
  if p_choice is not null and p_choice not between 0 and 3 then raise exception 'INVALID_CHOICE'; end if;

  select * into d from public.duels where id = p_duel for update;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  if d.status <> 'active' or d.current_turn is distinct from v_me then raise exception 'NOT_YOUR_TURN'; end if;

  select * into a from public.duel_answers
   where duel_id = p_duel and round_no = p_round and q_no = p_q and user_id = v_me;
  if not found then raise exception 'QUESTION_NOT_SERVED'; end if;
  if a.answered_at is not null then raise exception 'ALREADY_ANSWERED'; end if;

  a := public._record_answer(a, p_choice);
  v_next := public._advance(p_duel);

  select * into q from public.questions where id = a.question_id;
  -- Hat der Gegner diese Frage schon beantwortet? Dann direkt mit anzeigen.
  select * into op from public.duel_answers
   where duel_id = p_duel and round_no = p_round and q_no = p_q
     and user_id = case when d.player_a = v_me then d.player_b else d.player_a end
     and answered_at is not null;
  return jsonb_build_object(
    'opp', case when op.answered_at is not null then jsonb_build_object(
             'choice', op.choice, 'correct', op.is_correct, 'time_ms', op.time_ms,
             'name', (select display_name from public.profiles where id = op.user_id)) end,
    'question_id', q.id,
    'is_correct', a.is_correct,
    'timed_out', a.choice is null,
    'chosen_index', a.choice,
    'correct_index', q.correct_index,
    'time_ms', a.time_ms,
    'explanation', q.explanation,
    'source_url', q.source_url,
    'source_note', q.source_note,
    'next', v_next);
end $$;

create or replace function public.get_duel(p_duel uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := public._uid();
  d     public.duels;
  v_opp uuid;
begin
  select * into d from public.duels where id = p_duel;
  if not found or v_me not in (d.player_a, d.player_b) then raise exception 'DUEL_NOT_FOUND'; end if;
  v_opp := case when d.player_a = v_me then d.player_b else d.player_a end;

  return jsonb_build_object(
    'id', d.id,
    'status', d.status,
    'my_turn', d.status = 'active' and d.current_turn = v_me,
    'i_am_challenger', d.player_a = v_me,
    'me', public._profile_json(v_me),
    'opponent', public._profile_json(v_opp),
    'created_at', d.created_at,
    'turn_started_at', d.turn_started_at,
    'turn_deadline', case when d.status = 'active' then d.turn_started_at + interval '72 hours' end,
    'finished_at', d.finished_at,
    'finish_reason', d.finish_reason,
    'result', case when d.status <> 'finished' then null
                   when d.winner = v_me then 'won' when d.winner is null then 'draw' else 'lost' end,
    'elo_delta', case when d.player_a = v_me then d.elo_delta_a else d.elo_delta_b end,
    'rematch_of', d.rematch_of,
    'score', public._visible_scores(p_duel, v_me),
    'rounds', coalesce((
      select jsonb_agg(jsonb_build_object(
        'round_no', r.round_no,
        'chooser_is_me', r.chooser_id = v_me,
        'category', case when r.category_id is not null then public._category_json(r.category_id) end,
        'me_done', public._answered_count(p_duel, r.round_no, v_me) = 3,
        'opp_done', public._answered_count(p_duel, r.round_no, v_opp) = 3,
        'questions', coalesce((
          select jsonb_agg(jsonb_build_object(
            'q_no', my.q_no,
            'question_id', q.id,
            'text', q.text,
            'answers', to_jsonb(q.answers),
            'correct_index', q.correct_index,
            'explanation', q.explanation,
            'source_url', q.source_url,
            'source_note', q.source_note,
            'my_choice', my.choice,
            'my_correct', my.is_correct,
            'my_time_ms', my.time_ms,
            -- Gegnerantwort sichtbar, sobald ICH diese Frage beantwortet habe
            -- (my.answered_at ist hier immer gesetzt) und der Gegner sie auch beantwortet hat
            'opp', case when op.answered_at is not null
                        then jsonb_build_object('choice', op.choice, 'correct', op.is_correct, 'time_ms', op.time_ms)
                   end
          ) order by my.q_no)
          from public.duel_answers my
          join public.questions q on q.id = my.question_id
          left join public.duel_answers op
                 on op.duel_id = my.duel_id and op.round_no = my.round_no
                and op.q_no = my.q_no and op.user_id = v_opp
          where my.duel_id = p_duel and my.round_no = r.round_no
            and my.user_id = v_me and my.answered_at is not null), '[]'::jsonb)
      ) order by r.round_no)
      from public.duel_rounds r where r.duel_id = p_duel), '[]'::jsonb));
end $$;
