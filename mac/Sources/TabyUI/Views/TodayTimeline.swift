// Reine Logik der Heute-Seite (Konzept 3c, Zeitleiste ruhiger): was in welcher Reihenfolge steht.
// Keine Ansicht und keine Uhr; `now` kommt von außen (Clock bzw. Umgebung), alle Zeiten sind lokale ISO-Strings.
import Foundation
import TabyCore

enum TodayTimeline {
  /// Wo ein Termin zur Jetzt-Zeit steht.
  enum Rel: Equatable { case past, current, next, later }

  enum Entry: Equatable, Identifiable {
    case event(CalendarEvent, Rel)
    case task(TabyTask, time: String)
    case now(String)
    case workStart(String)
    case workEnd(String)

    var id: String {
      switch self {
      case .event(let e, _): "e-\(e.id)"
      case .task(let t, _): "t-\(t.id)"
      case .now: "now"
      case .workStart: "work-start"
      case .workEnd: "work-end"
      }
    }

    /// "HH:mm" für die Zeitspalte.
    var time: String {
      switch self {
      case .event(let e, _): TodayLogic.clock(e.start)
      case .task(_, let t): t
      case .now(let t), .workStart(let t), .workEnd(let t): t
      }
    }

    /// Sortierrang bei gleicher Minute: Beginn, dann Jetzt-Linie und Einträge, dann Feierabend.
    fileprivate var order: Int {
      switch self {
      case .workStart: 0
      case .now, .event, .task: 1
      case .workEnd: 2
      }
    }
  }

  struct Model: Equatable {
    var lead: String
    var summary: String
    var showsBriefing: Bool
    var allDay: [CalendarEvent]
    /// Überfällige offene Aufgaben (hinter „● N überfällig ›“).
    var overdue: [TabyTask]
    /// Vergangenes (hinter „Vorbei · N ›“); leer, solange kein Termin vorbei ist.
    var past: [Entry]
    var pastEvents: Int
    /// Ab jetzt: Jetzt-Linie, Termine, Aufgaben mit Uhrzeit, Feierabend – nach Zeit sortiert.
    var entries: [Entry]
    /// Aufgaben ohne Uhrzeit („Ohne Uhrzeit“).
    var loose: [TabyTask]
    var isEmpty: Bool
    var isFreeDay: Bool
  }

  /// Das Briefing steht nur am Morgen (vor 12:00) und nur, solange es heute nicht gehört oder gelesen wurde.
  static func showsBriefing(now: String, doneOn: String) -> Bool {
    doneOn != LocalTime.datePart(now) && String(now.dropFirst(11).prefix(5)) < morningEnds
  }
  static let morningEnds = "12:00"

  /// Tag, den die Seite als erledigt vermerkt, wenn das Briefing zu Ende gehört oder gelesen wurde.
  static func doneDay(now: String) -> String { LocalTime.datePart(now) }

  /// `areaName`: ein Bereich ist gewählt (Plan Y); die Zählzeile spricht dann nur von ihm („Bei Arbeit: noch 3 Termine …“).
  /// Der Filter selbst passiert vorher auf dem Überblick (`TodayAreaLogic.filter`).
  static func build(overview o: Overview, settings: TabySettings, now: String, briefingDoneOn: String,
                    areaName: String? = nil) -> Model {
    let today = LocalTime.datePart(now)
    let nowClock = String(now.dropFirst(11).prefix(5))
    let freeHint = FreeDayLogic.offWorkHint(settings: settings, now: now)
    // An freien Tagen gibt es weder Arbeitsbeginn noch Feierabend.
    let hours = freeHint == nil ? WorkWeek.hours(settings, date: today) : nil

    // Abgelehnte Einladungen stehen nicht im Tag.
    let shown = o.eventsToday.filter { $0.declined != true }
    let timed = shown.filter { !$0.allDay }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    let nextStart = timed.first(where: { $0.start > now })?.start
    func rel(_ e: CalendarEvent) -> Rel {
      if let end = e.end { if end <= now { return .past } } else if e.start < now { return .past }
      if e.start <= now { return .current }
      return e.start == nextStart ? .next : .later
    }

    let open = o.overdueTasks + o.todayTasks
    func clock(_ t: TabyTask) -> String? {
      guard let due = t.due, due.count >= 16, due.contains("T") else { return nil }
      return String(due.dropFirst(11).prefix(5))
    }
    let overdueIds = Set(o.overdueTasks.map(\.id))
    let timedTasks = o.todayTasks.filter { clock($0) != nil && !overdueIds.contains($0.id) }

    var all: [Entry] = []
    if let h = hours { all.append(.workStart(h.start)) }
    all.append(.now(nowClock))
    all += timed.map { .event($0, rel($0)) }
    all += timedTasks.map { .task($0, time: clock($0) ?? "") }
    if let h = hours { all.append(.workEnd(h.end)) }
    // Stabil nach Zeit, dann Rang (wie das Mockup: Jetzt-Linie vor gleichzeitigen Terminen).
    let sorted = all.enumerated().sorted {
      ($0.element.time, $0.element.order, $0.offset) < ($1.element.time, $1.element.order, $1.offset)
    }.map(\.element)

    func isPast(_ e: Entry) -> Bool {
      switch e {
      case .event(_, let r): r == .past
      case .task(let t, let time): t.done && time < nowClock
      case .workStart(let t), .workEnd(let t): t <= nowClock
      case .now: false
      }
    }
    let pastEvents = sorted.filter { if case .event(_, .past) = $0 { true } else { false } }.count
    // Ohne vergangenen Termin gibt es keine „Vorbei“-Zeile; Arbeitsbeginn und Feierabend erscheinen dann nicht.
    let past = pastEvents > 0 ? sorted.filter(isPast) : []
    let entries = sorted.filter { !isPast($0) }

    let eventsLeft = timed.filter { rel($0) != .past }.count
    let loose = o.todayTasks.filter { clock($0) == nil && !overdueIds.contains($0.id) }
    let isEmpty = shown.isEmpty && open.isEmpty

    return Model(
      lead: TodayLogic.greeting(now: now) + ".",
      summary: areaSummary(summary(eventsLeft: eventsLeft, openTasks: open.count, untilEnd: untilWorkEnd(hours: hours, now: now),
                                   freeHint: freeHint, empty: isEmpty), area: freeHint == nil ? areaName : nil),
      showsBriefing: showsBriefing(now: now, doneOn: briefingDoneOn),
      allDay: shown.filter(\.allDay),
      overdue: o.overdueTasks, past: past, pastEvents: pastEvents, entries: entries, loose: loose,
      isEmpty: isEmpty, isFreeDay: freeHint != nil)
  }

  /// „Noch 3 Termine“ → „Bei Arbeit: noch 3 Termine“.
  static func areaSummary(_ text: String, area: String?) -> String {
    guard let area else { return text }
    return "Bei \(area): " + text.prefix(1).lowercased() + text.dropFirst()
  }

  /// Restzeit bis Feierabend ("6 Std. 10 Min"); nil nach Feierabend, an freien Tagen oder ohne Arbeitszeit.
  static func untilWorkEnd(hours: (start: String, end: String)?, now: String) -> String? {
    guard let h = hours else { return nil }
    let nowMin = minutes(String(now.dropFirst(11).prefix(5)))
    let left = minutes(h.end) - nowMin
    return left > 0 ? duration(left) : nil
  }

  static func summary(eventsLeft: Int, openTasks: Int, untilEnd: String?, freeHint: String?, empty: Bool) -> String {
    if let freeHint { return freeHint }
    let tail = untilEnd.map { " · \($0) bis Feierabend" } ?? ""
    if empty { return "Nichts geplant" + tail }
    var parts: [String] = []
    if eventsLeft > 0 { parts.append(TodayLogic.count(eventsLeft, "Termin", "Termine")) }
    if openTasks > 0 { parts.append(TodayLogic.count(openTasks, "Aufgabe", "Aufgaben")) }
    if parts.isEmpty { return "Alles erledigt" + tail }
    return "Noch " + parts.joined(separator: " und ") + tail
  }

  /// "HH:mm" → Minuten seit Mitternacht.
  static func minutes(_ hhmm: String) -> Int {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    return p.count == 2 ? p[0] * 60 + p[1] : 0
  }

  /// 45 → "45 Min", 60 → "1 Std.", 370 → "6 Std. 10 Min".
  static func duration(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) Min" }
    return "\(minutes / 60) Std." + (minutes % 60 > 0 ? " \(minutes % 60) Min" : "")
  }

  /// Dauer eines Termins in Minuten, nil ohne Ende.
  static func eventMinutes(_ e: CalendarEvent) -> Int? {
    guard !e.allDay, let end = e.end, end.count >= 16, e.start.count >= 16 else { return nil }
    let d = minutes(TodayLogic.clock(end)) - minutes(TodayLogic.clock(e.start))
    return d > 0 ? d : nil
  }

  /// Ort/Link-Zeile nur für laufenden und nächsten Termin: "Teams-Link" aus den Notizen (der Kern kennt keinen Ort).
  static func linkLabel(_ e: CalendarEvent) -> String? {
    guard let url = MeetingCompanion.extractLink(e.notes) else { return nil }
    let u = url.lowercased()
    if u.contains("teams") { return "Teams-Link" }
    if u.contains("zoom") { return "Zoom-Link" }
    if u.contains("meet.google") { return "Meet-Link" }
    return "Link"
  }

  /// Zweite Spalte: "bis 12:30 · Teams-Link" (läuft), "in 25 Min · Teams-Link" (nächster); sonst nil.
  static func eventMeta(_ e: CalendarEvent, rel: Rel, now: String) -> String? {
    var parts: [String] = []
    switch rel {
    case .current: if let end = e.end { parts.append("bis " + TodayLogic.clock(end)) } else { parts.append("läuft") }
    case .next: parts.append("in " + duration(max(1, minutes(TodayLogic.clock(e.start)) - minutes(String(now.dropFirst(11).prefix(5))))))
    case .past, .later: return nil
    }
    if let l = linkLabel(e) { parts.append(l) }
    return parts.joined(separator: " · ")
  }
}
