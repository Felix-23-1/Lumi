// „Alles anhalten“: reine Texte und Regeln (ohne Fenster, ohne Kern). Design: docs/design-team/mockups/alles-anhalten.html.
import Foundation
import TabyCore

enum StopLogic {
  /// Fehlercodes des Kerns (Services: `LOCKED` bei gesperrter Eingabe, `NO_CHECKPOINT` ohne möglichen Sicherungspunkt).
  static let lockedCode = "LOCKED"
  static let noCheckpointCode = "NO_CHECKPOINT"

  static let barTitle = "Alles ist angehalten. Lumi arbeitet erst wieder, wenn du es freigibst."
  static let chatPlaceholder = "Angehalten – Lumi antwortet erst nach der Freigabe."
  static let agentPlaceholder = "Neuer Lauf ist gesperrt – erst freigeben."
  static let lockedMessage = "Alles ist angehalten. Gib es frei, damit Lumi weiterarbeitet."

  static func runs(_ n: Int) -> String { "\(n) \(n == 1 ? "Lauf" : "Läufe")" }
  static func cards(_ n: Int) -> String { "\(n) \(n == 1 ? "Karte" : "Karten")" }

  /// „2 Läufe und 1 Karte gestoppt“; nur das, was es gab; nichts → nil.
  static func stopped(runs r: Int, cards c: Int) -> String? {
    switch (r > 0, c > 0) {
    case (true, true): "\(runs(r)) und \(cards(c)) gestoppt"
    case (true, false): "\(runs(r)) gestoppt"
    case (false, true): "\(cards(c)) gestoppt"
    case (false, false): nil
    }
  }

  /// Toast direkt nach dem Klick (der Kern kann nur freigeben, nicht fortsetzen: der Knopf heißt darum „Freigeben“).
  static func toast(runs r: Int, cards c: Int) -> String {
    stopped(runs: r, cards: c) ?? "Alles angehalten · es lief gerade nichts"
  }

  /// Zweite Zeile der Leiste: Zahlen und Uhrzeit, oder der ehrliche Satz, wenn nichts lief.
  static func barDetail(runs r: Int, cards c: Int, at time: String?) -> String {
    let t = time.map { " · " + hhmm($0) } ?? ""
    guard let s = stopped(runs: r, cards: c) else { return "Es lief gerade nichts" + t }
    return s + t
  }

  /// „HH:MM“ aus einer lokalen ISO-Zeit; sonst unverändert.
  static func hhmm(_ iso: String) -> String {
    guard let t = iso.split(separator: "T").last, iso.contains("T"), t.count >= 5 else { return iso }
    return String(t.prefix(5))
  }

  /// Eingabe von Chat und Agent-Start ist im Zustand „Angehalten“ gesperrt.
  static func inputLocked(stopped: Bool) -> Bool { stopped }

  static func isLocked(code: String) -> Bool { code == lockedCode }

  // MARK: Sicherungspunkt

  /// Rückfrage vor dem Start, wenn der Kern `NO_CHECKPOINT` meldet.
  struct CheckpointQuestion: Equatable {
    var prompt: String
    var folder: String
    /// Lauf, der fortgesetzt werden soll; nil = neue Aufgabe.
    var continuing: String?
    var reason: String
  }

  static let checkpointNote = "Ohne Sicherungspunkt lassen sich die Änderungen dieses Laufs nicht zurücksetzen."

  /// Grund aus der Meldung des Kerns („… Trotzdem ohne Sicherungspunkt starten?“): ohne die angehängte Frage, mit eigener Frage.
  static func checkpointReason(_ message: String) -> String {
    var text = message.trimmingCharacters(in: .whitespacesAndNewlines)
    let tail = " Trotzdem ohne Sicherungspunkt starten?"
    if text.hasSuffix(tail) { text.removeLast(tail.count) }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    while text.hasSuffix(".") { text.removeLast() }
    return text.isEmpty ? "Sicherungspunkt nicht möglich" : text
  }

  /// Zeile unter der Antwort eines Laufs: „Sicherungspunkt von 14:02 · 3 Dateien geändert“.
  struct ChangeLine: Equatable {
    var text: String
    var files: [String]
    var hasCheckpoint: Bool
  }

  static let noCheckpointPrefix = "Kein Sicherungspunkt"

  /// shortcut: `AgentRun` trägt weder Sicherungspunkt noch dessen Zeit. Der Kern setzt ihn unmittelbar vor dem Start; die Zeit
  /// ist daher `startedAt`, und „kein Punkt“ heißt: der Kern hat „Kein Sicherungspunkt: …“ in den Verlauf geschrieben.
  /// Ersetzen, sobald der Vertrag `checkpointAt` liefert.
  static func changeLine(_ run: AgentRun) -> ChangeLine? {
    guard !run.isRunning, !run.changedFiles.isEmpty else { return nil }
    let n = run.changedFiles.count
    let changed = "\(n) \(n == 1 ? "Datei" : "Dateien") geändert"
    let missing = run.messages.contains { $0.kind == .error && $0.text.hasPrefix(noCheckpointPrefix) }
    if missing { return ChangeLine(text: "Kein Sicherungspunkt · " + changed, files: run.changedFiles, hasCheckpoint: false) }
    return ChangeLine(text: "Sicherungspunkt von \(hhmm(run.startedAt)) · " + changed, files: run.changedFiles, hasCheckpoint: true)
  }

  /// Grund aus dem Verlauf („Kein Sicherungspunkt: Projekt zu groß …“), für die ehrliche Zeile ohne „Zurücksetzen“.
  static func missingReason(_ run: AgentRun) -> String? {
    guard let m = run.messages.last(where: { $0.kind == .error && $0.text.hasPrefix(noCheckpointPrefix) }) else { return nil }
    let text = m.text.dropFirst(noCheckpointPrefix.count).drop { $0 == ":" || $0 == " " }
    return text.isEmpty ? nil : String(text)
  }
}
