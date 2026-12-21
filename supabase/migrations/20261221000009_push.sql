-- Quodlibet – Web Push: Versand der Outbox `notifications` über die Edge Function `push-dispatch`
--
-- Ablauf:
--   1. Spiel-RPCs reihen Nachrichten über _enqueue ein (Ruhezeit 22–8 Uhr → not_before).
--   2. kick_push_dispatch() ruft per pg_net die Edge Function auf – sofort nach dem Einreihen
--      (pg_net sendet erst nach COMMIT) und zusätzlich jede Minute per pg_cron (für
--      Nachrichten aus der Ruhezeit und Wiederholungen).
--   3. Die Edge Function holt sich mit push_claim_batch() fällige Nachrichten und sendet sie.
--
-- Geheimnisse liegen NICHT in dieser Datei, sondern in Supabase Vault:
--   quodlibet_functions_url  – z. B. https://<ref>.supabase.co/functions/v1
--   quodlibet_push_secret    – zufälliger Wert, identisch mit dem Edge-Function-Secret PUSH_DISPATCH_SECRET
-- Fehlen sie (z. B. lokal in Tests), passiert einfach nichts.

create extension if not exists pg_net;

-- Fällige Nachrichten atomar „beanspruchen“: Versuch zählen und für 5 Minuten zurückstellen.
-- Gelingt der Versand, setzt die Edge Function sent_at; sonst kommt die Nachricht später erneut.
create function public.push_claim_batch(p_limit int default 100)
returns table (id bigint, user_id uuid, kind text, duel_id uuid, payload jsonb, attempts smallint)
language sql security definer set search_path = '' as $$
  update public.notifications n
     set attempts = n.attempts + 1,
         not_before = now() + interval '5 minutes'
   where n.id in (select x.id from public.notifications x
                   where x.sent_at is null and x.not_before <= now() and x.attempts < 5
                   order by x.not_before
                   limit greatest(1, least(p_limit, 500))
                   for update skip locked)
  returning n.id, n.user_id, n.kind, n.duel_id, n.payload, n.attempts
$$;

create function public.kick_push_dispatch() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_url    text;
  v_secret text;
begin
  -- Aufräumen: nach 5 Fehlversuchen aufgeben, Erledigtes nach 30 Tagen löschen
  update public.notifications
     set sent_at = now(), last_error = coalesce(last_error, '') || ' | aufgegeben'
   where sent_at is null and attempts >= 5;
  delete from public.notifications where sent_at < now() - interval '30 days';

  if not exists (select 1 from public.notifications where sent_at is null and not_before <= now()) then
    return;
  end if;

  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'quodlibet_functions_url';
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'quodlibet_push_secret';
  if v_url is null or v_secret is null then
    return;
  end if;

  perform net.http_post(
    url := v_url || '/push-dispatch',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-secret', v_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000);
end $$;

-- _enqueue: wie bisher, plus sofortiger Versandanstoß, wenn keine Ruhezeit gilt
create or replace function public._enqueue(p_user uuid, p_kind text, p_duel uuid, p_payload jsonb default '{}')
returns void language plpgsql security definer set search_path = '' as $$
declare v_at timestamptz := public._next_send_time(now());
begin
  if p_user is null then return; end if;
  if p_kind in ('new_challenge', 'your_turn', 'reminder') then
    delete from public.notifications
     where user_id = p_user and duel_id = p_duel and sent_at is null
       and kind in ('new_challenge', 'your_turn', 'reminder');
  end if;
  insert into public.notifications (user_id, kind, duel_id, payload, not_before)
  values (p_user, p_kind, p_duel, coalesce(p_payload, '{}'), v_at);
  if v_at <= now() then
    perform public.kick_push_dispatch();
  end if;
end $$;

-- Push-Abo dieses Geräts registrieren. Ein Endpoint gehört genau einem Gerät; meldet sich
-- auf dem Gerät jemand anderes an, geht das Abo auf den neuen Nutzer über.
create function public.register_push_subscription(p_endpoint text, p_p256dh text, p_auth text,
                                                  p_user_agent text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := public._uid();
begin
  if p_endpoint !~ '^https://' or length(p_endpoint) > 1000 then raise exception 'INVALID_ENDPOINT'; end if;
  if coalesce(length(p_p256dh), 0) not between 40 and 200 or coalesce(length(p_auth), 0) not between 10 and 100 then
    raise exception 'INVALID_KEYS';
  end if;
  delete from public.push_subscriptions where endpoint = p_endpoint;
  insert into public.push_subscriptions (user_id, endpoint, p256dh, auth, user_agent)
  values (v_me, p_endpoint, p_p256dh, p_auth, left(p_user_agent, 300));
end $$;

create function public.unregister_push_subscription(p_endpoint text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = public._uid();
end $$;

-- Rechte: Client darf nur (de)registrieren; Versand-Funktionen nur Server
revoke execute on function public.push_claim_batch(int), public.kick_push_dispatch(),
  public.register_push_subscription(text, text, text, text), public.unregister_push_subscription(text)
  from public, anon, authenticated;
grant execute on function public.register_push_subscription(text, text, text, text),
  public.unregister_push_subscription(text) to authenticated;
grant execute on function public.push_claim_batch(int), public.kick_push_dispatch() to service_role;

-- Jede Minute: Nachrichten aus der Ruhezeit und Wiederholungen versenden
select cron.schedule('quodlibet-push', '* * * * *', $$select public.kick_push_dispatch()$$);
