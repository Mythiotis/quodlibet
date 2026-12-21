// Fragen-Import: JSON oder CSV → Supabase.
//
//   npm run import -- content/fragen.json --dry-run     (nur prüfen)
//   npm run import -- content/fragen.csv                (importieren)
//
// Zugangsdaten aus .env.local im Projektordner (per .gitignore ausgeschlossen):
//   SUPABASE_URL=https://<ref>.supabase.co
//   SUPABASE_SECRET_KEY=sb_secret_…        (Dashboard → Project Settings → API Keys)
//
// Echte Fragen gehören in den Ordner content/ (ebenfalls gitignored) – nie ins Repo!
import { readFileSync } from "node:fs";
import { extname } from "node:path";
import { createClient } from "@supabase/supabase-js";
import { parseCsv, validateAll, type RawQuestion } from "./validate";

const args = process.argv.slice(2);
const file = args.find((a) => !a.startsWith("--"));
const dryRun = args.includes("--dry-run");

if (!file) {
  console.error("Aufruf: npm run import -- <datei.json|datei.csv> [--dry-run]");
  process.exit(2);
}

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_SECRET_KEY;
if (!url || !key) {
  console.error("SUPABASE_URL und SUPABASE_SECRET_KEY fehlen (.env.local).");
  process.exit(2);
}
if (key.startsWith("sb_publishable_")) {
  console.error("Das ist der publishable Key – für den Import wird der Secret Key gebraucht.");
  process.exit(2);
}

const db = createClient(url, key, { auth: { persistSession: false } });

function load(path: string): { rows: RawQuestion[]; lineOffset: number } {
  const content = readFileSync(path, "utf8");
  if (extname(path).toLowerCase() === ".csv") return { rows: parseCsv(content), lineOffset: 2 };
  const json = JSON.parse(content);
  const rows = Array.isArray(json) ? json : json.questions;
  if (!Array.isArray(rows)) throw new Error("JSON muss ein Array oder { questions: [...] } sein");
  return { rows, lineOffset: 1 };
}

async function main() {
  const { rows, lineOffset } = load(file!);
  const { data: cats, error: catErr } = await db.from("categories").select("id, slug");
  if (catErr) throw new Error(`Kategorien laden fehlgeschlagen: ${catErr.message}`);
  const slugToId = new Map(cats!.map((c) => [c.slug as string, c.id as number]));

  const rep = validateAll(rows, new Set(slugToId.keys()), lineOffset);
  const label = lineOffset === 2 ? "Zeile" : "Eintrag";

  console.log(`\n📄 ${file}: ${rows.length} Einträge`);
  for (const inv of rep.invalid) console.log(`  ✗ ${label} ${inv.line}: ${inv.errors.join("; ")}`);
  for (const d of rep.duplicatesInFile) console.log(`  ⧉ ${label} ${d.line}: Duplikat von ${label} ${d.firstLine}`);
  console.log(`  ✓ gültig: ${rep.valid.length} · ✗ fehlerhaft: ${rep.invalid.length} · ⧉ doppelt in Datei: ${rep.duplicatesInFile.length}`);

  if (dryRun) {
    console.log("\n(Testlauf – nichts importiert)");
    process.exit(rep.invalid.length ? 1 : 0);
  }
  if (rep.valid.length === 0) {
    console.log("\nNichts zu importieren.");
    process.exit(rep.invalid.length ? 1 : 0);
  }

  const payload = rep.valid.map(({ question: q }) => ({
    category_id: slugToId.get(q.category_slug)!,
    difficulty: q.difficulty,
    text: q.text,
    answers: q.answers,
    correct_index: q.correct_index,
    explanation: q.explanation,
    source_url: q.source_url,
    source_note: q.source_note,
  }));

  let inserted = 0;
  for (let i = 0; i < payload.length; i += 200) {
    const chunk = payload.slice(i, i + 200);
    // Duplikate gegenüber der DB (content_hash) werden still übersprungen
    const { data, error } = await db
      .from("questions")
      .upsert(chunk, { onConflict: "content_hash", ignoreDuplicates: true })
      .select("id");
    if (error) throw new Error(`Import fehlgeschlagen: ${error.message}`);
    inserted += data?.length ?? 0;
  }
  console.log(`\n✅ importiert: ${inserted} · bereits in der DB (übersprungen): ${payload.length - inserted}`);
  process.exit(rep.invalid.length ? 1 : 0);
}

main().catch((e) => {
  console.error(`\n❌ ${e instanceof Error ? e.message : e}`);
  process.exit(1);
});
