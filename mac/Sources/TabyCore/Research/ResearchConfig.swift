// Anfrage-Recherche-Agent: Einstellungen und Dateien.
//
// Alles, was du nachschärfen willst, liegt als normale Datei im Datenordner von Lumi:
//   <Datenordner>/research/system-prompt.md   – der System-Prompt (beim ersten Start angelegt)
//   <Datenordner>/research/config.json        – Budget, Runden, Kurs (beim ersten Start angelegt)
//   <Datenordner>/research/runs/<id>.jsonl    – ein Protokoll je Anfrage
// Fehlt eine Einstellung in config.json, gilt der Standardwert.
import Foundation

public struct ResearchConfig: Codable, Equatable, Sendable {
  /// Kostenbudget je Anfrage in US-Dollar (OpenRouter rechnet in Dollar). 0,33 $ ≈ 0,30 €.
  public var budgetUsd: Double
  /// Höchstzahl der Modell-Runden je Anfrage.
  public var maxRounds: Int
  /// Euro je Dollar, nur für die Anzeige „ca. … €“ (kein Live-Kurs, bei Bedarf hier anpassen).
  public var eurPerUsd: Double
  /// Höchstzahl der Treffer je Websuche.
  public var maxSearchResults: Int
  /// Höchstzahl Zeichen, die `web_fetch` einer Seite zurückgibt.
  public var fetchMaxChars: Int
  /// Höchstzahl Zeichen je Werkzeug-Ausgabe, die ans Modell geht (hält den Kontext klein).
  public var toolOutputMaxChars: Int
  /// Wie oft der Agent Rückfragen stellen darf (je Aufruf höchstens 3 Fragen).
  public var maxAskCalls: Int
  /// Modell für die Suchanfragen; leer = das Modell aus den Einstellungen.
  public var searchModel: String

  public static let standard = ResearchConfig()

  public init(budgetUsd: Double = 0.33, maxRounds: Int = 15, eurPerUsd: Double = 0.92,
              maxSearchResults: Int = 5, fetchMaxChars: Int = 6000, toolOutputMaxChars: Int = 7000,
              maxAskCalls: Int = 2, searchModel: String = "") {
    self.budgetUsd = budgetUsd; self.maxRounds = maxRounds; self.eurPerUsd = eurPerUsd
    self.maxSearchResults = maxSearchResults; self.fetchMaxChars = fetchMaxChars
    self.toolOutputMaxChars = toolOutputMaxChars; self.maxAskCalls = maxAskCalls
    self.searchModel = searchModel
  }

  /// Fehlende Schlüssel fallen auf den Standard zurück; unsinnige Werte werden begrenzt.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let d = ResearchConfig.standard
    budgetUsd = try c.decodeIfPresent(Double.self, forKey: .budgetUsd) ?? d.budgetUsd
    maxRounds = try c.decodeIfPresent(Int.self, forKey: .maxRounds) ?? d.maxRounds
    eurPerUsd = try c.decodeIfPresent(Double.self, forKey: .eurPerUsd) ?? d.eurPerUsd
    maxSearchResults = try c.decodeIfPresent(Int.self, forKey: .maxSearchResults) ?? d.maxSearchResults
    fetchMaxChars = try c.decodeIfPresent(Int.self, forKey: .fetchMaxChars) ?? d.fetchMaxChars
    toolOutputMaxChars = try c.decodeIfPresent(Int.self, forKey: .toolOutputMaxChars) ?? d.toolOutputMaxChars
    maxAskCalls = try c.decodeIfPresent(Int.self, forKey: .maxAskCalls) ?? d.maxAskCalls
    searchModel = try c.decodeIfPresent(String.self, forKey: .searchModel) ?? d.searchModel
    self = self.clamped()
  }

  /// Grenzen, damit eine Tippfehler-Einstellung nichts sprengt (z. B. 0 Runden oder 5000 $).
  public func clamped() -> ResearchConfig {
    var c = self
    c.budgetUsd = min(max(budgetUsd, 0.01), 20)
    c.maxRounds = min(max(maxRounds, 1), 40)
    c.eurPerUsd = min(max(eurPerUsd, 0.1), 5)
    c.maxSearchResults = min(max(maxSearchResults, 1), 10)
    c.fetchMaxChars = min(max(fetchMaxChars, 500), 20_000)
    c.toolOutputMaxChars = min(max(toolOutputMaxChars, 1000), 30_000)
    c.maxAskCalls = min(max(maxAskCalls, 0), 5)
    return c
  }
}

/// Anzeige von Kosten: „0,07 $ (ca. 0,06 €)“ mit deutschem Komma.
public enum ResearchCost {
  public static func format(usd: Double, eurPerUsd: Double) -> String {
    "\(number(usd)) $ (ca. \(number(usd * eurPerUsd)) €)"
  }

  public static func number(_ v: Double) -> String {
    let cents = (max(v, 0) * 100).rounded() / 100
    return String(format: "%.2f", cents).replacingOccurrences(of: ".", with: ",")
  }
}

/// Die Dateien des Recherche-Agenten in einem Ordner.
public struct ResearchFiles: Sendable {
  public let directory: URL
  public init(directory: URL) { self.directory = directory }

  public var promptURL: URL { directory.appendingPathComponent("system-prompt.md") }
  public var configURL: URL { directory.appendingPathComponent("config.json") }
  public var runsDirectory: URL { directory.appendingPathComponent("runs", isDirectory: true) }

  /// Legt Ordner, Prompt-Datei und Konfiguration an, falls sie fehlen (vorhandene bleiben unangetastet).
  public func ensure() {
    let fm = FileManager.default
    try? fm.createDirectory(at: runsDirectory, withIntermediateDirectories: true)
    if !fm.fileExists(atPath: promptURL.path) {
      try? ResearchPrompt.standard.write(to: promptURL, atomically: true, encoding: .utf8)
    }
    if !fm.fileExists(atPath: configURL.path) {
      let enc = JSONEncoder()
      enc.outputFormatting = [.prettyPrinted, .sortedKeys]
      if let data = try? enc.encode(ResearchConfig.standard) { try? data.write(to: configURL, options: .atomic) }
    }
  }

  /// Aktueller Prompt aus der Datei; leer oder unlesbar → der eingebaute Standard.
  public func loadPrompt() -> String {
    guard let text = try? String(contentsOf: promptURL, encoding: .utf8),
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ResearchPrompt.standard }
    return text
  }

  /// Aktuelle Einstellungen aus der Datei; fehlt sie oder ist sie kaputt → Standard.
  public func loadConfig() -> ResearchConfig {
    guard let data = try? Data(contentsOf: configURL),
          let c = try? JSONDecoder().decode(ResearchConfig.self, from: data) else { return .standard }
    return c
  }
}
