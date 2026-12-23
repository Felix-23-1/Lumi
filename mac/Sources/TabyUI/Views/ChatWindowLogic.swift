// Chat im großen Fenster (Plan X): reine Regeln ohne Oberfläche und ohne Uhr (die Uhr kommt als Text hinein).
// Leistenmodus, Lesespalte, Datumstrenner, Zeit, Gruppierung der Werkzeugzeilen, Scroll-nach-unten, Hinweiszeile,
// Fuß der Leiste, Kontextzeile und Beispielgruppen.
import Foundation
import TabyCore

enum ChatWindowLogic {
  // MARK: - Breiten

  /// Breite der einen Leiste, Breite der Lesespalte (höchstens) und Seitenrand je Seite.
  static let railWidth: CGFloat = 264
  static let maxReading: CGFloat = 720
  static let sideMargin: CGFloat = 28
  /// Unter dieser Fensterbreite steht die Leiste nur noch als Überlagerung.
  static let overlayBelow: CGFloat = 880
  /// Höchste Breite der Antwort und Anteil der Nutzer-Blase an der Lesespalte.
  static let answerMax: CGFloat = 680
  static let userShare: CGFloat = 0.78

  enum RailMode: Equatable {
    /// Neben dem Chat (ab 880 pt, Einstellung „Verlauf“ an).
    case fixed
    /// Ab 880 pt, Einstellung aus: keine Leiste.
    case hidden
    /// Unter 880 pt: Leiste nur auf Knopfdruck über dem Chat.
    case overlay
  }

  static func railMode(width: CGFloat, sidebarOn: Bool) -> RailMode {
    width < overlayBelow ? .overlay : (sidebarOn ? .fixed : .hidden)
  }

  /// Lesespalte: `min(720, Fensterbreite − Leiste − 56)`; nie schmaler als 280.
  static func readingWidth(window: CGFloat, mode: RailMode) -> CGFloat {
    min(maxReading, max(280, window - (mode == .fixed ? railWidth : 0) - 2 * sideMargin))
  }

  // MARK: - Datumstrenner und Zeit

  private static let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
  private static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]

  /// „Heute“, „Gestern“ oder „Mo 18. Mai“ (mit Jahr, wenn es nicht das laufende ist).
  static func dayLabel(_ date: String, today: String) -> String {
    switch GermanDate.dayDiff(today, date) {
    case 0: return "Heute"
    case -1: return "Gestern"
    default:
      guard let d = LocalTime.parse(LocalTime.datePart(date)) else { return date }
      let c = LocalTime.calendar.dateComponents([.weekday, .day, .month, .year], from: d)
      let year = LocalTime.parse(LocalTime.datePart(today)).map { LocalTime.calendar.component(.year, from: $0) }
      var s = "\(weekdays[(c.weekday ?? 1) - 1]) \(c.day ?? 0). \(months[(c.month ?? 1) - 1])"
      if let y = c.year, y != year { s += " \(y)" }
      return s
    }
  }

  /// Trenner vor der ersten bekannten Zeit und bei jedem Tageswechsel: Index in `times` → Beschriftung.
  /// `times` ist je Eintrag ein lokaler zonenloser ISO-String oder "" (unbekannt: kein Trenner, der Tag bleibt der vorige).
  static func separators(times: [String], now: String) -> [Int: String] {
    let today = LocalTime.datePart(now)
    var out: [Int: String] = [:]
    var last: String?
    for (i, t) in times.enumerated() {
      guard t.count >= 10 else { continue }
      let day = LocalTime.datePart(t)
      if day != last { out[i] = dayLabel(day, today: today); last = day }
    }
    return out
  }

  /// „14:58“ aus einem lokalen ISO-String; nil, wenn es keine Uhrzeit gibt.
  static func timeLabel(_ at: String) -> String? { GermanDate.time(at) }

  /// Zeit je Nachricht des Zustands (kürzere Liste = unbekannt, nie außerhalb der Grenzen).
  static func time(at index: Int, in times: [String]) -> String {
    times.indices.contains(index) && index >= 0 ? times[index] : ""
  }

  // MARK: - Werkzeugzeilen

  enum Entry: Equatable {
    case item(Int)
    /// Mindestens zwei fertige, unauffällige Schritte hintereinander.
    case group([Int])
  }

  /// Ein Schritt darf in die zusammengefasste Zeile, wenn er fertig ist und nichts mehr verlangt:
  /// laufende, wartende, fehlgeschlagene, rücknehmbare und zurückgenommene Schritte bleiben einzeln sichtbar.
  static func groupable(_ m: DisplayMessage) -> Bool {
    guard let r = m.row, !m.queued else { return false }
    return r.phase == .done && !r.undoAvailable && !r.undone
  }

  static func entries(_ items: [DisplayMessage]) -> [Entry] {
    var out: [Entry] = []
    var run: [Int] = []
    func flush() {
      if run.count >= 2 { out.append(.group(run)) } else { out += run.map { .item($0) } }
      run = []
    }
    for (i, m) in items.enumerated() {
      if groupable(m) { run.append(i) } else { flush(); out.append(.item(i)) }
    }
    flush()
    return out
  }

  /// „3 Schritte: Kalender gelesen, Aufgaben gelesen, …“ (gleiche Titel hintereinander werden „×2“).
  static func groupTitle(_ rows: [ToolRow]) -> String {
    var names: [(String, Int)] = []
    for r in rows {
      if let last = names.last, last.0 == r.title { names[names.count - 1].1 += 1 } else { names.append((r.title, 1)) }
    }
    let list = names.map { $0.1 > 1 ? "\($0.0) ×\($0.1)" : $0.0 }.joined(separator: ", ")
    return "\(rows.count) Schritte: \(list)"
  }

  // MARK: - Nach unten springen

  static let jumpShowAbove: CGFloat = 120
  static let jumpHideBelow: CGFloat = 60

  /// Knopf zeigen, wenn das Ende weiter als 120 pt entfernt ist; erst unter 60 pt wieder weg (Hysterese gegen Flackern).
  static func jumpVisible(distance: CGFloat, wasVisible: Bool) -> Bool {
    wasVisible ? distance > jumpHideBelow : distance > jumpShowAbove
  }

  static func jumpLabel(streaming: Bool) -> String { streaming ? "Neue Antwort" : "Nach unten" }

  // MARK: - Hinweiszeile unter der Eingabe

  static let hintDefault = "⏎ senden · / Befehle · Dateien und Bilder hineinziehen"
  static let hintHermes = "⏎ an Hermes senden · /lumi Frage an Lumi"
  static let hintSlash = "Gesendet wird erst mit deinem nächsten ⏎"
  static let hintListening = "Lumi hört zu · Mikrofon beendet das Diktat"

  /// Eine Zeile je Zustand; gesperrt (Notaus) steht der Hinweis schon im Feld, dort bleibt sie leer.
  static func hint(hermesChat: Bool, slashOpen: Bool, listening: Bool, locked: Bool) -> String? {
    if locked { return nil }
    if listening { return hintListening }
    if slashOpen { return hintSlash }
    return hermesChat ? hintHermes : hintDefault
  }

  // MARK: - Fuß der Leiste

  /// Aufbewahrung in einem Satz; `days` wie `chatHistoryDays` (-1 aus, 0 immer).
  static func previewToggleTitle(on: Bool) -> String { on ? "Vorschau ausblenden" : "Vorschau zeigen" }
  static func previewToggleHint(on: Bool) -> String {
    on ? "Blendet den letzten Satz je Chat in der Leiste aus" : "Zeigt den letzten Satz je Chat in der Leiste"
  }

  static func retentionFooter(days: Int) -> String {
    switch days {
    case ..<0: return "Chats werden beim Beenden gelöscht"
    case 0: return "Chats bleiben gespeichert"
    case 1: return "Chats bleiben 1 Tag"
    default: return "Chats bleiben \(days) Tage"
    }
  }

  // MARK: - Leerer Chat

  /// „Heute: 3 Termine, 5 offene Aufgaben. Frag mich etwas – oder gib mir etwas zu erledigen.“ Ohne Zahlen nur der zweite Satz.
  static func contextLine(events: Int, openTasks: Int) -> String {
    let tail = "Frag mich etwas – oder gib mir etwas zu erledigen."
    var parts: [String] = []
    if events > 0 { parts.append(events == 1 ? "1 Termin" : "\(events) Termine") }
    if openTasks > 0 { parts.append(openTasks == 1 ? "1 offene Aufgabe" : "\(openTasks) offene Aufgaben") }
    return parts.isEmpty ? tail : "Heute: " + parts.joined(separator: ", ") + ". " + tail
  }

  static let questionsTitle = "Fragen"
  static let doTitle = "Erledigen"
  static let applyHint = "⏎ übernehmen"

  // MARK: - Anhängen

  /// Büroklammer: gewählte Pfade zur Ablage (`droppedFiles`) dazu. Höchstens 4 Bilder (wie Einfügen), übrige Dateien höchstens `DropLogic.maxFiles` (wie Ziehen).
  static func attach(existing: [String], chosen: [String]) -> (files: [String], skippedImages: Int) {
    var images = existing.filter(ImageEncoder.isImage)
    var skipped = 0
    for p in chosen.filter({ !$0.isEmpty && ImageEncoder.isImage($0) && !images.contains($0) }) {
      if images.count < ImageEncoder.maxImages { images.append(p) } else { skipped += 1 }
    }
    let others = DropLogic.limited((existing + chosen).filter { !$0.isEmpty && !ImageEncoder.isImage($0) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
    return (images + others, skipped)
  }

  // MARK: - Chat-Kopf

  /// Modell rechts im Kopf: „Sonnet 4.5 · Cloud“ (volle Zeile im Tooltip).
  static func modelShort(model: String, badge: String) -> String {
    let label = ChatLogic.modelLabel(model)
    if label == "Kein Modell" { return label }
    return "\(label) · \(badge.hasPrefix("Cloud") ? "Cloud" : badge)"
  }
}
