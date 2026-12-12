// „Lumi lernt aus dem Verhalten“ (H7): Verschiebe-Zähler je Aufgabe und gelernte Ist-Dauer je Stichwort.
// Reiner Code ohne Modell: Zähler und Sitzungen liegen im Speicher, Uhr und Termine kommen von außen.
import Foundation

/// Dauerhafter Zähler (JSON in `app_settings`, Schlüssel "postponeData"): wie oft eine Aufgabe auf einen
/// späteren Tag geschoben wurde, und für welche schon gefragt wurde (je Aufgabe nur einmal).
public struct PostponeData: Codable, Equatable, Sendable {
  public var counts: [String: Int] = [:]
  public var nudged: Set<String> = []
  public init() {}

  static let key = "postponeData"

  public static func load(_ db: Database) -> PostponeData {
    guard let r = try? db.query("SELECT value FROM app_settings WHERE key = ?", [.text(key)]).first,
          let data = r.text("value").data(using: .utf8),
          let d = try? JSONDecoder().decode(PostponeData.self, from: data) else { return PostponeData() }
    return d
  }

  public func save(_ db: Database) {
    guard let data = try? JSONEncoder().encode(self), let text = String(data: data, encoding: .utf8) else { return }
    try? db.run("INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                [.text(Self.key), .text(text)])
  }

  /// Zählt eine Verschiebung auf einen späteren Tag (nur Datum zählt; eine neue Uhrzeit am selben Tag nicht).
  static func bump(_ db: Database, id: String, from old: String?, to new: String?) {
    guard let old, let new, LocalTime.datePart(new) > LocalTime.datePart(old) else { return }
    var d = load(db)
    d.counts[id, default: 0] += 1
    d.save(db)
  }
}

extension Store {
  public func postponeCount(_ id: String) -> Int { PostponeData.load(db).counts[id] ?? 0 }
  public func resetPostpone(_ id: String) {
    var d = PostponeData.load(db); d.counts[id] = nil; d.save(db)
  }
  public func markPostponeNudged(_ id: String) {
    var d = PostponeData.load(db); d.nudged.insert(id); d.save(db)
  }

  /// Abgeschlossene (nicht abgebrochene) Arbeitssitzungen je Aufgabe, Minuten zusammengezählt.
  public func completedFocusRuns() -> [(title: String, minutes: Int)] {
    let rows = (try? db.query(
      "SELECT MAX(title) AS title, SUM(minutes) AS m FROM focus_sessions "
        + "WHERE phase = 'work' AND completed = 1 AND task_id IS NOT NULL GROUP BY task_id")) ?? []
    return rows.map { (title: $0.text("title"), minutes: Int($0.int("m") ?? 0)) }
  }

  public func durationModel() -> DurationModel { DurationModel.build(completedFocusRuns()) }
}

/// Karte „<Titel> hast du <n>× verschoben“; die Aufgabe hängt in `taskId` (Verträge bleiben unverändert).
public enum PostponeNudge {
  public static let threshold = 3
  static let marker = "postponed:"
  static let undoMarker = "postponed-undo:"

  /// Auch von der Insel genutzt: alle Aufgaben-Knöpfe fallen für diese Karten weg.
  public static func isCard(_ taskId: String?) -> Bool {
    taskId?.hasPrefix(marker) == true || taskId?.hasPrefix(undoMarker) == true
  }
  public static func taskId(in n: TabyNotification?) -> String? {
    guard let id = n?.taskId, id.hasPrefix(marker) else { return nil }
    return String(id.dropFirst(marker.count))
  }
  public static func isUndo(_ n: TabyNotification?) -> Bool { n?.taskId?.hasPrefix(undoMarker) == true }

  public static func note(task: TabyTask, count: Int) -> TabyNotification {
    TabyNotification(title: "„\(task.title)“ hast du \(count)× verschoben",
                     body: "Kleiner schneiden, fest einplanen oder streichen?", taskId: marker + task.id)
  }
  /// Nach „Streichen“: Bestätigung mit „Rückgängig“.
  public static func droppedNote(title: String) -> TabyNotification {
    TabyNotification(title: "„\(title)“ gestrichen", body: "Rückgängig machen geht noch.", taskId: undoMarker + title)
  }
  public static func slicePrompt(_ title: String) -> String {
    "Schneide die Aufgabe „\(title)“ in zwei bis drei kleinere Schritte von höchstens 25 Minuten und lege sie als Aufgaben an."
  }

  /// Nächste freie Lücke ab `now` (heute bis in 7 Tage), `minutes` lang; nil, wenn nichts frei ist.
  public static func nextSlot(events: [CalendarEvent], minutes: Int, now: String, bufferMinutes: Int,
                              window: (String) -> (start: String, end: String)) -> FreeSlot? {
    var day = LocalTime.datePart(now)
    for _ in 0..<7 {
      let w = window(day)
      if let s = FreeTime.slots(events: events, from: day, to: StoreDates.shiftDateOnly(day, 1), durationMinutes: minutes,
                                dayStart: w.start, dayEnd: w.end, bufferMinutes: bufferMinutes, now: now).first { return s }
      day = StoreDates.shiftDateOnly(day, 1)
    }
    return nil
  }
}

/// Gelernte Dauer je Stichwort: Median der Gesamtdauer abgeschlossener Sitzungen je Aufgabe, ab 3 Aufgaben.
public struct DurationModel: Equatable, Sendable {
  public static let minSamples = 3
  public static let empty = DurationModel(entries: [:])
  public struct Entry: Equatable, Sendable { public var median: Int; public var samples: Int }
  public var entries: [String: Entry]

  static let skip: Set<String> = ["noch", "eine", "einen", "machen", "bitte", "wegen", "oder", "mein", "meine"]

  /// Kleingeschriebene Wörter ab 4 Buchstaben (Zahlen und Zeitangaben zählen nicht).
  static func keywords(_ title: String) -> [String] {
    title.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
      .filter { $0.count >= 4 && !skip.contains($0) && !["min", "minuten", "stunde", "stunden"].contains($0) }
  }

  /// Einfacher Median (bei gerader Anzahl der untere der beiden mittleren Werte).
  static func median(_ v: [Int]) -> Int { v.sorted()[(v.count - 1) / 2] }

  public static func build(_ runs: [(title: String, minutes: Int)]) -> DurationModel {
    var byWord: [String: [Int]] = [:]
    for r in runs where r.minutes > 0 {
      for w in Set(keywords(r.title)) { byWord[w, default: []].append(r.minutes) }
    }
    return DurationModel(entries: byWord.filter { $0.value.count >= minSamples }
      .mapValues { Entry(median: median($0), samples: $0.count) })
  }

  /// Stichwort mit den meisten Werten (bei Gleichstand alphabetisch), samt Eintrag.
  public func best(for title: String) -> (word: String, entry: Entry)? {
    Self.keywords(title).compactMap { w in entries[w].map { (word: w, entry: $0) } }
      .min { ($0.entry.samples, $1.word) > ($1.entry.samples, $0.word) }
  }
  public func estimate(_ title: String) -> Int? { best(for: title)?.entry.median }

  /// „‚Angebot‘ dauert bei dir meist 40 statt 25 Min.“ – das Stichwort mit der größten Abweichung
  /// von der bisherigen Schätzung (`planned`); nil, wenn nichts um mindestens 5 Minuten abweicht.
  public func sentence(planned: Int) -> String? {
    let diffs = entries.filter { abs($0.value.median - planned) >= 5 }
      .sorted { (abs($0.value.median - planned), $1.key) > (abs($1.value.median - planned), $0.key) }
    guard let (word, e) = diffs.first else { return nil }
    return "„\(word.prefix(1).uppercased() + word.dropFirst())“ dauert bei dir meist \(e.median) statt \(planned) Min."
  }
}
