// Abdeckung des Handbuchs: Jeder Reiter, jede Einstellungsseite, jedes Einstellungsfeld und jedes Chat-Werkzeug
// muss beschrieben sein. Neue Funktionen fallen so in HandbookChecks auf, bis sie im Handbuch stehen.
// Belegt heißt: Reiter → Abschnitt `tab-<rawValue>`, Seite → Abschnitt `settings-<rawValue>`,
// Feld → exakter Feldname in den Stichwörtern eines Abschnitts (verschachtelt: `connections.telegramEnabled`),
// Werkzeug → Name in Überschrift, Stichwörtern oder Text.
import Foundation
import TabyCore

enum HandbookCoverage {
  static func tabSection(_ t: TabyTab) -> String { "tab-\(t.rawValue)" }
  static func pageSection(_ p: SettingsPage) -> String { "settings-\(p.rawValue)" }

  /// Felder ohne eigene Bedeutung für Nutzer (mit Grund). Alles andere muss im Handbuch stehen.
  static let internalSettings: [String: String] = [
    "hasApiKey": "Anzeige, ob ein Schlüssel im Schlüsselbund liegt; kein eigenes Feld zum Einstellen",
    "onboardingDone": "merkt nur, dass die Einrichtung durchlaufen wurde",
    "meetingNotes": "interne Zuordnung Termin → Notiz, gesetzt im Kalender",
    "messengerEnabled": "wird beim Verbinden eines Messengers gesetzt, kein eigener Schalter",
    "notionTasksDatabaseId": "veraltet, wird in Notion-Quellen übernommen",
    "notionTasksPageId": "veraltet, wird in Notion-Quellen übernommen",
    "quietSuggestions": "gespeichert, aber noch von keiner Funktion genutzt",
    "quietSuggestionsPerDay": "gespeichert, aber noch von keiner Funktion genutzt",
    "quietSuggestionSources": "gespeichert, aber noch von keiner Funktion genutzt",
    "webWatchMinMinutes": "Webseiten-Beobachtung ist noch nicht gebaut",
    "eventJobsMaxPerHour": "interne Obergrenze für Auslöser, ohne Oberfläche",
    "connections.incomingWebhookPort": "fester interner Port",
    "connections.remoteMCPPort": "fester interner Port",
    "connections.telegramVoice": "noch ohne Oberfläche",
    "agent.allowedDirs": "ohne Wirkung; Agenten arbeiten nur im Ordner „Lumi Agenten“",
  ]

  /// Lücken bis der neue Inhalt (Design „Handbuch“) steht. Darf nur schrumpfen: ein Eintrag, der inzwischen belegt ist,
  /// lässt den Check fehlschlagen, bis er hier gestrichen ist. Vor einem Release leer.
  static let pending: Set<String> = []

  /// Alle Einstellungsfelder per Mirror; Unterstrukturen (connections, agent, freeDays) mit Präfix.
  static var settingsKeys: [String] {
    var out: [String] = []
    for child in Mirror(reflecting: TabySettings.defaults).children {
      guard let label = child.label else { continue }
      if child.value is ConnectionSettings || child.value is AgentConfig || child.value is FreeDays {
        out += Mirror(reflecting: child.value).children.compactMap { $0.label.map { "\(label).\($0)" } }
      } else {
        out.append(label)
      }
    }
    return out
  }

  static var sections: [HandbookSection] { HandbookContent.chapters.flatMap(\.sections) }

  /// Alle Lücken als Schlüssel `tab:…`, `page:…`, `field:…`, `tool:…`.
  static func gaps(toolNames: [String]) -> [String] {
    let all = sections
    let ids = Set(all.map(\.id))
    let keywords = Set(all.flatMap(\.keywords))
    // Werkzeugnamen als ganze Wörter („search“ zählt nicht in „search_vault“).
    var words = Set<String>()
    for s in all {
      let text: String = [s.heading, s.keywords.joined(separator: " "), s.body].joined(separator: " ")
      for w in text.split(whereSeparator: { c in !(c.isLetter || c.isNumber || c == "_") }) { words.insert(String(w)) }
    }
    var out: [String] = []
    out += TabyTab.allCases.filter { !ids.contains(tabSection($0)) }.map { "tab:\($0.rawValue)" }
    out += SettingsPage.allCases.filter { !ids.contains(pageSection($0)) }.map { "page:\($0.rawValue)" }
    out += settingsKeys.filter { !keywords.contains($0) && internalSettings[$0] == nil }.map { "field:\($0)" }
    out += Set(toolNames).sorted().filter { !words.contains($0) }.map { "tool:\($0)" }
    return out
  }
}
