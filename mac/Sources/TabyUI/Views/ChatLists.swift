// Termin- und Aufgabenzeilen im Chat (Mockup chat-listen-termine.html, Plan T Stufe 2): Lief in derselben Runde
// `list_events` oder `list_tasks`, zeichnet der CODE die Zeilen aus dem gespeicherten Werkzeugergebnis; das Modell
// schreibt nur den Satz davor und danach. Reine Funktionen, ohne SwiftUI. `now` kommt immer von außen (Clock), nie `Date()`.
// Konflikte kommen aus der Konflikt-Prüfung im Kern (`overlappingPairs`), nicht aus dem Modelltext.
import Foundation
import TabyCore

enum ChatLists {
  // MARK: Modell der Zeilen

  struct Event: Equatable {
    var id: String
    var day: String  // "YYYY-MM-DD"
    var start: String  // "YYYY-MM-DDTHH:mm" oder "YYYY-MM-DD"
    var time: String  // "09:00", leer bei ganztägig
    var allDay: Bool
    var title: String
    /// "bis 09:30 · Büro"
    var meta: String
    var past: Bool
    var conflict: Bool
    /// "Überschneidet sich mit Zahnarzt 10:30"
    var conflictNote: String?
    /// Satz für VoiceOver.
    var spoken: String
    /// Bereich (Plan Y), nur gesetzt, wenn das Ergebnis mindestens zwei Bereiche enthält.
    var area: Area?
  }

  /// Bereich eines Eintrags aus dem Werkzeugergebnis (`category`/`categoryName`); id "" = ohne Bereich.
  struct Area: Equatable {
    var id: String
    var name: String
  }

  struct Day: Equatable {
    var date: String
    /// „Heute“, „Morgen“, „Gestern“ oder „Sa 16. Mai“.
    var label: String
    /// „Do 14. Mai“ hinter Heute/Morgen/Gestern, sonst leer.
    var sub: String
    var isToday: Bool
    var events: [Event]
  }

  struct Task: Equatable {
    var id: String
    var title: String
    var meta: String
    var overdue: Bool
    var priority: String
    var high: Bool
    var done: Bool
    var spoken: String
    var area: Area?
  }

  enum GroupKind: Equatable { case overdue, today, later, noDate }

  struct TaskGroup: Equatable {
    var kind: GroupKind
    var title: String
    var tasks: [Task]
  }

  struct Rows: Equatable {
    var days: [Day] = []
    var groups: [TaskGroup] = []
    var eventCount: Int { days.reduce(0) { $0 + $1.events.count } }
    var taskCount: Int { groups.reduce(0) { $0 + $1.tasks.count } }
    var conflictCount: Int { days.reduce(0) { $0 + $1.events.filter(\.conflict).count } }
    var isEmpty: Bool { days.isEmpty && groups.isEmpty }
  }

  // MARK: Aus der Runde ableiten

  /// Werkzeuge, die etwas ändern: Lief eines davon in der Runde, war `list_*` nur die Suche nach der ID – keine Zeilen.
  static let writeTools: Set<String> = [
    "add_event", "move_event", "delete_event", "add_task", "update_task", "complete_task", "reopen_task", "delete_task",
    "postpone_tasks", "remind_me",
  ]

  /// Zeilen je Nachrichten-Index (die Antwort der Runde, die auf das Ergebnis folgt) und die noch nicht
  /// beantworteten Zeilen am Ende (für die gerade streamende Antwort). Eine Runde endet mit der nächsten Nutzernachricht.
  static func collect(_ messages: [ChatMessage], now: String) -> (byMessage: [Int: Rows], trailing: Rows?) {
    guard messages.contains(where: { $0.role == .tool && ($0.name == "list_events" || $0.name == "list_tasks") }) else { return ([:], nil) }
    var events: [CalendarEvent] = [], tasks: [TabyTask] = [], wrote = false
    var areas: [String: Area] = [:]
    var attached: [Int: Rows] = [:]
    func take() -> Rows? {
      defer { events = []; tasks = []; areas = [:] }
      var rows = Rows(days: days(events, now: now), groups: groups(tasks, now: now))
      applyAreas(&rows, areas)
      return wrote || rows.isEmpty ? nil : rows
    }
    for (index, m) in messages.enumerated() {
      switch m.role {
      case .user:
        events = []; tasks = []; wrote = false
      case .assistant:
        if (m.toolCalls ?? []).contains(where: { writeTools.contains($0.function.name) }) { wrote = true }
        let hasText = !(m.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasText, (m.toolCalls ?? []).isEmpty, let rows = take() { attached[index] = rows }
      case .tool:
        if let name = m.name, writeTools.contains(name) { wrote = true }
        if m.name == "list_events" { events += decodeEvents(m.content); areas.merge(decodeAreas(m.content, list: "events")) { _, new in new } }
        if m.name == "list_tasks" { tasks += decodeTasks(m.content); areas.merge(decodeAreas(m.content, list: "tasks")) { _, new in new } }
      default: break
      }
    }
    return (attached, take())
  }

  static func decodeEvents(_ content: String?) -> [CalendarEvent] {
    guard let json = JSONValue.parse(ForeignContent.unwrap(content ?? "")), json["ok"]?.boolValue == true,
          case .array(let items)? = json["events"] else { return [] }
    return items.compactMap { ToolJSON.decode(CalendarEvent.self, from: $0) }
  }

  static func decodeTasks(_ content: String?) -> [TabyTask] {
    guard let json = JSONValue.parse(ForeignContent.unwrap(content ?? "")), json["ok"]?.boolValue == true,
          case .array(let items)? = json["tasks"] else { return [] }
    return items.compactMap { ToolJSON.decode(TabyTask.self, from: $0) }
  }

  // MARK: Bereiche (Plan Y, Stufe 2)

  /// Bereich je Eintrag aus `category`/`categoryName` des Werkzeugergebnisses (dort aus `EventCategoryLogic.effective` bzw.
  /// `TaskCategoryRules.effective`, dieselbe Wahrheit wie in Heute). Schlüssel wie `Event.id` (Termine) bzw. `Task.id`.
  /// Einträge ohne `category` (ältere Verläufe) fehlen: kein Label.
  static func decodeAreas(_ content: String?, list: String) -> [String: Area] {
    guard let json = JSONValue.parse(ForeignContent.unwrap(content ?? "")), json["ok"]?.boolValue == true,
          case .array(let items)? = json[list] else { return [:] }
    var out: [String: Area] = [:]
    for item in items {
      guard let cat = item["category"]?.stringValue else { continue }
      let name = cat.isEmpty ? "Ohne Bereich" : (item["categoryName"]?.stringValue).flatMap { $0.isEmpty ? nil : $0 } ?? cat
      if list == "events", let e = ToolJSON.decode(CalendarEvent.self, from: item) { out[key(e)] = Area(id: cat, name: name) }
      if list == "tasks", let t = ToolJSON.decode(TabyTask.self, from: item) { out[t.id] = Area(id: cat, name: name) }
    }
    return out
  }

  /// Streifen und Label nur, wenn mindestens zwei verschiedene Bereiche im Ergebnis stehen (ein Bereich = kein Label).
  static func applyAreas(_ rows: inout Rows, _ areas: [String: Area]) {
    let used = Set(rows.days.flatMap(\.events).compactMap { areas[$0.id]?.id } + rows.groups.flatMap(\.tasks).compactMap { areas[$0.id]?.id })
    guard used.count >= 2 else { return }
    for d in rows.days.indices { for i in rows.days[d].events.indices {
      guard let a = areas[rows.days[d].events[i].id] else { continue }
      rows.days[d].events[i].area = a
      rows.days[d].events[i].spoken = a.name + ": " + rows.days[d].events[i].spoken
    } }
    for g in rows.groups.indices { for i in rows.groups[g].tasks.indices {
      guard let a = areas[rows.groups[g].tasks[i].id] else { continue }
      rows.groups[g].tasks[i].area = a
      rows.groups[g].tasks[i].spoken = a.name + ": " + rows.groups[g].tasks[i].spoken
    } }
  }

  // MARK: Termine

  /// Zonenlose Zeit auf „YYYY-MM-DDTHH:mm“ bzw. „YYYY-MM-DD“ kürzen (Sekunden und Zonenzusatz fallen weg).
  static func normalize(_ iso: String) -> String { LocalTime.isDateOnly(iso) || iso.count < 16 ? String(iso.prefix(10)) : String(iso.prefix(16)) }

  static func days(_ input: [CalendarEvent], now: String) -> [Day] {
    let today = LocalTime.datePart(now)
    // Doppelte (gleiche Quelle und ID) fallen weg; Zeiten werden vereinheitlicht.
    var seen = Set<String>()
    var events: [CalendarEvent] = []
    for var e in input where seen.insert(e.sourceId + "\u{1F}" + e.id).inserted {
      e.start = normalize(e.start); e.end = e.end.map(normalize)
      if LocalTime.isDateOnly(e.start) { e.allDay = true }
      guard LocalTime.parse(LocalTime.datePart(e.start)) != nil else { continue }  // kaputtes Datum: nicht zeichnen
      events.append(e)
    }
    events.sort {
      let a = LocalTime.datePart($0.start), b = LocalTime.datePart($1.start)
      if a != b { return a < b }
      if $0.allDay != $1.allDay { return $0.allDay }
      return $0.start == $1.start ? $0.title.localizedCompare($1.title) == .orderedAscending : $0.start < $1.start
    }
    // Konflikte aus der Prüfung im Kern; abgelehnte Termine zählen nicht.
    var partners: [String: [CalendarEvent]] = [:]
    for (a, b) in overlappingPairs(events.filter { $0.declined != true }) {
      partners[key(a), default: []].append(b)
      partners[key(b), default: []].append(a)
    }
    var out: [Day] = []
    for e in events {
      let date = LocalTime.datePart(e.start)
      let diff = GermanDate.dayDiff(today, date) ?? 0
      let label: String, sub: String
      switch diff {
      case 0: label = "Heute"; sub = shortDay(date)
      case 1: label = "Morgen"; sub = shortDay(date)
      case -1: label = "Gestern"; sub = shortDay(date)
      default: label = shortDay(date); sub = ""
      }
      let time = e.allDay ? "" : GermanDate.time(e.start) ?? ""
      let near = (partners[key(e)] ?? []).sorted { $0.start < $1.start }
      var note: String?
      if !near.isEmpty {
        let names = near.prefix(2).map { "\($0.title) \(GermanDate.time($0.start) ?? "")".trimmingCharacters(in: .whitespaces) }
        note = "Überschneidet sich mit " + names.joined(separator: " und ") + (near.count > 2 ? " und \(near.count - 2) weiteren" : "")
      }
      let past = e.allDay ? date < today : normalize(e.end ?? e.start) < normalize(now)
      var meta: [String] = []
      if !e.allDay, let end = e.end, end > e.start {
        meta.append("bis " + (LocalTime.datePart(end) == date ? GermanDate.time(end) ?? "" : shortDay(LocalTime.datePart(end)) + " " + (GermanDate.time(end) ?? "")))
      }
      if let place = e.location?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty { meta.append(place) }
      if e.declined == true { meta.append("abgelehnt") }
      let line = Event(id: key(e), day: date, start: e.start, time: time, allDay: e.allDay, title: e.title, meta: meta.joined(separator: " · "),
                       past: past, conflict: !near.isEmpty, conflictNote: note,
                       spoken: spokenEvent(e, date: date, label: label, time: time, meta: meta, note: note.map { "Achtung: " + $0.replacingOccurrences(of: "Überschneidet sich", with: "Überschneidung") }))
      if let i = out.indices.last, out[i].date == date { out[i].events.append(line) } else {
        out.append(Day(date: date, label: label, sub: sub, isToday: diff == 0, events: [line]))
      }
    }
    return out
  }

  private static func key(_ e: CalendarEvent) -> String { e.sourceId + "\u{1F}" + e.id }

  /// „Do 14. Mai“ (ohne Punkt hinter dem Wochentag).
  static func shortDay(_ date: String) -> String {
    let s = GermanDate.short(date)
    guard let dot = s.firstIndex(of: "."), s.distance(from: s.startIndex, to: dot) <= 2 else { return s }
    return s.replacingCharacters(in: dot...dot, with: "")
  }

  private static let weekdayNames = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]
  private static let monthNames = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]

  /// „Donnerstag, 14. Mai“
  static func longDay(_ date: String) -> String {
    guard let d = LocalTime.parse(date) else { return date }
    let c = LocalTime.calendar.dateComponents([.weekday, .day, .month], from: d)
    return "\(weekdayNames[(c.weekday ?? 1) - 1]), \(c.day ?? 0). \(monthNames[(c.month ?? 1) - 1])"
  }

  private static func spokenEvent(_ e: CalendarEvent, date: String, label: String, time: String, meta: [String], note: String?) -> String {
    var parts = [longDay(date) + (label == "Heute" ? ", heute" : label == "Morgen" ? ", morgen" : "")]
    if e.allDay { parts.append("Ganztägig") } else {
      var t = time + " Uhr"
      if let end = e.end, end > e.start, LocalTime.datePart(end) == date, let et = GermanDate.time(end) { t = "\(time) bis \(et) Uhr" }
      parts.append(t)
    }
    parts.append(e.title)
    parts += meta.filter { !$0.hasPrefix("bis ") }
    if let note { parts.append(note) }
    return parts.joined(separator: ". ") + "."
  }

  // MARK: Aufgaben

  static func groups(_ input: [TabyTask], now: String) -> [TaskGroup] {
    let today = LocalTime.datePart(now)
    var seen = Set<String>()
    var buckets: [GroupKind: [(task: TabyTask, sort: String)]] = [:]
    for t in input where seen.insert(t.id).inserted {
      if t.done {
        // Erledigtes nur, wenn es heute erledigt wurde (sonst wäre der Verlauf voll mit Altem).
        guard let at = t.doneAt, LocalTime.datePart(at) == today else { continue }
        buckets[.today, default: []].append((t, "\u{10FFFF}" + at))
        continue
      }
      guard let due = t.due, !due.isEmpty else { buckets[.noDate, default: []].append((t, "")); continue }
      let date = LocalTime.datePart(due)
      let diff = GermanDate.dayDiff(today, date) ?? 0
      let timed = GermanDate.time(due) != nil
      if diff < 0 || (diff == 0 && timed && normalize(due) < normalize(now)) { buckets[.overdue, default: []].append((t, normalize(due))) }
      else if diff == 0 { buckets[.today, default: []].append((t, normalize(due))) }
      else { buckets[.later, default: []].append((t, normalize(due))) }
    }
    let titles: [(GroupKind, String)] = [(.overdue, "Überfällig"), (.today, "Heute"), (.later, "Später"), (.noDate, "Ohne Datum")]
    return titles.compactMap { kind, title in
      guard let list = buckets[kind], !list.isEmpty else { return nil }
      let sorted = list.sorted { a, b in
        if a.sort != b.sort { return a.sort < b.sort }
        if a.task.priority.sortRank != b.task.priority.sortRank { return a.task.priority.sortRank < b.task.priority.sortRank }
        return a.task.title.localizedCompare(b.task.title) == .orderedAscending
      }
      return TaskGroup(kind: kind, title: title, tasks: sorted.map { taskLine($0.task, kind: kind, now: now) })
    }
  }

  private static func taskLine(_ t: TabyTask, kind: GroupKind, now: String) -> Task {
    let today = LocalTime.datePart(now)
    var meta: [String] = []
    if t.done {
      meta.append("Erledigt " + (t.doneAt.flatMap { GermanDate.time($0) } ?? ""))
    } else if let due = t.due, !due.isEmpty {
      let date = LocalTime.datePart(due), time = GermanDate.time(due)
      let day = GermanDate.dayDiff(today, date) == 0 ? "heute" : shortDay(date)
      meta.append("Fällig " + day + (time.map { " " + $0 } ?? ""))
      if kind == .overdue, let diff = GermanDate.dayDiff(date, today), diff > 0 { meta.append(diff == 1 ? "seit gestern" : "vor \(diff) Tagen") }
    }
    switch t.status {
    case .inProgress: if !t.done { meta.append("In Bearbeitung") }
    case .needsInfo: if !t.done { meta.append("Info fehlt") }
    case .open: break
    }
    let prio: String
    switch t.priority {
    case .high: prio = "Hoch"
    case .medium: prio = "Mittel"
    case .low: prio = "Niedrig"
    case .none: prio = ""
    }
    var spoken = [t.title] + meta.map { $0 }
    if !prio.isEmpty { spoken.append("Priorität " + prio) }
    if t.done { spoken.insert("Erledigt", at: 0) }
    return Task(id: t.id, title: t.title, meta: meta.joined(separator: " · "), overdue: kind == .overdue, priority: prio, high: t.priority == .high,
                done: t.done, spoken: spoken.joined(separator: ". ") + ".")
  }

  // MARK: Klartext (Kopieren)

  /// Lesbarer Klartext der Zeilen: Tag-Kopf, Uhrzeit, Titel, ohne Sternchen; Konflikte als Wort.
  static func plainText(_ rows: Rows) -> String {
    var blocks: [String] = []
    for day in rows.days {
      var lines = [day.label == day.sub || day.sub.isEmpty ? day.label : "\(day.sub) (\(day.label.lowercased()))"]
      for e in day.events {
        var line = (e.allDay ? "ganztägig" : e.time) + " " + e.title
        if !e.meta.isEmpty { line += ", " + e.meta.replacingOccurrences(of: " · ", with: ", ") }
        if let n = e.conflictNote { line += " – " + n.replacingOccurrences(of: "Überschneidet sich mit", with: "Konflikt mit") }
        lines.append(line)
      }
      blocks.append(lines.joined(separator: "\n"))
    }
    for g in rows.groups {
      var lines = [g.title]
      for t in g.tasks {
        var line = (t.done ? "[x] " : "[ ] ") + t.title
        if !t.meta.isEmpty { line += ", " + t.meta.replacingOccurrences(of: " · ", with: ", ") }
        if !t.priority.isEmpty { line += ", " + t.priority }
        lines.append(line)
      }
      blocks.append(lines.joined(separator: "\n"))
    }
    return blocks.joined(separator: "\n\n")
  }

  /// Was „Kopieren“ in die Zwischenablage legt: der Klartext der Antwort. Stehen darin die Termine/Aufgaben nicht
  /// (nur ein Satz), kommen die gezeigten Zeilen als Klartext dazu; hat die Ansicht eine Wiederholung ausgeblendet,
  /// bleibt der volle Text der Antwort.
  static func copyText(_ text: String, rows: Rows?) -> String {
    guard let rows, !rows.isEmpty else { return text }
    if stripDuplicates(text, rows: rows) != text { return text }
    let plain = plainText(rows)
    return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? plain : text + "\n\n" + plain
  }

  /// Erster Absatz (Satz davor) und der Rest (Satz danach); Leerzeilen in Codezäunen trennen nicht.
  static func splitLead(_ text: String) -> (lead: String, rest: String) {
    let lines = text.components(separatedBy: "\n")
    var fence = false
    var seenText = false
    for (i, line) in lines.enumerated() {
      if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fence.toggle() }
      let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
      if !blank { seenText = true }
      if blank, !fence, seenText {
        return (lines[..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), lines[(i + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
      }
    }
    return (text, "")
  }

  // MARK: Doppelungs-Erkennung (nur Anzeige)

  private enum LineKind { case blank, listy, head, tableHead, tableSep, cont, prose }

  /// Wiederholt die Antwort dieselben Termine/Aufgaben als Listentext, fällt dieser Listenteil weg; übrige Sätze bleiben.
  /// Ein Listenteil fällt nur weg, wenn JEDE seiner Zeilen zu einer gezeigten Zeile passt (Termin: gleiche Uhrzeit und
  /// ähnlicher Titel; Aufgabe: gleicher Titel). Im Zweifel bleibt alles. Gibt bei keinem Treffer denselben Text zurück.
  static func stripDuplicates(_ text: String, rows: Rows) -> String {
    guard let hide = duplicateMask(text, rows: rows) else { return text }
    let lines = text.components(separatedBy: "\n")
    return tidy(lines.indices.filter { !hide[$0] }.map { lines[$0] }).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Satz davor und Satz danach für die Anzeige: Wo die Antwort die Liste wiederholt hat, stehen die Zeilen an genau
  /// dieser Stelle (was davor stand, steht oben, was danach kam, unten); sonst nach dem ersten Absatz.
  static func layout(_ text: String, rows: Rows) -> (lead: String, rest: String) {
    guard let hide = duplicateMask(text, rows: rows), let first = hide.firstIndex(of: true) else { return splitLead(text) }
    let lines = text.components(separatedBy: "\n")
    func part(_ range: Range<Int>) -> String {
      tidy(range.filter { !hide[$0] }.map { lines[$0] }).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return (part(0..<first), part(first..<lines.count))
  }

  /// Aufeinanderfolgende Leerzeilen zu einer, keine Leerzeile am Anfang.
  private static func tidy(_ lines: [String]) -> [String] {
    var kept: [String] = []
    for line in lines {
      if line.trimmingCharacters(in: .whitespaces).isEmpty, kept.last?.trimmingCharacters(in: .whitespaces).isEmpty ?? true { continue }
      kept.append(line)
    }
    return kept
  }

  /// Zeilen der Antwort, die eine Wiederholung der gezeigten Zeilen sind; nil, wenn nichts zu verbergen ist.
  private static func duplicateMask(_ text: String, rows: Rows) -> [Bool]? {
    guard !rows.isEmpty, !text.isEmpty else { return nil }
    let events = rows.days.flatMap(\.events), tasks = rows.groups.flatMap(\.tasks)
    let lines = text.components(separatedBy: "\n")
    let kinds = classify(lines)
    var hide = Array(repeating: false, count: lines.count)
    var i = 0
    var any = false
    while i < lines.count {
      guard kinds[i] != .prose else { i += 1; continue }
      var j = i
      while j < lines.count, kinds[j] != .prose { j += 1 }
      let run = i..<j
      let content = run.filter { kinds[$0] == .listy }
      if !content.isEmpty, content.allSatisfy({ matches(lines[$0], events: events, tasks: tasks) }) {
        for k in run { hide[k] = true }
        // Der Satz davor mit Doppelpunkt („Hier sind deine Termine:“) gehört zur Liste.
        var p = i - 1
        while p >= 0, kinds[p] == .blank { p -= 1 }
        if p >= 0, kinds[p] == .prose, lines[p].trimmingCharacters(in: .whitespaces).hasSuffix(":") { hide[p] = true }
        any = true
      }
      i = j
    }
    return any ? hide : nil
  }

  private static func classify(_ lines: [String]) -> [LineKind] {
    var kinds = lines.map { line -> LineKind in
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.isEmpty { return .blank }
      if AgentMarkdown.listItem(t.replacingOccurrences(of: "• ", with: "- ")) != nil || t.hasPrefix("• ") { return .listy }
      if t.contains("|") { return .listy }
      if line.first == " " || line.first == "\t" { return .cont }
      return .prose
    }
    // Tabellenkopf und -trennzeile gehören zur Tabelle, passen aber nie zu einer Zeile.
    for i in lines.indices where kinds[i] == .listy && i + 1 < lines.count {
      let t = lines[i].trimmingCharacters(in: .whitespaces)
      if t.contains("|"), let h = AgentMarkdown.splitRow(t), AgentMarkdown.isSeparatorRow(lines[i + 1], columns: h.count) {
        kinds[i] = .tableHead; kinds[i + 1] = .tableSep
      }
    }
    // Zwischenüberschrift („**Do 14. Mai**“, „Donnerstag:“, „## Heute“): kurz, kein Satz, direkt vor Listenzeilen.
    for i in lines.indices where kinds[i] == .prose {
      let raw = lines[i].trimmingCharacters(in: .whitespaces)
      let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: "*_# :").union(.whitespaces))
      let marked = raw.hasPrefix("**") || raw.hasPrefix("#") || raw.hasSuffix(":") || raw.hasPrefix("__")
      guard !t.isEmpty, t.count <= 40, marked || startsWithDay(t), !"?!.".contains(t.last!) else { continue }
      var n = i + 1
      while n < lines.count, kinds[n] == .blank { n += 1 }
      if n < lines.count, kinds[n] == .listy || kinds[n] == .tableHead { kinds[i] = .head }
    }
    // Eine Fortsetzungszeile ohne Listenzeile davor ist Fließtext.
    for i in lines.indices where kinds[i] == .cont {
      var p = i - 1
      while p >= 0, kinds[p] == .cont { p -= 1 }
      if p < 0 || kinds[p] != .listy { kinds[i] = .prose }
    }
    return kinds
  }

  private static func startsWithDay(_ t: String) -> Bool {
    t.range(of: #"^(Mo|Di|Mi|Do|Fr|Sa|So|Montag|Dienstag|Mittwoch|Donnerstag|Freitag|Samstag|Sonntag|Heute|Morgen|Übermorgen|Gestern)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
  }

  private static func matches(_ line: String, events: [Event], tasks: [Task]) -> Bool {
    let lower = line.lowercased()
    let norm = normalizeText(line)
    for e in events where titleMatches(e.title, in: norm, strict: false) {
      if e.allDay {
        if lower.contains("ganztägig") || lower.contains("ganztag") || !hasClock(lower) { return true }
      } else if hasTime(lower, e.time) { return true }
    }
    for t in tasks where titleMatches(t.title, in: norm, strict: true) { return true }
    return false
  }

  /// „10:00“, „10.00“ oder „10 Uhr“ (nur bei voller Stunde) steht in der Zeile.
  private static func hasTime(_ lower: String, _ time: String) -> Bool {
    guard time.count == 5 else { return false }
    let hh = String(time.prefix(2)), mm = String(time.suffix(2))
    let h = hh.hasPrefix("0") ? String(hh.dropFirst()) : hh
    var forms = ["\(hh):\(mm)", "\(hh).\(mm)", "\(h):\(mm)"]
    if mm == "00" { forms += ["\(h) uhr", "\(hh) uhr"] }
    return forms.contains { f in
      var from = lower.startIndex
      while let r = lower.range(of: f, range: from..<lower.endIndex) {
        let before = r.lowerBound == lower.startIndex ? nil : lower[lower.index(before: r.lowerBound)]
        let after = r.upperBound == lower.endIndex ? nil : lower[r.upperBound]
        if !(before?.isNumber ?? false), !(after?.isNumber ?? false) || f.hasSuffix("uhr") { return true }
        from = r.upperBound
      }
      return false
    }
  }

  private static func hasClock(_ lower: String) -> Bool {
    lower.range(of: #"\b\d{1,2}[:.]\d{2}\b|\b\d{1,2} uhr"#, options: .regularExpression) != nil
  }

  /// Kleinbuchstaben, ohne Akzente, ohne Auszeichnung und Satzzeichen, einzelne Leerzeichen.
  static func normalizeText(_ s: String) -> String {
    let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE"))
    let mapped = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
    return String(mapped).split(separator: " ").joined(separator: " ")
  }

  /// Titel steht ganz in der Zeile oder (nicht streng) mindestens 75 % seiner Wörter.
  private static func titleMatches(_ title: String, in normLine: String, strict: Bool) -> Bool {
    let t = normalizeText(title)
    guard !t.isEmpty else { return false }
    if normLine.contains(t) { return true }
    let words = t.split(separator: " ").map(String.init).filter { $0.count >= 3 }
    guard !words.isEmpty else { return false }
    let lineWords = Set(normLine.split(separator: " ").map(String.init))
    let hit = words.filter { lineWords.contains($0) }.count
    return Double(hit) / Double(words.count) >= (strict ? 0.9 : 0.75)
  }
}
