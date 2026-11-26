// TabyEval: lässt alle Testanfragen aus Evals/anfragen.json durch den Recherche-Agenten laufen (echtes Modell,
// echte Websuche) und fasst Kosten, Runden und Ergebnis zusammen. So siehst du, ob eine Änderung am Prompt etwas
// verbessert oder kaputtmacht: Der Lauf wird mit dem vorigen verglichen.
//
//   OPENROUTER_API_KEY=sk-or-... swift run TabyEval [Optionen]
//     --model <id>            Modell (Standard: Umgebungsvariable LUMI_EVAL_MODEL, sonst openai/gpt-4o-mini)
//     --only 1,3,8            nur diese Anfragen
//     --prompt <datei>        anderer System-Prompt (Standard: dein research/system-prompt.md, sonst der eingebaute)
//     --max-total-usd 2.0     Gesamtgrenze für den ganzen Lauf; danach werden die übrigen übersprungen
//     --budget-usd 0.33       Budget je Anfrage (Standard aus research/config.json bzw. 0,33)
//     --rounds 15             Runden je Anfrage
//     --out <ordner>          Ergebnis-Ordner (Standard: Evals/ergebnisse)
//
// Kostenhinweis: Jeder Lauf mit allen 8 Anfragen kostet echtes Geld (höchstens 8 × Budget, meist deutlich weniger).
import Foundation
import TabyCore

struct EvalCase: Decodable {
  var id: Int
  var titel: String
  var anfrage: String
  var antwort: String
  var erwartet: String?
}
struct EvalFile: Decodable { var anfragen: [EvalCase] }

struct EvalResult: Codable {
  var id: Int
  var titel: String
  var status: String
  var runden: Int
  var kostenUsd: Double
  var urteil: String
  var erwartet: String?
  var urteilOk: Bool?
  var quellen: Int
  var gliederungVollstaendig: Bool
  var notiz: String
  var meldung: String
}

struct EvalSummary: Codable {
  var zeitpunkt: String
  var modell: String
  var promptHash: String
  var ergebnisse: [EvalResult]
}

func argValue(_ name: String) -> String? {
  let a = CommandLine.arguments
  guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
  return a[i + 1]
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(2)
}

/// Einfacher, stabiler Fingerabdruck des Prompts (damit man im Vergleich sieht, ob er geändert wurde).
func fingerprint(_ text: String) -> String {
  var h: UInt64 = 1469598103934665603
  for b in text.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
  return String(h, radix: 16)
}

func verdict(in note: String) -> String {
  // „**Machbar:** ja – …“ / „**Machbar:** teilweise …“
  guard let range = note.range(of: "**Machbar:**", options: .caseInsensitive) else { return "–" }
  let rest = note[range.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
  for word in ["teilweise", "ja", "nein"] where rest.hasPrefix(word) { return word }
  return "unklar"
}

func sourceCount(in note: String) -> Int {
  guard let r = note.range(of: "## Quellen", options: .caseInsensitive) else { return 0 }
  return note[r.upperBound...].components(separatedBy: "http").count - 1
}

func hasAllSections(_ note: String) -> Bool {
  ["**Machbar:**", "## Umsetzungsoptionen", "## Risiken", "## Offene Fragen", "## Quellen"].allSatisfy {
    note.range(of: $0, options: .caseInsensitive) != nil
  }
}

func shortUsd(_ v: Double) -> String { String(format: "%.3f", v).replacingOccurrences(of: ".", with: ",") }
func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }

// MARK: Start

guard let key = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"], !key.isEmpty else {
  fail("Es fehlt die Umgebungsvariable OPENROUTER_API_KEY.\nBeispiel: OPENROUTER_API_KEY=sk-or-... swift run TabyEval --only 1")
}
let model = argValue("--model") ?? ProcessInfo.processInfo.environment["LUMI_EVAL_MODEL"] ?? "openai/gpt-4o-mini"
let evalDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Evals")
let casesURL = evalDir.appendingPathComponent("anfragen.json")
guard let data = try? Data(contentsOf: casesURL), let file = try? JSONDecoder().decode(EvalFile.self, from: data) else {
  fail("Konnte \(casesURL.path) nicht lesen. Bitte im Ordner mac/ starten.")
}
let only: Set<Int>? = argValue("--only").map { Set($0.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }) }
let cases = file.anfragen.filter { only?.contains($0.id) ?? true }
let maxTotal = Double(argValue("--max-total-usd") ?? "") ?? 2.0
let outDir = URL(fileURLWithPath: argValue("--out") ?? evalDir.appendingPathComponent("ergebnisse").path, isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

// Prompt: --prompt, sonst deine Datei im Datenordner, sonst der eingebaute.
let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
let userPromptURL = appSupport.appendingPathComponent("de.felix.taby/research/system-prompt.md")
var promptSource = "eingebauter Standard"
var systemPrompt = ResearchPrompt.standard
if let path = argValue("--prompt") {
  guard let t = try? String(contentsOfFile: path, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
    fail("Konnte den Prompt \(path) nicht lesen.")
  }
  systemPrompt = t; promptSource = path
} else if let t = try? String(contentsOf: userPromptURL, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
  systemPrompt = t; promptSource = userPromptURL.path
}

var config = ResearchFiles(directory: appSupport.appendingPathComponent("de.felix.taby/research")).loadConfig()
if let b = argValue("--budget-usd").flatMap(Double.init) { config.budgetUsd = b }
if let r = argValue("--rounds").flatMap(Int.init) { config.maxRounds = r }
config = config.clamped()

print("Modell: \(model)")
print("Prompt: \(promptSource) (Kennung \(fingerprint(systemPrompt)))")
print("Anfragen: \(cases.count) · Budget je Anfrage \(ResearchCost.format(usd: config.budgetUsd, eurPerUsd: config.eurPerUsd)) · Runden \(config.maxRounds) · Gesamtgrenze \(shortUsd(maxTotal)) $")
print("")

let clock = SystemClock()
let baseUrl = "https://openrouter.ai/api/v1"
var results: [EvalResult] = []
var total = 0.0

for c in cases {
  if total >= maxTotal {
    results.append(EvalResult(id: c.id, titel: c.titel, status: "übersprungen", runden: 0, kostenUsd: 0, urteil: "–",
                              erwartet: c.erwartet, urteilOk: nil, quellen: 0, gliederungVollstaendig: false, notiz: "",
                              meldung: "Gesamtgrenze erreicht"))
    continue
  }
  print("▸ \(c.id). \(c.titel) …", terminator: " ")
  fflush(stdout)
  let store = try Store.inMemory(clock: clock)
  let meter = ResearchCostMeter()
  let log = ResearchRunLog(directory: outDir.appendingPathComponent("runs"), clock: clock)
  let llm = HttpLlmClient(config: LlmClientConfig(baseUrl: baseUrl, model: model, apiKey: key),
                          onUsage: { meter.add($0.costUsd) })
  let search = OpenRouterSearch(baseUrl: baseUrl, apiKey: key, model: model, maxResults: config.maxSearchResults)
  let fetcher = WebFetcher()
  let answer = c.antwort
  // Budget je Anfrage, aber nie über den Rest der Gesamtgrenze (sonst kann ein Lauf ein ganzes Budget darüber liegen).
  var caseConfig = config
  caseConfig.budgetUsd = max(0.01, min(config.budgetUsd, maxTotal - total))
  let deps = ResearchDeps(
    llm: llm,
    search: { try await search.search($0) },
    fetch: { url, max in await fetcher.fetch(url, maxChars: max) },
    ask: { _ in answer },
    saveNote: { title, content in
      let n = try store.notes.add(title: title, content: content, tags: ["recherche"])
      return (n.id, n.title)
    },
    meter: meter, clock: clock, config: caseConfig, systemPrompt: systemPrompt, log: log)
  let outcome = await ResearchAgent.run(query: c.anfrage, deps: deps)
  let note = (try? store.notes.list().first?.content) ?? ""
  let v = verdict(in: note)
  let ok: Bool? = c.erwartet.map { $0.lowercased() == v }
  total += outcome.costUsd
  let statusText: String
  switch outcome.status {
  case .done: statusText = "fertig"
  case .budget: statusText = "Budget"
  case .maxRounds: statusText = "Runden"
  case .cancelled: statusText = "abgebrochen"
  case .error: statusText = "Fehler"
  }
  results.append(EvalResult(id: c.id, titel: c.titel, status: statusText, runden: outcome.rounds, kostenUsd: outcome.costUsd,
                            urteil: v, erwartet: c.erwartet, urteilOk: ok, quellen: sourceCount(in: note),
                            gliederungVollstaendig: hasAllSections(note), notiz: note, meldung: outcome.message))
  print("\(statusText), \(outcome.rounds) Runden, \(shortUsd(outcome.costUsd)) $")
}

// MARK: Tabelle und Vergleich

let formatter = DateFormatter()
formatter.dateFormat = "yyyy-MM-dd-HHmmss"
let stamp = formatter.string(from: Date())

var previous: EvalSummary?
if let files = try? FileManager.default.contentsOfDirectory(at: outDir, includingPropertiesForKeys: nil),
   let last = files.filter({ $0.lastPathComponent.hasPrefix("lauf-") && $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).last,
   let d = try? Data(contentsOf: last) {
  previous = try? JSONDecoder().decode(EvalSummary.self, from: d)
}

print("")
print(pad("Nr", 3) + pad("Anfrage", 36) + pad("Status", 9) + pad("Runden", 7) + pad("Kosten $", 10) + pad("Urteil", 11) + pad("Quellen", 8) + "Gliederung  Änderung zum letzten Lauf")
for r in results {
  var delta = ""
  if let p = previous?.ergebnisse.first(where: { $0.id == r.id }), r.status != "übersprungen" {
    let dc = r.kostenUsd - p.kostenUsd
    delta = "Kosten \(dc >= 0 ? "+" : "")\(shortUsd(dc)), Runden \(r.runden - p.runden >= 0 ? "+" : "")\(r.runden - p.runden)"
    if p.urteil != r.urteil { delta += ", Urteil \(p.urteil)→\(r.urteil)" }
  }
  let urteilText = r.urteil + (r.urteilOk == false ? " ✗" : (r.urteilOk == true ? " ✓" : ""))
  print(pad(String(r.id), 3) + pad(r.titel, 36) + pad(r.status, 9) + pad(String(r.runden), 7) + pad(shortUsd(r.kostenUsd), 10)
        + pad(urteilText, 11) + pad(String(r.quellen), 8) + pad(r.gliederungVollstaendig ? "ja" : "NEIN", 12) + delta)
}
let done = results.filter { $0.status == "fertig" }
let avgCost = done.isEmpty ? 0 : done.map(\.kostenUsd).reduce(0, +) / Double(done.count)
let avgRounds = done.isEmpty ? 0 : Double(done.map(\.runden).reduce(0, +)) / Double(done.count)
print("")
print("Fertig: \(done.count) von \(results.count) · Gesamtkosten \(shortUsd(total)) $ (ca. \(shortUsd(total * config.eurPerUsd)) €) · Ø \(shortUsd(avgCost)) $ und \(String(format: "%.1f", avgRounds)) Runden je fertiger Anfrage")
let checked = results.filter { $0.urteilOk != nil }
if !checked.isEmpty { print("Erwartetes Urteil getroffen: \(checked.filter { $0.urteilOk == true }.count) von \(checked.count)") }

// MARK: Bericht schreiben

let summary = EvalSummary(zeitpunkt: stamp, modell: model, promptHash: fingerprint(systemPrompt), ergebnisse: results)
let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
try? enc.encode(summary).write(to: outDir.appendingPathComponent("lauf-\(stamp).json"))
var md = "# Recherche-Evaluation \(stamp)\n\nModell: `\(model)` · Prompt: \(promptSource) (`\(fingerprint(systemPrompt))`)\n\n"
for r in results {
  md += "## \(r.id). \(r.titel)\n\nStatus: \(r.status) · Runden: \(r.runden) · Kosten: \(shortUsd(r.kostenUsd)) $ · Urteil: \(r.urteil) · Quellen: \(r.quellen)\n\n"
  md += r.notiz.isEmpty ? "_Keine Notiz._ \(r.meldung)\n\n" : r.notiz + "\n\n"
}
try? md.write(to: outDir.appendingPathComponent("lauf-\(stamp).md"), atomically: true, encoding: .utf8)
print("Bericht: \(outDir.appendingPathComponent("lauf-\(stamp).md").path)")
exit(results.contains { $0.status == "Fehler" } ? 1 : 0)
