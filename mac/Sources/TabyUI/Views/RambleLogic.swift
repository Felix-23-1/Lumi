// Drauflosreden (J2): reine Regeln der Oberfläche (ohne SwiftUI): wann eine Eingabe als Liste zerlegt wird,
// was vorgewählt ist (nie ein Vorschlag mit Überschneidung), was „Alle anlegen“ anlegt, Texte und Mehrzahl.
// Design: docs/design-team/mockups/drauflosreden.html. Der Kern liefert die Vorschläge (`captureProposals`).
import Foundation
import TabyCore

enum RambleLogic {
  /// Grenzen des Kerns (CaptureSplitter): mehr als 20 Vorschläge liefert er nie, über 6000 Zeichen liest er nicht.
  static let maxItems = 20
  static let maxChars = 6000

  // MARK: Einstieg

  /// Automatisch + das sieht nach mehreren Dingen aus → Vorschlagsliste statt Einzel-Erfassung.
  /// Zwei oder mehr Sätze/Zeilen/Semikolons, drei oder mehr Teile mit Kommas oder sehr langer Text.
  static func looksLikeMany(_ text: String) -> Bool {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return false }
    if t.count > 160 { return true }
    let breaks = t.components(separatedBy: CharacterSet(charactersIn: "\n;")).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    if breaks.count >= 2 { return true }
    let sentences = t.replacingOccurrences(of: #"(?<!\d)[.!?]\s+"#, with: "\n", options: .regularExpression)
      .components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    if sentences.count >= 2 { return true }
    return t.filter { $0 == "," }.count >= 2
  }

  /// Wird die Eingabe als Liste zerlegt? Nur bei „Automatisch“; Aufgabe/Notiz/Termin bleiben ein Eintrag.
  static func usesList(kind: QuickCaptureModel.Kind, text: String) -> Bool {
    kind == .auto && looksLikeMany(text)
  }

  /// Das Gehörte, einzeilig gekürzt (Mockup „Gehört: …“).
  static func heardLine(_ text: String, limit: Int = 140) -> String {
    let one = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    return one.count > limit ? String(one.prefix(limit - 1)) + "…" : one
  }

  // MARK: Auswahl

  /// Vorgewählt ist alles ohne Überschneidung. Ein Vorschlag mit Konflikt ist NIE vorgewählt.
  static func defaultSelection(_ proposals: [CaptureProposal]) -> Set<String> {
    Set(proposals.filter { $0.conflicts.isEmpty }.map(\.id))
  }

  /// Auswahl nach einer Änderung (Art oder Zeit): ein Vorschlag, der jetzt Überschneidungen hat, verliert den Haken.
  static func reconcile(selected: Set<String>, old: CaptureProposal?, new: CaptureProposal) -> Set<String> {
    var s = selected
    if !new.conflicts.isEmpty, old?.conflicts != new.conflicts { s.remove(new.id) }
    return s
  }

  enum Choice: Equatable { case undecided, accepted, declined }

  /// Stand einer Zeile mit Überschneidung: Haken = „Trotzdem anlegen“, abgelehnt = „Nicht anlegen“, sonst offen.
  static func choice(_ p: CaptureProposal, selected: Set<String>, declined: Set<String>) -> Choice {
    guard !p.conflicts.isEmpty else { return .accepted }
    if selected.contains(p.id) { return .accepted }
    return declined.contains(p.id) ? .declined : .undecided
  }

  /// „Alle anlegen“: alles ohne Überschneidung, dazu ausdrücklich angekreuzte Vorschläge mit Überschneidung. Reihenfolge der Liste.
  static func allIds(_ proposals: [CaptureProposal], selected: Set<String>) -> [String] {
    proposals.filter { $0.conflicts.isEmpty || selected.contains($0.id) }.map(\.id)
  }

  /// „Nur Gewählte anlegen“: genau die angekreuzten, in Listenreihenfolge.
  static func chosenIds(_ proposals: [CaptureProposal], selected: Set<String>) -> [String] {
    proposals.filter { selected.contains($0.id) }.map(\.id)
  }

  /// Vorschläge mit Überschneidung, die ohne ausdrückliche Wahl draußen bleiben.
  static func heldBack(_ proposals: [CaptureProposal], selected: Set<String>) -> Int {
    proposals.filter { !$0.conflicts.isEmpty && !selected.contains($0.id) }.count
  }

  struct Buttons: Equatable {
    var primary: String
    var secondary: String?
    /// true: der Hauptknopf legt genau die gewählten an, sonst alle.
    var primaryIsChosen: Bool
    var canCreate: Bool
  }

  /// Knöpfe wie im Mockup: sind alle (anlegbaren) gewählt, ist „Alle N anlegen“ der Hauptknopf; sonst „Nur Gewählte anlegen · n“.
  static func buttons(_ proposals: [CaptureProposal], selected: Set<String>) -> Buttons {
    let all = allIds(proposals, selected: selected)
    let chosen = chosenIds(proposals, selected: selected)
    let allTitle = "Alle \(all.count) anlegen"
    if chosen.isEmpty { return Buttons(primary: all.isEmpty ? "Nichts zum Anlegen" : allTitle, secondary: nil, primaryIsChosen: false, canCreate: !all.isEmpty) }
    if Set(chosen) == Set(all) { return Buttons(primary: allTitle, secondary: "Nur Gewählte anlegen", primaryIsChosen: false, canCreate: true) }
    return Buttons(primary: "Nur Gewählte anlegen · \(chosen.count)", secondary: all.isEmpty ? nil : allTitle,
                   primaryIsChosen: true, canCreate: true)
  }

  // MARK: Texte

  static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

  /// Kopfzeile der Liste.
  static func listSubtitle(count: Int, usedFallback: Bool) -> String {
    let base = "\(plural(count, "Vorschlag", "Vorschläge")) · noch nichts angelegt"
    return usedFallback ? "\(plural(count, "Vorschlag", "Vorschläge")) · ohne Modell zerlegt" : base
  }

  static func capTitle(selected: Int, total: Int) -> String { "Vorschläge · \(selected) von \(total) gewählt" }

  /// Satz unter den Knöpfen, wenn Vorschläge mit Überschneidung draußen bleiben.
  static func heldBackText(_ n: Int) -> String? {
    guard n > 0 else { return nil }
    return n == 1 ? "1 Vorschlag mit Überschneidung bleibt draußen, bis du ihn ankreuzt."
                  : "\(n) Vorschläge mit Überschneidung bleiben draußen, bis du sie ankreuzt."
  }

  /// Nach dem Anlegen.
  static func createdTitle(_ n: Int) -> String { n == 1 ? "1 Eintrag angelegt" : "\(n) Einträge angelegt" }

  /// Kopf nach dem Anlegen mit Fehlschlägen: „2 angelegt · 1 fehlgeschlagen“.
  static func summarySubtitle(created: Int, failed: Int) -> String {
    failed == 0 ? createdTitle(created) : "\(created) angelegt · \(failed) fehlgeschlagen"
  }

  /// Wo ein angelegter Eintrag steht.
  static func whereText(_ p: CaptureProposal) -> String {
    switch p.kind {
    case .task: "in Aufgaben · " + dueText(p.when)
    case .event: "im Kalender · " + whenShort(p.when)
    case .note: "in Notizen"
    }
  }

  static func kindTitle(_ k: CaptureKind) -> String {
    switch k { case .task: "Aufgabe"; case .event: "Termin"; case .note: "Notiz" }
  }

  static func kindSymbol(_ k: CaptureKind) -> String {
    // Aufgabe ohne Haken als Art-Symbol, damit sie nicht mit „erledigt“ verwechselt wird.
    switch k { case .task: "circle"; case .event: "calendar"; case .note: "doc.text" }
  }

  // MARK: Zeitangaben

  private static let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

  /// „Mi 16.12.“ aus einem lokalen ISO-Datum (mit oder ohne Uhrzeit).
  static func dayText(_ iso: String) -> String {
    let day = String(iso.prefix(10))
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, let date = LocalTime.parse(day + "T12:00") else { return iso }
    let wd = LocalTime.calendar.component(.weekday, from: date) - 1
    return "\(weekdays[wd]) \(String(format: "%02d", parts[2])).\(String(format: "%02d", parts[1]))."
  }

  /// Zeit in der Zeile: Termin „Mi 16.12. · 15:00“, sonst „bis Fr 18.12.“ bzw. „ohne Datum“.
  static func rowTime(_ p: CaptureProposal) -> String {
    switch p.kind {
    case .note: "Notiz"
    case .event: whenShort(p.when)
    case .task: dueText(p.when)
    }
  }

  static func whenShort(_ when: String?) -> String {
    guard let when else { return "ohne Zeit" }
    if when.contains("T") { return "\(dayText(when)) · \(when.suffix(5))" }
    return dayText(when)
  }

  static func dueText(_ when: String?) -> String {
    guard let when else { return "ohne Datum" }
    if when.contains("T") { return "\(dayText(when)) · \(when.suffix(5))" }
    return "bis " + dayText(when)
  }

  // MARK: Fehler und Zustände

  /// Kern-Code „LOCKED“ (alte Fassung: „STOPPED“) = „Alles anhalten“ ist aktiv.
  static func isLocked(code: String) -> Bool { code == "LOCKED" || code == "STOPPED" }

  /// Der Kern setzt für „Termin ohne Uhrzeit“ den Hinweis „Uhrzeit fehlt – …“; dann bietet die Zeile „Uhrzeit ergänzen“.
  static func isMissingTimeHint(_ hint: String?) -> Bool { hint?.hasPrefix("Uhrzeit fehlt") == true }

  static let lockedTitle = "Alles ist angehalten. Lumi legt erst wieder an, wenn du es freigibst."
  static let lockedDetail = "Die Vorschläge bleiben stehen. Diktat und Anlegen sind bis dahin gesperrt."
  static let emptyTitle = "Ich habe nichts Konkretes gehört."
  static let micTitle = "Lumi darf das Mikrofon nicht nutzen."
  static let micDetail = "Freigabe in Systemeinstellungen › Datenschutz › Mikrofon und Spracherkennung. Tippen geht weiterhin – auch lange Texte werden zerlegt."
  static let micSettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"

  /// Das Mikrofon ist (laut Meldung der Spracherkennung) nicht freigegeben.
  static func isMicDenied(failureBody: String) -> Bool {
    failureBody.contains("darf das Mikrofon") || failureBody.contains("Spracherkennung nicht nutzen")
  }

  enum Fallback: Equatable { case noModel, limit }

  /// Warum ohne Modell zerlegt wird, soweit die Oberfläche es sicher weiß (kein Modell eingestellt, Limit erreicht).
  static func fallbackReason(model: String?, limitReached: Bool) -> Fallback? {
    if (model ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return .noModel }
    return limitReached ? .limit : nil
  }

  static func fallbackDetail(_ f: Fallback) -> String {
    switch f {
    case .noModel: "Kein Modell eingestellt. Lumi hat nach Sätzen getrennt; Datum und Überschneidungen sind trotzdem geprüft."
    case .limit: "Tageslimit erreicht (ab Mitternacht wieder mit Modell). Lumi hat nach Sätzen getrennt; Datum und Überschneidungen sind trotzdem geprüft."
    }
  }

  static let fallbackTitle = "Ohne Modell zerlegt – bitte kurz drüberschauen."

  /// Mehr als 20 Vorschläge oder mehr als 6000 Zeichen: der Rest steht nicht in der Liste.
  static func isTruncated(inputChars: Int, proposals: Int) -> Bool { proposals >= maxItems || inputChars > maxChars }

  /// „… 18 weitere“ für gekürzte Listen (Mockup 6c, ohne Platz für alle Zeilen).
  static func moreText(hidden: Int) -> String? { hidden > 0 ? "… \(hidden) weitere" : nil }

  /// Ein Satz für die Statuszeile der Schnellerfassung, solange der Text nach mehreren Dingen aussieht.
  static let manyHint = "Das sind mehrere Dinge – ⏎ zeigt sie dir als Liste, angelegt wird erst nach deinem Ja."
}
