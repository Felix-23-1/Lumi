// Logik von „Heute nach Bereich“ (Plan Y): Segmente und Zähler des Umschalters, Filter, Konflikt-Einteilung,
// Vorauswahl nach Arbeitszeit, Merken bis zur nächsten Grenze, Fokus-Verknüpfung und Überlauf bei gegebenen Breiten.
// Reine Funktionen: `now` kommt von außen (lokaler ISO-String), nie `Date()`. Der Filter ist nur Anzeige – Konflikt-Prüfung,
// Erinnerungen, Notch-Zähler und Tagesstart sehen immer alles.
import Foundation
import TabyCore

enum TodayAreaLogic {
  /// Auswahl-Kennungen (mit „_“, damit sie nie mit einer Kategorie-Kennung `[a-z0-9-]` zusammenfallen).
  static let all = "_all"
  static let none = "_none"
  static let noneName = "Ohne Bereich"

  // MARK: Zuordnung

  static func areaId(_ t: TabyTask, defs: [TaskCategoryDef]) -> String {
    guard let c = t.category?.rawValue, defs.contains(where: { $0.id == c }) else { return none }
    return c
  }

  static func areaId(_ e: CalendarEvent, settings: TabySettings) -> String {
    EventCategoryLogic.effective(e, settings: settings) ?? none
  }

  /// Termin zu Ende (wie in der Zeitleiste): mit Ende nach dem Ende, ohne Ende nach dem Start; ganztägige nie.
  static func isOver(_ e: CalendarEvent, now: String) -> Bool {
    if e.allDay { return false }
    if let end = e.end { return end <= now }
    return e.start < now
  }

  static func name(_ id: String, defs: [TaskCategoryDef]) -> String {
    id == all ? "Alle" : id == none ? noneName : defs.first { $0.id == id }?.name ?? id
  }

  /// Offene Einträge heute je Bereich: Termine, die noch nicht vorbei sind, plus offene Aufgaben (überfällig zählt).
  static func counts(_ o: Overview, settings: TabySettings, now: String) -> [String: Int] {
    var c: [String: Int] = [:]
    for e in o.eventsToday where e.declined != true && !isOver(e, now: now) { c[areaId(e, settings: settings), default: 0] += 1 }
    for t in o.overdueTasks + o.todayTasks { c[areaId(t, defs: settings.taskCategories), default: 0] += 1 }
    return c
  }

  // MARK: Segmente

  struct Segment: Equatable, Identifiable {
    let id: String
    let name: String
    /// Farbplatz; nil bei „Alle“ und „Ohne Bereich“.
    let slot: Int?
    var count: Int
    var conflict: Bool
    /// ⌥1…⌥9 (Reihenfolge der Bereiche); „Alle“ hat ⌥0.
    var shortcut: Int?
  }

  /// „Alle“, dann die Bereiche in Nutzerreihenfolge (eigene auch bei 0), „Ohne Bereich“ zuletzt – nur mit Inhalt
  /// (oder solange er gewählt ist).
  static func segments(counts: [String: Int], conflictAreas: Set<String>, defs: [TaskCategoryDef], selected: String) -> [Segment] {
    var out = [Segment(id: all, name: "Alle", slot: nil, count: counts.values.reduce(0, +),
                       conflict: !conflictAreas.isEmpty, shortcut: 0)]
    for (i, d) in defs.enumerated() {
      out.append(Segment(id: d.id, name: d.name, slot: d.colorSlot, count: counts[d.id] ?? 0,
                         conflict: conflictAreas.contains(d.id), shortcut: i < 9 ? i + 1 : nil))
    }
    let n = counts[none] ?? 0
    if n > 0 || selected == none {
      out.append(Segment(id: none, name: noneName, slot: nil, count: n, conflict: conflictAreas.contains(none), shortcut: nil))
    }
    return out
  }

  // MARK: Filter (nur Anzeige)

  /// Nur Termine und Aufgaben des Bereichs; alles andere (kommende Tage, Erinnerungen, Konflikte) bleibt unverändert.
  static func filter(_ o: Overview, settings: TabySettings, selection: String) -> Overview {
    guard selection != all else { return o }
    var r = o
    r.eventsToday = o.eventsToday.filter { areaId($0, settings: settings) == selection }
    r.overdueTasks = o.overdueTasks.filter { areaId($0, defs: settings.taskCategories) == selection }
    r.todayTasks = o.todayTasks.filter { areaId($0, defs: settings.taskCategories) == selection }
    return r
  }

  // MARK: Konflikte

  struct ConflictLine: Equatable, Identifiable {
    enum Kind: Equatable {
      /// „Alle“: volle Zeile mit beiden Terminen und Bereichen.
      case full
      /// Beide Termine im gewählten Bereich.
      case within
      /// Berührt den gewählten Bereich: „1 Konflikt mit Privat · Zahnarzt“.
      case touching(otherArea: String, otherTitle: String)
      /// Zwischen zwei anderen Bereichen: leise Zeile ohne Titel.
      case quiet
    }
    let id: String
    let kind: Kind
    let from: String
    let to: String
    let aId: String, aTitle: String, aArea: String
    let bId: String, bTitle: String, bArea: String
  }

  /// Alle überschneidenden Paare des Tages (nicht abgelehnt, mit Uhrzeit, mindestens einer noch nicht vorbei).
  /// Konflikte verschwinden nie durch den Filter: jeder Fall ergibt eine Zeile.
  static func conflictLines(events: [CalendarEvent], settings: TabySettings, now: String, selection: String) -> [ConflictLine] {
    let timed = events.filter { $0.declined != true && !$0.allDay }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    return overlappingPairs(timed).compactMap { a, b in
      guard !(isOver(a, now: now) && isOver(b, now: now)) else { return nil }
      let (aa, ba) = (areaId(a, settings: settings), areaId(b, settings: settings))
      let from = max(a.start, b.start)
      let to = min(a.end ?? a.start, b.end ?? b.start)
      let kind: ConflictLine.Kind
      if selection == all { kind = .full }
      else if aa == selection && ba == selection { kind = .within }
      else if aa == selection { kind = .touching(otherArea: ba, otherTitle: b.title) }
      else if ba == selection { kind = .touching(otherArea: aa, otherTitle: a.title) }
      else { kind = .quiet }
      return ConflictLine(id: "\(a.id)+\(b.id)", kind: kind, from: TodayLogic.clock(from), to: TodayLogic.clock(max(to, from)),
                          aId: a.id, aTitle: a.title, aArea: aa, bId: b.id, bTitle: b.title, bArea: ba)
    }
  }

  /// Bereiche, die an einem Konflikt beteiligt sind (Warnpunkt am Segment).
  static func conflictAreas(_ lines: [ConflictLine]) -> Set<String> {
    Set(lines.flatMap { [$0.aArea, $0.bArea] })
  }

  // MARK: Gesamtzustand für die Ansicht

  struct Context: Equatable {
    var barVisible: Bool
    var selected: String
    var segments: [Segment]
    /// Streifen und Label an den Zeilen: nur in „Alle“ und nur, wenn mindestens zwei Bereiche heute Einträge haben.
    var marks: Bool
    var lines: [ConflictLine]
    /// Bereiche mit offenen Einträgen, die der Filter gerade ausblendet („Ausgeblendet: …“).
    var hidden: [Segment]
    /// Offene Einträge der anderen Bereiche („Anderswo sind noch N Einträge offen“).
    var elsewhere: Int
    /// Termin-Kennung → „Zahnarzt (Privat)“: die eigene Zeile nennt den Konfliktpartner aus einem anderen Bereich.
    var partners: [String: String]

    var selectedSegment: Segment? { segments.first { $0.id == selected } }
  }

  /// `selection` ist die schon aufgelöste Wahl (`resolve`). Ist der Umschalter nicht sichtbar, gilt „Alle“.
  static func context(_ o: Overview, settings: TabySettings, now: String, selection: String) -> Context {
    let defs = settings.taskCategories
    let counts = counts(o, settings: settings, now: now)
    let assigned = counts.keys.contains { $0 != none } || !settings.calendarCategories.isEmpty
      || !settings.eventCategoryOverrides.isEmpty
    let visible = settings.showAreasInToday && assigned
    let sel = visible ? selection : all
    let lines = conflictLines(events: o.eventsToday, settings: settings, now: now, selection: sel)
    var segs = segments(counts: counts, conflictAreas: conflictAreas(lines), defs: defs, selected: sel)
    // Gewählte, aber verschwundene Auswahl (Bereich gelöscht, „Ohne“ leer): zurück auf „Alle“.
    let valid = segs.contains { $0.id == sel } ? sel : all
    if valid != sel { segs = segments(counts: counts, conflictAreas: conflictAreas(lines), defs: defs, selected: valid) }
    let linesForSel = valid == sel ? lines : conflictLines(events: o.eventsToday, settings: settings, now: now, selection: valid)
    let populated = counts.filter { $0.value > 0 }.count
    var partners: [String: String] = [:]
    for l in linesForSel {
      if case .touching(let area, let title) = l.kind {
        partners[l.aArea == valid ? l.aId : l.bId] = "\(title) (\(name(area, defs: defs)))"
      }
    }
    return Context(
      barVisible: visible, selected: valid, segments: segs,
      marks: visible && valid == all && populated >= 2,
      lines: visible ? linesForSel : [],
      hidden: valid == all ? [] : segs.filter { $0.id != valid && $0.id != all && $0.count > 0 },
      elsewhere: valid == all ? 0 : segs.first { $0.id == all }.map { $0.count - (counts[valid] ?? 0) } ?? 0,
      partners: partners)
  }

  // MARK: Vorauswahl, Merken, Grenzen

  /// Wahl des Nutzers (oder des Fokus-Timers) samt Zeitpunkt; im Oberflächen-Zustand, kein Einstellungsvertrag.
  struct Choice: Codable, Equatable {
    var selection: String
    /// false = vom Fokus-Timer gesetzt.
    var manual: Bool
    /// Lokale Zeit der Wahl, für Tageswechsel und Arbeitszeit-Grenzen.
    var at: String
  }

  enum Origin: Equatable { case automatic, manual, focus }

  struct Resolved: Equatable {
    var selection: String
    var origin: Origin
    /// Leise Herkunft neben dem Umschalter („Automatisch · Arbeitszeit bis 17:00“); nil = keine.
    var hint: String?
  }

  /// Arbeitstag innerhalb der Arbeitszeit (kein freier Tag, kein Feiertag): ihr Ende, sonst nil.
  static func workHoursEnd(settings: TabySettings, now: String) -> String? {
    guard FreeDayRules.reason(settings: settings, now: now) == nil,
          let h = WorkWeek.hours(settings, date: LocalTime.datePart(now)) else { return nil }
    let c = TodayLogic.clock(now)
    return c >= h.start && c < h.end ? h.end : nil
  }

  /// Vorauswahl beim Öffnen (6.1): „Immer Alle“, „Nach Arbeitszeit“ (Arbeit nur im Arbeitsfenster eines Arbeitstags, sonst
  /// Alle) und „Zuletzt gewählt“ (ohne Wahl: Alle).
  static func preselection(settings: TabySettings, now: String) -> Resolved {
    if settings.todayAreaMode == .byWorkHours, settings.taskCategories.contains(where: { $0.id == "arbeit" }),
       let end = workHoursEnd(settings: settings, now: now) {
      return Resolved(selection: "arbeit", origin: .automatic, hint: "Automatisch · Arbeitszeit bis \(end)")
    }
    return Resolved(selection: all, origin: .automatic, hint: nil)
  }

  /// Eine Wahl gilt bis zur nächsten Grenze: Mitternacht, in „Nach Arbeitszeit“ zusätzlich Beginn/Ende der Arbeitszeit.
  static func isStillValid(_ c: Choice, settings: TabySettings, now: String) -> Bool {
    guard LocalTime.datePart(c.at) == LocalTime.datePart(now) else { return false }
    guard settings.todayAreaMode == .byWorkHours, let h = WorkWeek.hours(settings, date: LocalTime.datePart(now)) else { return true }
    let (then, current) = (TodayLogic.clock(c.at), TodayLogic.clock(now))
    return ![h.start, h.end].contains { then < $0 && $0 <= current }
  }

  /// Aufgelöste Auswahl. `focusTitle` ist gesetzt, solange ein Fokus läuft (nur dann steht die Herkunft „Fokus“).
  /// Ein Bereich, den es nicht mehr gibt, ergibt „Alle“.
  static func resolve(choice: Choice?, settings: TabySettings, now: String, focusTitle: String? = nil) -> Resolved {
    var r = preselection(settings: settings, now: now)
    if let c = choice, isStillValid(c, settings: settings, now: now) {
      r = Resolved(selection: c.selection, origin: c.manual ? .manual : .focus,
                   hint: !c.manual ? focusTitle.map { $0.isEmpty ? "Fokus-Timer läuft" : "Fokus-Timer läuft · \($0)" } : nil)
    }
    let known = r.selection == all || r.selection == none || settings.taskCategories.contains { $0.id == r.selection }
    return known ? r : Resolved(selection: all, origin: .automatic, hint: nil)
  }

  /// Fokus-Verknüpfung (6.3): beim Start eines Arbeits-Fokus (nicht Pause) springt Heute zum Bereich der Fokus-Aufgabe –
  /// nur wenn der Schalter an ist, die Aufgabe einen Bereich hat und dieser Fokus noch nicht verarbeitet wurde.
  static func choiceForFocus(_ f: FocusSession?, area: String?, seenId: String?, settings: TabySettings, now: String) -> Choice? {
    guard settings.todayAreaFollowsFocus, let f, f.phase == .work, f.id != seenId, let area, area != none else { return nil }
    return Choice(selection: area, manual: false, at: now)
  }

  // MARK: Tastatur

  /// ⌥0 = Alle, ⌥1…⌥9 = n-ter Bereich.
  static func target(forDigit d: Int, in segments: [Segment]) -> String? {
    d == 0 ? all : segments.first { $0.shortcut == d && $0.id != all }?.id
  }

  /// ⌥← / ⌥→: vorheriges/nächstes Segment, zyklisch in der Reihenfolge des Umschalters.
  static func step(from id: String, by delta: Int, in segments: [Segment]) -> String? {
    guard !segments.isEmpty else { return nil }
    let i = segments.firstIndex { $0.id == id } ?? 0
    return segments[((i + delta) % segments.count + segments.count) % segments.count].id
  }

  // MARK: Überlauf

  /// Breiten in Reihenfolge der Segmente (inkl. Abstand). „Alle“ und der gewählte Bereich bleiben immer sichtbar, danach
  /// füllt der längste vordere Teil auf; passt der Rest nicht, werden die hintersten zu „… N“ zusammengefasst.
  /// `moreWidth` = Breite des „…“-Segments.
  static func overflow(ids: [String], widths: [String: CGFloat], available: CGFloat, selected: String,
                       moreWidth: CGFloat) -> (visible: [String], hidden: [String]) {
    func w(_ id: String) -> CGFloat { widths[id] ?? 0 }
    if ids.reduce(0, { $0 + w($1) }) <= available { return (ids, []) }
    let pinned = Set([all, selected])
    var used = ids.filter(pinned.contains).reduce(0) { $0 + w($1) } + moreWidth
    var keep = pinned
    for id in ids where !pinned.contains(id) {
      guard used + w(id) <= available else { break }
      used += w(id)
      keep.insert(id)
    }
    return (ids.filter(keep.contains), ids.filter { !keep.contains($0) })
  }
}
