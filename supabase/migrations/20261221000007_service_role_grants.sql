-- Quodlibet – Rechte für service_role explizit vergeben
--
-- Das Produktivprojekt wurde mit „Grant API access to new tables automatically: aus“
-- angelegt. Dann bekommen auch serverseitige Rollen keine Standardrechte mehr.
-- service_role (Edge Functions, Import-Skript; Key nur in Supabase-Secrets bzw. .env.local)
-- braucht vollen Tabellenzugriff. anon/authenticated bleiben unverändert eingeschränkt.
grant usage on schema public to service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;
alter default privileges for role postgres in schema public grant all on tables to service_role;
alter default privileges for role postgres in schema public grant all on sequences to service_role;
alter default privileges for role postgres in schema public grant execute on functions to service_role;
