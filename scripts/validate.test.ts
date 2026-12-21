import { describe, expect, it } from "vitest";
import { normalizeForDuplicate, parseCsv, validateAll, validateQuestion } from "./validate";

const CATS = new Set(["geschichte", "kirche-theologie"]);
const good = {
  question: "In welchem Jahr wurde das Konzil von Trient eröffnet?",
  answers: ["1517", "1545", "1563", "1648"],
  correct_index: 1,
  category: "kirche-theologie",
  difficulty: 2,
  explanation: "Das Konzil tagte mit Unterbrechungen von 1545 bis 1563.",
  source_url: "https://de.wikipedia.org/wiki/Konzil_von_Trient",
};

describe("validateQuestion", () => {
  it("akzeptiert eine gültige Frage", () => {
    const r = validateQuestion(good, CATS);
    expect(r.ok).toBe(true);
  });

  it("verlangt genau 4 Antworten", () => {
    const r = validateQuestion({ ...good, answers: ["a", "b", "c"] }, CATS);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors.join()).toMatch(/Genau 4 Antworten/);
  });

  it("lehnt doppelte Antworten ab (Groß/Klein egal)", () => {
    const r = validateQuestion({ ...good, answers: ["Rom", "rom", "Paris", "Wien"] }, CATS);
    expect(r.ok).toBe(false);
  });

  it("lehnt leere Antworten ab", () => {
    expect(validateQuestion({ ...good, answers: ["a", "", "c", "d"] }, CATS).ok).toBe(false);
  });

  it("verlangt genau eine richtige Antwort (0–3 oder A–D)", () => {
    expect(validateQuestion({ ...good, correct_index: 4 }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, correct_index: "1,2" }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, correct_index: undefined }, CATS).ok).toBe(false);
    const r = validateQuestion({ ...good, correct_index: undefined, correct: "c" }, CATS);
    expect(r.ok && r.question.correct_index).toBe(2);
  });

  it("prüft Längen", () => {
    expect(validateQuestion({ ...good, question: "Kurz?" }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, question: "x".repeat(301) }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, answers: ["x".repeat(121), "b", "c", "d"] }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, explanation: "x".repeat(601) }, CATS).ok).toBe(false);
  });

  it("prüft Kategorie, Schwierigkeit und URL", () => {
    expect(validateQuestion({ ...good, category: "sport" }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, difficulty: 4 }, CATS).ok).toBe(false);
    expect(validateQuestion({ ...good, source_url: "wikipedia.org" }, CATS).ok).toBe(false);
  });

  it("Erklärung und Quelle sind optional", () => {
    const r = validateQuestion({ ...good, explanation: "", source_url: "" }, CATS);
    expect(r.ok && r.question.explanation).toBe(null);
  });
});

describe("Duplikate", () => {
  it("normalisiert wie die DB (Groß/Klein, Leerraum, Satzzeichen)", () => {
    expect(normalizeForDuplicate("Wer schrieb den  'Faust'?")).toBe(normalizeForDuplicate("wer schrieb den Faust"));
  });

  it("erkennt Duplikate innerhalb einer Datei", () => {
    const rep = validateAll([good, { ...good, question: good.question.toUpperCase() }, { ...good, answers: ["a"] }], CATS);
    expect(rep.valid).toHaveLength(1);
    expect(rep.duplicatesInFile).toEqual([{ line: 2, firstLine: 1 }]);
    expect(rep.invalid).toHaveLength(1);
  });
});

describe("parseCsv", () => {
  it("liest Komma-CSV mit Anführungszeichen und Zeilenumbruch im Feld", () => {
    const csv = 'question,a1,a2,a3,a4,correct_index,category,difficulty,explanation\n' +
      '"Wer schrieb ""Faust""?",Goethe,Schiller,Lessing,Kleist,0,geschichte,1,"Zeile 1\nZeile 2"\n';
    const rows = parseCsv(csv);
    expect(rows).toHaveLength(1);
    expect(rows[0].question).toBe('Wer schrieb "Faust"?');
    expect(rows[0].explanation).toBe("Zeile 1\nZeile 2");
    expect(validateQuestion(rows[0], CATS).ok).toBe(true);
  });

  it("erkennt Semikolon als Trennzeichen (Excel deutsch) und BOM", () => {
    const csv = "\uFEFFquestion;a1;a2;a3;a4;correct;category;difficulty\r\n" +
      "Hauptstadt von Australien?;Sydney;Canberra;Melbourne;Perth;B;geschichte;1\r\n";
    const rows = parseCsv(csv);
    const r = validateQuestion(rows[0], CATS);
    expect(r.ok && r.question.correct_index).toBe(1);
  });
});
