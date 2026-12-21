-- Quodlibet – Ausführungsrechte für Funktionen
--
-- Supabase erlaubt standardmäßig anon/authenticated das Ausführen ALLER Funktionen.
-- Wir entziehen alles und geben nur die öffentliche API frei. Interne Funktionen
-- (Präfix `_`, process_deadlines, invite_precheck) sind für Clients nicht aufrufbar.
--
-- WICHTIG: Neue Funktionen in späteren Migrationen hier ebenfalls explizit freigeben.

revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function
  public.touch_activity(),
  public.create_duel(uuid, uuid),
  public.decline_duel(uuid),
  public.next_question(uuid),
  public.choose_category(uuid, smallint),
  public.submit_answer(uuid, smallint, smallint, smallint),
  public.get_duel(uuid),
  public.list_my_duels(),
  public.leaderboard(),
  public.my_stats(),
  public.report_question(bigint, public.report_reason, smallint, text),
  -- Admin (prüfen intern is_admin)
  public.admin_create_invite(text, int),
  public.admin_list_invites(),
  public.admin_delete_invite(text),
  public.admin_list_users(),
  public.admin_list_reports(boolean),
  public.admin_resolve_reports(bigint, text),
  public.admin_set_question_status(bigint, public.question_status),
  public.admin_update_question(bigint, text, text[], smallint, text, text, text, smallint, smallint),
  public.admin_list_questions(text, smallint, public.question_status, int, int),
  public.admin_question_stats()
to authenticated;

-- service_role (Edge Functions, Import-Skript)
grant execute on all functions in schema public to service_role;
