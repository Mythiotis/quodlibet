-- Quodlibet – Admin-Funktionen (nur für profiles.is_admin = true) und Registrierungs-Vorprüfung

-- Einladungscode: 10 Zeichen ohne verwechselbare Zeichen (kein 0/O, 1/I/L)
create function public._new_invite_code() returns text
language sql volatile set search_path = '' as $$
  select string_agg(substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', (get_byte(b, i) % 31) + 1, 1), '' order by i)
    from (select extensions.gen_random_bytes(10) as b) s, generate_series(0, 9) i
$$;

create function public.admin_create_invite(p_note text default null, p_days int default 14) returns text
language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  perform public._require_admin();
  if p_days not between 1 and 90 then raise exception 'INVALID_DAYS'; end if;
  loop
    v_code := public._new_invite_code();
    exit when not exists (select 1 from public.invites where code = v_code);
  end loop;
  insert into public.invites (code, note, expires_at)
  values (v_code, nullif(btrim(p_note), ''), now() + make_interval(days => p_days));
  return v_code;
end $$;

create function public.admin_list_invites() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'code', i.code, 'note', i.note, 'created_at', i.created_at, 'expires_at', i.expires_at,
             'used_at', i.used_at, 'used_by', case when i.used_by is not null then public._profile_json(i.used_by) end)
           order by i.created_at desc)
      from public.invites i), '[]'::jsonb);
end $$;

create function public.admin_delete_invite(p_code text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_admin();
  delete from public.invites where code = upper(p_code) and used_at is null;
end $$;

create function public.admin_list_users() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return coalesce((
    select jsonb_agg(public._profile_json(p.id) || jsonb_build_object(
             'is_admin', p.is_admin, 'created_at', p.created_at, 'last_active_at', p.last_active_at,
             'games', (select count(*) from public.duels d
                        where d.status = 'finished' and p.id in (d.player_a, d.player_b)))
           order by p.display_name)
      from public.profiles p), '[]'::jsonb);
end $$;

create function public._question_admin_json(p_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', q.id, 'category', public._category_json(q.category_id), 'difficulty', q.difficulty,
    'text', q.text, 'answers', to_jsonb(q.answers), 'correct_index', q.correct_index,
    'explanation', q.explanation, 'source_url', q.source_url, 'source_note', q.source_note,
    'status', q.status, 'created_at', q.created_at, 'updated_at', q.updated_at,
    'times_answered', (select count(*) from public.duel_answers a where a.question_id = q.id and a.answered_at is not null),
    'times_correct', (select count(*) from public.duel_answers a where a.question_id = q.id and a.is_correct))
  from public.questions q where q.id = p_id
$$;

-- Gemeldete Fragen, gruppiert. Standard: nur offene Meldungen.
create function public.admin_list_reports(p_include_resolved boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return coalesce((
    select jsonb_agg(public._question_admin_json(g.question_id) || jsonb_build_object(
             'open_reports', g.open_reports,
             'reports', (select jsonb_agg(jsonb_build_object(
                                 'id', r.id, 'reason', r.reason, 'suggested_index', r.suggested_index,
                                 'comment', r.comment, 'created_at', r.created_at,
                                 'resolved_at', r.resolved_at, 'resolution', r.resolution,
                                 'reporter', public._profile_json(r.reporter_id))
                               order by r.created_at)
                           from public.question_reports r
                          where r.question_id = g.question_id
                            and (p_include_resolved or r.resolved_at is null)))
           order by g.open_reports desc, g.last_report desc)
      from (select question_id,
                   count(*) filter (where resolved_at is null) as open_reports,
                   max(created_at) as last_report
              from public.question_reports
             group by question_id
            having p_include_resolved or count(*) filter (where resolved_at is null) > 0) g), '[]'::jsonb);
end $$;

create function public.admin_resolve_reports(p_question bigint, p_resolution text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_admin();
  update public.question_reports
     set resolved_at = now(), resolution = left(nullif(btrim(p_resolution), ''), 200)
   where question_id = p_question and resolved_at is null;
end $$;

create function public.admin_set_question_status(p_question bigint, p_status public.question_status)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_admin();
  update public.questions set status = p_status, updated_at = now() where id = p_question;
  if not found then raise exception 'QUESTION_NOT_FOUND'; end if;
end $$;

-- Frage korrigieren. Hinweis: bereits gespielte Duelle werden NICHT neu bewertet.
create function public.admin_update_question(
  p_question bigint, p_text text, p_answers text[], p_correct_index smallint,
  p_explanation text, p_source_url text, p_source_note text,
  p_difficulty smallint, p_category smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_admin();
  update public.questions
     set text = btrim(p_text), answers = p_answers, correct_index = p_correct_index,
         explanation = nullif(btrim(p_explanation), ''), source_url = nullif(btrim(p_source_url), ''),
         source_note = nullif(btrim(p_source_note), ''), difficulty = p_difficulty,
         category_id = p_category, updated_at = now()
   where id = p_question;
  if not found then raise exception 'QUESTION_NOT_FOUND'; end if;
  return public._question_admin_json(p_question);
end $$;

create function public.admin_list_questions(p_search text default null, p_category smallint default null,
                                            p_status public.question_status default null,
                                            p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return coalesce((
    select jsonb_agg(public._question_admin_json(q.id) order by q.id desc)
      from (select id from public.questions
             where (p_category is null or category_id = p_category)
               and (p_status is null or status = p_status)
               and (p_search is null or text ilike '%' || p_search || '%'
                    or array_to_string(answers, ' ') ilike '%' || p_search || '%')
             order by id desc
             limit least(greatest(p_limit, 1), 200) offset greatest(p_offset, 0)) q), '[]'::jsonb);
end $$;

-- Fragenbestand pro Kategorie und Schwierigkeit (für Content-Planung)
create function public.admin_question_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'category', public._category_json(c.id),
             'active', (select count(*) from public.questions q where q.category_id = c.id and q.status = 'active'),
             'active_by_difficulty', (select jsonb_object_agg(dd, (select count(*) from public.questions q
                                         where q.category_id = c.id and q.status = 'active' and q.difficulty = dd))
                                        from generate_series(1, 3) dd),
             'suspended', (select count(*) from public.questions q where q.category_id = c.id and q.status = 'suspended'))
           order by c.id)
      from public.categories c), '[]'::jsonb);
end $$;

-- Vorprüfung für die Edge Function `redeem-invite` (nur service_role):
-- liefert verständliche Fehler, bevor der Auth-Nutzer angelegt wird.
-- Die harte Prüfung macht zusätzlich der Trigger _handle_new_user.
create function public.invite_precheck(p_code text, p_username text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v_inv public.invites;
begin
  select * into v_inv from public.invites where code = upper(btrim(p_code));
  if not found then return 'INVITE_INVALID'; end if;
  if v_inv.used_at is not null then return 'INVITE_USED'; end if;
  if v_inv.expires_at < now() then return 'INVITE_EXPIRED'; end if;
  if lower(btrim(p_username)) !~ '^[a-z0-9_]{3,20}$' then return 'USERNAME_INVALID'; end if;
  if exists (select 1 from public.profiles where username = lower(btrim(p_username))) then
    return 'USERNAME_TAKEN';
  end if;
  return 'OK';
end $$;
