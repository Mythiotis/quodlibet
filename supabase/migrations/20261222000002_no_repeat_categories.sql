-- Im selben Duell wird eine schon gespielte Kategorie nicht erneut angeboten.
-- Notlösung: Gibt es (z. B. wegen zu weniger Fragen) keine 3 anderen Kategorien,
-- werden gespielte Kategorien wieder zugelassen statt das Duell abzubrechen.

drop function public._pick_categories(uuid, uuid);

create function public._pick_categories(p_a uuid, p_b uuid, p_exclude smallint[] default '{}')
returns smallint[]
language sql volatile security definer set search_path = '' as $$
  with stats as (
    select q.category_id,
           count(*) filter (where not exists (
             select 1 from public.duel_answers da
              where da.question_id = q.id and da.user_id in (p_a, p_b))) as unseen
      from public.questions q
      join public.categories c on c.id = q.category_id and c.active
     where q.status = 'active'
     group by q.category_id
    having count(*) >= 3
  )
  select coalesce(array_agg(category_id), '{}')
    from (select category_id from stats
           order by (category_id = any (coalesce(p_exclude, '{}'))) asc,  -- nicht gespielte zuerst
                    (unseen >= 3) desc,                                    -- dann mit neuen Fragen
                    random()
           limit 3) s
$$;

create or replace function public._create_round(p_duel uuid, p_round smallint, p_chooser uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  d public.duels;
  v_played smallint[];
  v_offered smallint[];
begin
  select * into d from public.duels where id = p_duel;
  select coalesce(array_agg(category_id), '{}') into v_played
    from public.duel_rounds where duel_id = p_duel and category_id is not null;
  v_offered := public._pick_categories(d.player_a, d.player_b, v_played);
  if cardinality(v_offered) = 0 then
    raise exception 'NOT_ENOUGH_QUESTIONS';
  end if;
  insert into public.duel_rounds (duel_id, round_no, chooser_id, offered_category_ids)
  values (p_duel, p_round, p_chooser, v_offered);
end $$;

revoke execute on function public._pick_categories(uuid, uuid, smallint[]) from public, anon, authenticated;
grant execute on function public._pick_categories(uuid, uuid, smallint[]) to service_role;
