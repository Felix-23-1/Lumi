// Drauflosreden: Live-Liste beim Diktat. Reine Entprell-Regel (ohne Uhr und Fenster, testbar mit eigenen Zeiten):
// wann aus dem wachsenden Diktat ein neuer Zerlegungs-Lauf werden darf. Die Zeit liefert der Aufrufer (injizierte Clock).
import Foundation
import TabyCore

struct RambleLiveGate: Equatable {
  /// Mindestabstand zwischen zwei Läufen.
  var minInterval: TimeInterval = 3
  /// So lange darf das Diktat still stehen, bevor es als Pause gilt.
  var pause: TimeInterval = 1.5
  /// Spätestens so oft läuft ein Lauf, auch wenn nie eine Pause oder ein Satzende kommt.
  var maxWait: TimeInterval = 8

  enum Decision: Equatable { case run, wait(TimeInterval), idle }

  private(set) var text = ""
  private var changedAt: Date?
  private var startedAt: Date?
  private var lastRunAt: Date?
  private var lastRunText = ""

  /// Neuer Zwischenstand des Diktats.
  mutating func feed(_ new: String, now: Date) -> Decision {
    if startedAt == nil { startedAt = now }
    if new != text { text = new; changedAt = now }
    return decide(now)
  }

  /// Was jetzt gilt (auch ohne neuen Text, z. B. nach dem Warten).
  func decide(_ now: Date) -> Decision {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t != lastRunText else { return .idle }
    let sentenceEnd = text.trimmingCharacters(in: .whitespaces).last.map { ".!?\n".contains($0) } ?? false
    let sincePause = now.timeIntervalSince(changedAt ?? now)
    let sinceAnchor = now.timeIntervalSince(lastRunAt ?? startedAt ?? now)
    var wait: TimeInterval = 0
    if !sentenceEnd && sinceAnchor < maxWait { wait = max(0, pause - sincePause) }
    if let last = lastRunAt { wait = max(wait, minInterval - now.timeIntervalSince(last)) }
    return wait <= 0 ? .run : .wait(wait)
  }

  mutating func ran(at now: Date) {
    lastRunAt = now
    lastRunText = text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension RambleLogic {
  /// Nach der Zerlegung geändert: Haken und „abgelehnt“ bleiben für Bekanntes, Neues ohne Überschneidung ist gewählt,
  /// ein Vorschlag mit neuer oder anderer Überschneidung verliert den Haken.
  static func liveSelection(old: [CaptureProposal], new: [CaptureProposal], selected: Set<String>) -> Set<String> {
    let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var out = Set<String>()
    for p in new {
      if let before = oldById[p.id] {
        if selected.contains(p.id), p.conflicts.isEmpty || before.conflicts == p.conflicts { out.insert(p.id) }
      } else if p.conflicts.isEmpty {
        out.insert(p.id)
      }
    }
    return out
  }

  /// Pfeiltasten in der Liste: nächste/vorige Zeile (ohne Umlauf); ohne Auswahl springt „runter“ auf die erste, „hoch“ auf die letzte.
  static func moveCursor(ids: [String], current: String?, delta: Int) -> String? {
    guard !ids.isEmpty else { return nil }
    guard let current, let i = ids.firstIndex(of: current) else { return delta >= 0 ? ids.first : ids.last }
    return ids[min(max(i + delta, 0), ids.count - 1)]
  }

  /// „0:14“
  static func listenTime(_ seconds: Int) -> String { String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60) }

  /// Sätze/Zeilen eines Textes (mindestens 1 bei Inhalt).
  static func sentenceCount(_ text: String) -> Int {
    let n = text.replacingOccurrences(of: #"(?<!\d)[.!?]\s+"#, with: "\n", options: .regularExpression)
      .components(separatedBy: CharacterSet(charactersIn: "\n;")).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : max(1, n)
  }

  /// „Gehört: 7 Sätze, 0:22“ (ohne Dauer beim Tippen).
  static func heardSummary(text: String, seconds: Int?) -> String {
    let n = sentenceCount(text)
    let base = "\(n) \(n == 1 ? "Satz" : "Sätze")"
    return seconds.map { "\(base), \(listenTime($0))" } ?? base
  }

  static let liveStopHint = "Mikrofon klicken oder ⏎ beendet · Esc bricht ab, nichts wird gespeichert"
  static let sortingTitle = "Lumi sortiert …"
  static func heldBackShort(_ n: Int) -> String? { n > 0 ? "ohne \(n) mit Überschneidung" : nil }
  static func toastText(_ n: Int) -> String { createdTitle(n) }

  static let liveHint = "Ich höre zu – die Liste wächst mit. Angelegt wird erst nach dem Sprechen und deinem Ja."
  static let liveFinalizing = "Sortiere endgültig und prüfe den Kalender …"
  static func liveCap(_ n: Int) -> String { "Erkannt bisher · \(n)" }

  // MARK: Kalender, Verschiebe-Vorschlag, Doch anlegen, Wiederherstellen

  static func calendarLine(_ name: String) -> String { "Kalender: \(name)" }

  /// „16:00“ aus einem lokalen ISO-Datum.
  static func clockText(_ iso: String) -> String { String(iso.suffix(5)) }

  /// Zeile unter einem Termin mit Überschneidung: nächste freie Zeit (oder ehrlich: nichts frei) und der Knopf dazu.
  static func slotText(_ slot: CaptureSlot) -> (line: String, action: String?) {
    switch slot {
    case .free(let start, let end): ("Nächste freie Zeit am selben Tag: \(clockText(start))–\(clockText(end))", "\(clockText(start)) nehmen")
    case .none(let reason): (reason, nil)
    }
  }

  static let lateCreate = "Doch anlegen"
  static let restoreText = "Wiederherstellen"
  static let restoreHelp = "Legt den Eintrag neu an (neue Kennung, Anlegedatum jetzt) – eine echte Wiederherstellung gibt es nicht."
  static let otherCalendar = "Anderen Kalender"

  /// Grund in der Zeile „Nicht angelegt“.
  static func skippedReason(_ p: CaptureProposal, declined: Bool) -> String {
    p.conflicts.isEmpty ? "abgewählt" : (declined ? "Überschneidung, von dir abgelehnt" : "Überschneidung")
  }
}
