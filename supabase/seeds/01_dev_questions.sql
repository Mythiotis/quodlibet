-- NUR LOKAL / CI: Dummy-Fragen zum Entwickeln und Testen.
-- Wird nie in Produktion eingespielt (Seeds laufen nur bei `supabase db reset`).
-- Echte Fragen liegen ausschließlich in Supabase (Import aus dem gitignorten content/).
--
-- Pro Kategorie 9 Fragen (je 3 pro Schwierigkeit). Richtige Antwort wechselt zyklisch.
insert into public.questions (category_id, difficulty, text, answers, correct_index, explanation, source_url)
select c.id,
       d,
       format('Testfrage %s-%s (Stufe %s): Welche Antwort ist richtig?', c.slug, n, d),
       array[format('Antwort %s-1', n), format('Antwort %s-2', n), format('Antwort %s-3', n), format('Antwort %s-4', n)],
       ((c.id + n) % 4)::smallint,
       'Dies ist eine Dummy-Erklärung für lokale Tests.',
       'https://example.org/quelle'
  from public.categories c
 cross join generate_series(1, 3) d
 cross join generate_series(1, 3) k
 cross join lateral (select (d - 1) * 3 + k as n) nn;
