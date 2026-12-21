// Validierung von Fragen für den Import. Reine Funktionen, keine DB – gut testbar.

export type RawQuestion = Record<string, unknown>;

export type Question = {
  category_slug: string;
  difficulty: 1 | 2 | 3;
  text: string;
  answers: [string, string, string, string];
  correct_index: 0 | 1 | 2 | 3;
  explanation: string | null;
  source_url: string | null;
  source_note: string | null;
};

export type ValidationResult =
  | { ok: true; question: Question; hash: string }
  | { ok: false; errors: string[] };

export const LIMITS = { textMin: 10, textMax: 300, answerMax: 120, explanationMax: 600, sourceNoteMax: 200 };

/** Normalisierung wie in der DB-Spalte content_hash (ohne md5): klein, ohne Leerraum/Satzzeichen. */
export function normalizeForDuplicate(text: string): string {
  return text.toLowerCase().replace(/[\s\p{P}\p{S}]+/gu, "");
}

const str = (v: unknown): string => (v === undefined || v === null ? "" : String(v)).trim();

function parseCorrect(v: unknown): number | null {
  const s = str(v).toUpperCase();
  if (/^[0-3]$/.test(s)) return Number(s);
  if (/^[A-D]$/.test(s)) return s.charCodeAt(0) - 65;
  return null;
}

/** Akzeptiert `answers: [...]` oder `a1..a4` (CSV). Korrekt: `correct_index` (0–3) oder `correct` (A–D). */
export function validateQuestion(raw: RawQuestion, categorySlugs: Set<string>): ValidationResult {
  const errors: string[] = [];

  const text = str(raw.question ?? raw.text);
  if (text.length < LIMITS.textMin) errors.push(`Frage zu kurz (min. ${LIMITS.textMin} Zeichen)`);
  if (text.length > LIMITS.textMax) errors.push(`Frage zu lang (${text.length} > ${LIMITS.textMax})`);

  const answersRaw = Array.isArray(raw.answers) ? raw.answers : [raw.a1, raw.a2, raw.a3, raw.a4];
  const answers = answersRaw.map(str);
  if (answers.length !== 4) errors.push(`Genau 4 Antworten nötig (gefunden: ${answers.length})`);
  answers.forEach((a, i) => {
    if (!a) errors.push(`Antwort ${i + 1} ist leer`);
    if (a.length > LIMITS.answerMax) errors.push(`Antwort ${i + 1} zu lang (${a.length} > ${LIMITS.answerMax})`);
  });
  const distinct = new Set(answers.filter(Boolean).map((a) => a.toLowerCase()));
  if (answers.length === 4 && answers.every(Boolean) && distinct.size !== 4) {
    errors.push("Antworten sind nicht alle verschieden");
  }

  const correct = parseCorrect(raw.correct_index ?? raw.correct);
  if (correct === null) errors.push("Genau eine richtige Antwort angeben: correct_index 0–3 oder correct A–D");

  const slug = str(raw.category ?? raw.category_slug).toLowerCase();
  if (!categorySlugs.has(slug)) errors.push(`Unbekannte Kategorie „${slug}“`);

  const diff = Number(str(raw.difficulty));
  if (![1, 2, 3].includes(diff)) errors.push("difficulty muss 1, 2 oder 3 sein");

  const explanation = str(raw.explanation) || null;
  if (explanation && explanation.length > LIMITS.explanationMax) {
    errors.push(`Erklärung zu lang (${explanation.length} > ${LIMITS.explanationMax})`);
  }
  const sourceUrl = str(raw.source_url) || null;
  if (sourceUrl && !/^https?:\/\/\S+$/.test(sourceUrl)) errors.push("source_url muss mit http(s):// beginnen");
  const sourceNote = str(raw.source_note) || null;
  if (sourceNote && sourceNote.length > LIMITS.sourceNoteMax) errors.push("source_note zu lang");

  if (errors.length) return { ok: false, errors };
  return {
    ok: true,
    hash: normalizeForDuplicate(text),
    question: {
      category_slug: slug,
      difficulty: diff as 1 | 2 | 3,
      text,
      answers: answers as Question["answers"],
      correct_index: correct as Question["correct_index"],
      explanation,
      source_url: sourceUrl,
      source_note: sourceNote,
    },
  };
}

/** Minimaler CSV-Parser (RFC 4180: Anführungszeichen, "" als Escape, Zeilenumbrüche in Feldern).
 *  Trennzeichen wird automatisch erkannt (, oder ; – Excel mit deutscher Einstellung). */
export function parseCsv(input: string): RawQuestion[] {
  const src = input.replace(/^\uFEFF/, "");
  const firstLine = src.split(/\r?\n/, 1)[0] ?? "";
  const delim = (firstLine.match(/;/g)?.length ?? 0) > (firstLine.match(/,/g)?.length ?? 0) ? ";" : ",";

  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let inQuotes = false;
  for (let i = 0; i < src.length; i++) {
    const c = src[i];
    if (inQuotes) {
      if (c === '"' && src[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') inQuotes = false;
      else field += c;
    } else if (c === '"') inQuotes = true;
    else if (c === delim) { row.push(field); field = ""; }
    else if (c === "\n" || c === "\r") {
      if (c === "\r" && src[i + 1] === "\n") i++;
      row.push(field); field = "";
      if (row.some((f) => f.trim() !== "")) rows.push(row);
      row = [];
    } else field += c;
  }
  row.push(field);
  if (row.some((f) => f.trim() !== "")) rows.push(row);

  const [header, ...data] = rows;
  if (!header) return [];
  const keys = header.map((h) => h.trim().toLowerCase());
  return data.map((r) => Object.fromEntries(keys.map((k, i) => [k, r[i] ?? ""])));
}

export type FileReport = {
  valid: { line: number; question: Question; hash: string }[];
  invalid: { line: number; errors: string[] }[];
  duplicatesInFile: { line: number; firstLine: number }[];
};

/** Validiert alle Einträge einer Datei inkl. Duplikaterkennung innerhalb der Datei.
 *  `line` = 1-basierte Position (bei CSV: Datenzeile + 1 für den Kopf). */
export function validateAll(raws: RawQuestion[], categorySlugs: Set<string>, lineOffset = 1): FileReport {
  const report: FileReport = { valid: [], invalid: [], duplicatesInFile: [] };
  const seen = new Map<string, number>();
  raws.forEach((raw, idx) => {
    const line = idx + lineOffset;
    const r = validateQuestion(raw, categorySlugs);
    if (!r.ok) return report.invalid.push({ line, errors: r.errors });
    const first = seen.get(r.hash);
    if (first !== undefined) return report.duplicatesInFile.push({ line, firstLine: first });
    seen.set(r.hash, line);
    report.valid.push({ line, question: r.question, hash: r.hash });
  });
  return report;
}
