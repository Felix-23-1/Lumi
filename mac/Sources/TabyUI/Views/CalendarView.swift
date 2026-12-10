// Reiter "Kalender": Agenda (heute / 7 Tage) aus allen aktiven Quellen,
// farbig je Quelle; Termin anlegen. Bei Konflikt wird nichts gespeichert,
// die Warnung nennt Titel und Zeit; erst "Trotzdem speichern" sendet mit
// allowConflict (Szenario A).
import SwiftUI
import TabyCore

struct CalendarView: View {
  let state: AppState
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv

  enum Range: Int, CaseIterable { case today = 1, week = 7, overview = 0 }
  enum DayChoice: Equatable { case today, tomorrow, custom }

  @State private var range: Range = .week
  @State private var events: [CalendarEvent]?
  @State private var showForm: Bool
  @State private var title = ""
  @State private var day: DayChoice = .today
  @State private var pickedDate = Date()
  @State private var pickedTime: Date
  @State private var duration: CalendarLogic.Duration = .h1
  @State private var outcome: ViewActions.EventOutcome?
  @State private var formError: String?
  @State private var saving = false
  @State private var refreshing = false
  @State private var showOptions = false
  /// Mit „Ignorieren“ weggeschickte Überschneidungen (nur diese Ansicht).
  @State private var ignored: Set<String> = []
  /// Übersicht: erster Tag des gezeigten Monats ("yyyy-MM-01"), leer = aktueller Monat.
  @State private var month = ""
  /// Übersicht: gewählter Tag ("yyyy-MM-dd"), leer = heute.
  @State private var pickedDay = ""

  init(state: AppState, showForm: Bool = false, outcome: ViewActions.EventOutcome? = nil, title: String = "",
       initialRange: Range = .week) {
    self.state = state
    _range = State(initialValue: initialRange)
    _showForm = State(initialValue: showForm || outcome != nil)
    _outcome = State(initialValue: outcome)
    _title = State(initialValue: title)
    var c = DateComponents()
    c.hour = 10; c.minute = 0
    _pickedTime = State(initialValue: LocalTime.calendar.date(from: c) ?? Date())
  }

  private var now: String { NowResolver.now(nowEnv) }
  private var isConflict: Bool { if case .conflict = outcome { return true }; return false }
  private var today: String { LocalTime.datePart(now) }
  private var rangeEnd: String { GermanDate.addDays(today, range.rawValue) }
  private var monthStart: String { month.isEmpty ? Self.firstOfMonth(today) : month }
  private var monthEnd: String { Self.shift(monthStart, months: 1) }
  private var dayOnFocus: String { pickedDay.isEmpty ? today : pickedDay }

  /// Geladener Zeitraum: Agenda 1 bzw. 7 Tage. Übersicht: der Monat plus die nächsten 7 Tage (für „Freie Zeit“).
  private var window: (from: String, to: String) {
    guard range == .overview else { return (today, rangeEnd) }
    return (min(monthStart, today), max(monthEnd, GermanDate.addDays(today, 7)))
  }

  private var shownEvents: [CalendarEvent] {
    let source = events ?? (state.overview.eventsToday + state.overview.eventsUpcoming)
    let w = window
    return source.filter { LocalTime.datePart($0.start) >= w.from && LocalTime.datePart($0.start) < w.to }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      // Titel und Zähler stehen im Kopf der Insel; hier nur Segment und leise Knöpfe.
      HStack(spacing: 8) {
        RuhigSeg(items: [(Range.today, "Heute"), (Range.week, "7 Tage"), (Range.overview, "Übersicht")], selected: range) { range = $0 }
        Spacer(minLength: 0)
        if range == .overview {
          Button { showOptions = true } label: { Image(systemName: "slider.horizontal.3") }
            .buttonStyle(RoundIconButtonStyle(size: 26))
            .help("Anzeigen").accessibilityLabel("Anzeigen")
            .popover(isPresented: $showOptions, arrowEdge: .bottom) {
              OverviewShowToggles(hidden: state.settings.overviewHidden, sources: state.calendarSources) { hidden in
                Task {
                  _ = await model.services.updateSettings(SettingsPatch(overviewHidden: hidden), apiKey: nil)
                  await model.refresh()
                }
              }
              .padding(12).frame(width: 260)
            }
        }
        Button { refresh() } label: {
          Image(systemName: "arrow.clockwise")
            .symbolEffect(.variableColor.iterative, isActive: refreshing)
        }
        .buttonStyle(RoundIconButtonStyle(size: 26))
        .disabled(refreshing)
        .help("Aktualisieren")
        .accessibilityLabel("Aktualisieren")
        Button {
          withAnimation(Theme.ease(0.32)) { showForm.toggle(); if !showForm { outcome = nil } }
        } label: { Image(systemName: showForm ? "xmark" : "plus") }
          .buttonStyle(RoundIconButtonStyle(size: 26, filled: !showForm))
          .help(showForm ? "Schließen" : "Termin eintragen")
          .accessibilityLabel(showForm ? "Schließen" : "Termin eintragen")
      }
      if showForm && !isConflict { form.transition(.move(edge: .top).combined(with: .opacity)) }
      outcomeView
      if let msg = CalendarLogic.unreachableMessage(state.overview.unreachableCalendarSources) {
        Banner(symbol: "wifi.exclamationmark", text: msg, tint: Theme.warn)
      }
      CappedScroll(maxHeight: showForm || outcome != nil ? 190 : 400) {
        Group { if range == .overview { overview } else { agenda } }
      }
    }
    .animation(Theme.ease(0.32), value: showForm)
    .animation(Theme.ease(0.32), value: outcome)
    .animation(Theme.ease(0.32), value: range)
    .animation(Theme.ease(0.32), value: shownEvents)
    .task(id: range) { await reload() }
    .onChange(of: state.overview) { _, _ in Task { await reload() } }
    .onChange(of: monthStart) { _, _ in Task { await reload() } }
  }

  /// Erstes Paar sich überschneidender Termine mit Uhrzeit; Prüfung im Code (findConflicts), nicht im Modell.
  private var conflict: (first: CalendarEvent, later: CalendarEvent)? {
    let timed = shownEvents.filter { !$0.allDay && !LocalTime.isDateOnly($0.start) }.sorted { $0.start < $1.start }
    for (i, a) in timed.enumerated() {
      let hits = findConflicts(NewEvent(title: a.title, start: a.start, end: a.end), Array(timed[(i + 1)...]))
        .filter { $0.kind != .tooClose }
      if let c = hits.first, !ignored.contains(a.id + "|" + c.with.id) { return (a, c.with) }
    }
    return nil
  }

  private func reload() async {
    events = await model.services.listEvents(from: window.from, to: window.to)
  }

  /// Holt alle Kalenderquellen neu und lädt danach die Agenda.
  private func refresh() {
    refreshing = true
    Task {
      await model.services.refreshCalendars()
      await reload()
      refreshing = false
    }
  }

  // MARK: Übersicht (Monat + Tag)

  private static let monthTitle: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.dateFormat = "LLLL yyyy"
    return f
  }()

  static func firstOfMonth(_ date: String) -> String { String(LocalTime.datePart(date).prefix(8)) + "01" }

  static func shift(_ monthStart: String, months n: Int) -> String {
    guard let d = LocalTime.parse(monthStart), let r = LocalTime.calendar.date(byAdding: .month, value: n, to: d) else {
      return monthStart
    }
    return LocalTime.formatDate(r)
  }

  /// Raster Mo–So: nil für leere Felder vor dem 1. und nach dem letzten Tag, sonst "yyyy-MM-dd".
  static func grid(monthStart: String) -> [String?] {
    guard let d = LocalTime.parse(monthStart) else { return [] }
    let cal = LocalTime.calendar
    let lead = (cal.component(.weekday, from: d) + 5) % 7  // So = 1 → Mo-first
    let days = cal.range(of: .day, in: .month, for: d)?.count ?? 30
    var cells: [String?] = Array(repeating: nil, count: lead)
    for i in 0..<days { cells.append(GermanDate.addDays(monthStart, i)) }
    while cells.count % 7 != 0 { cells.append(nil) }
    return cells
  }

  @ViewBuilder private var overview: some View {
    // Einmal pro Zeichnen rechnen, nicht in jeder der 35 Zellen (Konfliktprüfung ist n²).
    let hidden = state.settings.overviewHidden
    let all = shownEvents
    let evs = OverviewShow.events(all, hidden: hidden)
    let byDay = Dictionary(grouping: evs) { LocalTime.datePart($0.start) }
    // Aufgaben mit Fälligkeit, nach Tag (Datum oder Zeit; Zeit zählt zum Tag).
    let tasksByDay = Dictionary(grouping: OverviewShow.tasks(state.tasks, hidden: hidden)) { LocalTime.datePart($0.due ?? "") }
    let hit = evs.isEmpty ? nil : conflict
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 6) {
        Text(Self.monthTitle.string(from: LocalTime.parse(monthStart) ?? Date()))
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer(minLength: 0)
        Button("Heute") { month = ""; pickedDay = "" }.buttonStyle(RuhigLinkStyle())
        Button { month = Self.shift(monthStart, months: -1) } label: { Image(systemName: "chevron.left") }
          .buttonStyle(RoundIconButtonStyle(size: 26))
          .help("Vorheriger Monat").accessibilityLabel("Vorheriger Monat")
        Button { month = Self.shift(monthStart, months: 1) } label: { Image(systemName: "chevron.right") }
          .buttonStyle(RoundIconButtonStyle(size: 26))
          .help("Nächster Monat").accessibilityLabel("Nächster Monat")
      }
      monthGrid(byDay: byDay, tasksByDay: tasksByDay, hitDay: hit.map { LocalTime.datePart($0.first.start) })
      // Freie Zeit rechnet mit allen Terminen, auch ausgeblendeten: belegt ist belegt.
      if OverviewShow.shows("free", hidden: hidden) { freeTime(all) }
      dayDetail(byDay: byDay, tasksByDay: tasksByDay, hit: hit)
    }
  }

  private func monthGrid(byDay: [String: [CalendarEvent]], tasksByDay: [String: [TabyTask]], hitDay: String?) -> some View {
    let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
    return LazyVGrid(columns: cols, spacing: 2) {
      ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { d in
        Text(d).font(.system(size: 11)).foregroundStyle(Theme.tertiary).frame(height: 18)
      }
      ForEach(Array(Self.grid(monthStart: monthStart).enumerated()), id: \.offset) { _, cell in
        if let cell { dayCell(cell, evs: byDay[cell] ?? [], tasks: tasksByDay[cell]?.count ?? 0, hit: cell == hitDay) } else { Color.clear.frame(height: 40) }
      }
    }
  }

  /// Tag im Raster: Zahl, bis zu drei Punkte (Termine), Überschneidung in der Warnfarbe.
  private func dayCell(_ day: String, evs: [CalendarEvent], tasks: Int, hit: Bool) -> some View {
    let isToday = day == today
    let number = Int(LocalTime.datePart(day).suffix(2)) ?? 0
    return Button { pickedDay = day } label: {
      VStack(spacing: 3) {
        Text("\(number)").font(.system(size: 13)).monospacedDigit()
          .foregroundStyle(isToday ? Theme.onAccent : Theme.text)
          .frame(width: 24, height: 24)
          .background(Circle().fill(isToday ? Theme.accent : .clear))
        HStack(spacing: 2) {
          ForEach(Array(evs.prefix(3).enumerated()), id: \.offset) { _, e in
            Circle().fill(hit ? Theme.warn : (e.allDay ? Theme.tertiary : Theme.accent)).frame(width: 4, height: 4)
          }
          // Aufgaben: Quadrat in neutraler Farbe, damit sie sich von den Terminen unterscheiden.
          if tasks > 0 { Rectangle().fill(Theme.secondary).frame(width: 4, height: 4) }
        }
        .frame(height: 4)
      }
      .frame(maxWidth: .infinity, minHeight: 40)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(day == dayOnFocus ? Theme.surface3 : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(number). \(evs.count) Termine, \(tasks) Aufgaben")
  }

  /// Bis zu drei freie Stunden in den nächsten 7 Tagen (Code, kein Modell; Puffer aus den Einstellungen).
  @ViewBuilder private func freeTime(_ events: [CalendarEvent]) -> some View {
    let slots = FreeTime.slots(events: events, from: today, to: GermanDate.addDays(today, 7), durationMinutes: 60,
                               bufferMinutes: state.settings.bufferMinutes, now: now).prefix(3)
    if !slots.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        RuhigCap(text: "Freie Zeit diese Woche").padding(.bottom, 6)
        ForEach(Array(slots), id: \.start) { s in
          RuhigRow {
            Text(GermanDate.dayLabel(s.start, today: today)).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            RuhigMeta(text: "\(GermanDate.time(s.start) ?? "")–\(GermanDate.time(s.end) ?? "")")
          }
        }
      }
    }
  }

  /// Termine des gewählten Tages, dazu die Überschneidung, falls sie an diesem Tag liegt.
  @ViewBuilder private func dayDetail(byDay: [String: [CalendarEvent]], tasksByDay: [String: [TabyTask]],
                                      hit: (first: CalendarEvent, later: CalendarEvent)?) -> some View {
    let day = dayOnFocus
    let evs = CalendarLogic.agenda(byDay[day] ?? [], today: today).first?.events ?? []
    let dayTasks = (tasksByDay[day] ?? []).sorted { ($0.due ?? "") < ($1.due ?? "") }
    VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: GermanDate.dayLabel(day, today: today) + " · " + GermanDate.short(day)).padding(.bottom, 6)
      if evs.isEmpty && dayTasks.isEmpty {
        Text("Nichts geplant. Mit + trägst du einen Termin ein.")
          .font(.system(size: 13)).foregroundStyle(Theme.secondary)
      }
      ForEach(evs) { e in
        EventRow(event: e, sources: state.calendarSources, now: now,
                 conflicting: e.id == hit?.first.id || e.id == hit?.later.id, onDeleted: { await reload() })
      }
      if !dayTasks.isEmpty {
        RuhigCap(text: "Aufgaben", count: dayTasks.count).padding(.top, 12).padding(.bottom, 6)
        ForEach(dayTasks) { t in
          RuhigRow {
            Image(systemName: t.done ? "checkmark.circle.fill" : "circle").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            Text(t.title).font(.system(size: 13)).foregroundStyle(t.done ? Theme.tertiary : Theme.text).lineLimit(1)
              .strikethrough(t.done)
            Spacer(minLength: 0)
            if let due = t.due, due.contains("T"), let time = GermanDate.time(due) { RuhigMeta(text: time) }
          }
        }
      }
      if let hit, LocalTime.datePart(hit.first.start) == day {
        conflictNote(hit).padding(.top, 10)
      }
    }
  }

  // MARK: Agenda

  @ViewBuilder private var agenda: some View {
    let days = CalendarLogic.agenda(shownEvents, today: today)
    let hit = conflict
    VStack(alignment: .leading, spacing: 26) {
      if days.isEmpty {
        Text(range == .today ? "Heute keine Termine. Mit + trägst du einen ein." : "Keine Termine in 7 Tagen. Mit + trägst du einen ein.")
          .font(.system(size: 13)).foregroundStyle(Theme.secondary)
      }
      ForEach(days) { d in
        VStack(alignment: .leading, spacing: 0) {
          RuhigCap(text: d.date == today ? "Heute" : (d.label + " · " + GermanDate.short(d.date)))
            .padding(.bottom, 6)
          ForEach(d.events) { e in
            EventRow(event: e, sources: state.calendarSources, now: now,
                     conflicting: e.id == hit?.first.id || e.id == hit?.later.id, onDeleted: { await reload() })
          }
        }
        .transition(.opacity)
      }
      if let hit { conflictNote(hit) }
      if !state.calendarSources.isEmpty { legend }
    }
  }

  /// Satz zur Überschneidung mit „Verschieben“ (primär) und „Ignorieren“.
  private func conflictNote(_ hit: (first: CalendarEvent, later: CalendarEvent)) -> some View {
    let at = GermanDate.time(hit.later.start) ?? hit.later.start
    let target = hit.first.end.flatMap { GermanDate.time($0) }
    return VStack(alignment: .leading, spacing: 14) {
      Text("\(hit.first.title) und \(hit.later.title) überschneiden sich ab \(at). Lumi hat das im Code geprüft, nichts wurde verschoben.")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        if let target, CalendarLogic.canMoveInPlace(hit.later, sources: state.calendarSources) {
          Button("\(hit.later.title) auf \(target)") { moveLater(hit) }
            .buttonStyle(RuhigButtonStyle(primary: true)).disabled(saving)
        }
        Button("Ignorieren") { ignored.insert(hit.first.id + "|" + hit.later.id) }
          .buttonStyle(RuhigButtonStyle())
      }
    }
  }

  /// Der spätere Termin beginnt, wenn der frühere endet. Der Kern versetzt ihn an Ort und Stelle (Teilnehmer, Ort, Serie
  /// bleiben); das Rückgängig-Band erscheint danach von selbst.
  private func moveLater(_ hit: (first: CalendarEvent, later: CalendarEvent)) {
    guard let end = hit.first.end, let newStart = LocalTime.parse(end), let oldStart = LocalTime.parse(hit.later.start) else { return }
    let length = hit.later.end.flatMap(LocalTime.parse).map { $0.timeIntervalSince(oldStart) } ?? 3600
    func text(_ d: Date) -> String { "\(LocalTime.formatDate(d))T\(LocalTime.formatTime(d))" }
    saving = true
    Task {
      let r = await model.services.moveEventInPlace(id: hit.later.id, sourceId: hit.later.sourceId, start: text(newStart),
                                                    end: text(newStart.addingTimeInterval(length)))
      if case .failure(_, let error) = r { outcome = .failed(error) }
      await model.refresh()
      saving = false
      await reload()
    }
  }

  private var legend: some View {
    HStack(spacing: 10) {
      ForEach(Array(Set(state.calendarSources.filter(\.enabled).map(\.kind))).sorted { $0.rawValue < $1.rawValue },
              id: \.self) { k in
        HStack(spacing: 4) {
          Circle().fill(Theme.tertiary.opacity(0.5)).frame(width: 6, height: 6)
          Text(k.germanName).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
      }
      Spacer()
    }
  }

  // MARK: Formular

  private var form: some View {
    VStack(alignment: .leading, spacing: 8) {
      RuhigField(placeholder: "Neuer Termin …", text: $title, icon: "calendar.badge.plus")
        .onSubmit { save(allowConflict: false) }
      HStack(spacing: 6) {
        ChoiceChip(text: "Heute", selected: day == .today) { day = .today }
        ChoiceChip(text: "Morgen", selected: day == .tomorrow) { day = .tomorrow }
        if day == .custom {
          CompactDatePicker(date: $pickedDate)
        } else {
          ChoiceChip(text: "Datum…", symbol: "calendar", selected: false) { day = .custom }
        }
        Spacer(minLength: 0)
        if duration != .allDay {
          HStack(spacing: 4) {
            Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            CompactDatePicker(date: $pickedTime, time: true)
          }
          .transition(.opacity)
        }
      }
      HStack(spacing: 6) {
        ForEach(CalendarLogic.Duration.allCases) { d in
          ChoiceChip(text: d.label, selected: duration == d) { duration = d }
        }
        Spacer(minLength: 0)
        Button("Eintragen") { save(allowConflict: false) }
          .buttonStyle(RuhigButtonStyle(primary: true))
          .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      if let formError { Banner(symbol: "exclamationmark.circle.fill", text: formError, tint: Theme.warn) }
    }
  }

  private var dateValue: String {
    switch day {
    case .today: today
    case .tomorrow: GermanDate.addDays(today, 1)
    case .custom: LocalTime.formatDate(pickedDate)
    }
  }

  @ViewBuilder private var outcomeView: some View {
    switch outcome {
    case .conflict(let message, let pending, let tight):
      let slot = suggestedSlot(pending)
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 6) {
          RuhigDot(kind: .warn)
          // Überschneidung und „zu knapp“ kommen aus der Konflikt-Prüfung im Code (`tight`).
          Text(tight ? "Zu knapp, noch nicht gespeichert" : "Überschneidung, noch nicht gespeichert")
            .font(.system(size: 13)).foregroundStyle(Theme.text)
        }
        Text(message).font(.system(size: 12)).foregroundStyle(Theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
          if let slot {
            Button("Auf \(GermanDate.time(slot.start) ?? slot.start) verschieben") { submit(slot, allowConflict: false) }
              .buttonStyle(RuhigButtonStyle(primary: true)).disabled(saving)
            Button("Trotzdem speichern") { save(allowConflict: true) }
              .buttonStyle(RuhigButtonStyle()).disabled(saving)
          } else {
            Button("Trotzdem speichern") { save(allowConflict: true) }
              .buttonStyle(RuhigButtonStyle(primary: true)).disabled(saving)
          }
          Button("Abbrechen") { outcome = nil }.buttonStyle(RuhigLinkStyle())
          Spacer()
        }
      }
      .transition(.opacity)
    case .saved(let info, let unreachable):
      VStack(alignment: .leading, spacing: 6) {
        Banner(symbol: "checkmark.circle.fill", text: "Termin gespeichert.", tint: Theme.accent)
        if let info { Banner(symbol: "info.circle.fill", text: info, tint: Theme.accent) }
        if let unreachable { Banner(symbol: "wifi.exclamationmark", text: unreachable, tint: Theme.warn) }
      }
      .transition(.opacity)
    case .failed(let msg):
      Banner(symbol: "exclamationmark.circle.fill", text: msg, tint: Theme.warn)
    case nil:
      EmptyView()
    }
  }

  private func save(allowConflict: Bool) {
    formError = nil
    let event: NewEvent
    if allowConflict, case .conflict(_, let pending, _) = outcome {
      event = pending
    } else {
      switch CalendarLogic.makeEvent(title: title, date: dateValue, time: LocalTime.formatTime(pickedTime),
                                     duration: duration) {
      case .success(let e): event = e
      case .failure(let e):
        formError = e.message
        return
      }
    }
    submit(event, allowConflict: allowConflict)
  }

  /// Nächster freier Beginn nach den Terminen, die den neuen stören (Puffer eingerechnet); nil, wenn auch der nicht frei ist.
  private func suggestedSlot(_ pending: NewEvent) -> NewEvent? {
    guard let start = LocalTime.parse(pending.start), !LocalTime.isDateOnly(pending.start) else { return nil }
    let buffer = state.settings.bufferMinutes
    let hits = findConflicts(pending, shownEvents, bufferMinutes: buffer)
    guard let end = hits.compactMap({ $0.with.end.flatMap(LocalTime.parse) }).max() else { return nil }
    let length = pending.end.flatMap(LocalTime.parse).map { $0.timeIntervalSince(start) } ?? 3600
    let from = end.addingTimeInterval(TimeInterval(buffer) * 60)
    func text(_ d: Date) -> String { "\(LocalTime.formatDate(d))T\(LocalTime.formatTime(d))" }
    let moved = NewEvent(title: pending.title, start: text(from), end: text(from.addingTimeInterval(length)), notes: pending.notes)
    return findConflicts(moved, shownEvents, bufferMinutes: buffer).isEmpty ? moved : nil
  }

  private func submit(_ event: NewEvent, allowConflict: Bool) {
    saving = true
    Task {
      let r = await ViewActions.addEvent(model, event, allowConflict: allowConflict, today: today)
      saving = false
      withAnimation(Theme.spring) {
        outcome = r
        if case .saved(let info, let unreachable) = r {
          title = ""
          showForm = false
          if info == nil && unreachable == nil { outcome = .saved(info: nil, unreachable: nil) }
        }
      }
      await reload()
      if case .saved(nil, nil) = r {
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        if case .saved = outcome { withAnimation(Theme.spring) { outcome = nil } }
      }
    }
  }
}

extension CalendarSourceKind {
  /// Kurzname am Termin: verständlich, ohne die Datenwerte zu ändern.
  var chipLabel: String {
    switch self {
    case .local: "Nur in Lumi"
    case .ics: "Abo (nur lesbar)"
    default: germanName
    }
  }
}

struct EventRow: View {
  let event: CalendarEvent
  let sources: [CalendarSourceConfig]
  let now: String
  /// Überschneidet sich mit einem anderen Termin: Warnpunkt in der Meta.
  var conflicting = false
  var onDeleted: () async -> Void = {}
  @EnvironmentObject private var model: AppModel
  @State private var hover = false
  @State private var confirmDelete = false
  @State private var deleting = false
  @State private var deleteError: String?
  @State private var pickNotes = false

  private var noteEntries: [String] { model.state?.settings.meetingNotes ?? [] }
  /// Mitgenommene Notizen dieses Termins (gelöschte fallen weg).
  private var pickedNotes: [Note] {
    let all = model.state?.notes ?? []
    return MeetingNotes.ids(MeetingCompanion.key(event), in: noteEntries).compactMap { id in all.first { $0.id == id } }
  }

  var body: some View {
    let kind = CalendarLogic.kind(of: event.sourceId, sources: sources)
    let picked = pickedNotes
    let past = !event.allDay && (event.end ?? event.start) < now
    VStack(alignment: .leading, spacing: 0) {
      RuhigRow {
        Text(event.allDay || LocalTime.isDateOnly(event.start) ? "ganzt." : (GermanDate.time(event.start) ?? ""))
          .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.secondary)
          .frame(width: 46, alignment: .leading)
        Text(event.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if hover || !picked.isEmpty || pickNotes {
          Button { pickNotes = true } label: {
            HStack(spacing: 3) {
              Image(systemName: "doc.text").font(.system(size: 11))
              if !picked.isEmpty { Text("\(picked.count)").font(.system(size: 11)).monospacedDigit() }
            }
          }
          .buttonStyle(.plain)
          .foregroundStyle(picked.isEmpty ? Theme.tertiary : Theme.secondary)
          .help("Notizen mitnehmen")
          .accessibilityLabel("Notizen mitnehmen, \(picked.count) gewählt")
          .popover(isPresented: $pickNotes, arrowEdge: .trailing) {
            EventNotesPicker(notes: model.state?.notes ?? [], picked: Set(picked.map(\.id))) { toggleNote($0) }
          }
        }
        if event.readOnly {
          Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(Theme.tertiary)
            .help("Nur lesbar").accessibilityLabel("Nur lesbar")
        } else if hover || deleting {
          Button { confirmDelete = true } label: {
            if deleting { ProgressView().controlSize(.small).scaleEffect(0.6) }
            else { Image(systemName: "trash").font(.system(size: 11)) }
          }
          .buttonStyle(.plain)
          .foregroundStyle(Theme.tertiary)
          .disabled(deleting)
          .help("Termin löschen")
          .accessibilityLabel("Termin löschen")
        }
        RuhigMeta(text: metaText(kind), dot: conflicting ? .warn : nil)
          .frame(maxWidth: 200, alignment: .trailing)
      }
      // Mitgenommene Notizen unter dem Termin, eingerückt wie der Titel; Klick öffnet die Notiz.
      ForEach(picked) { n in
        Button { model.focusedNoteId = n.id; model.onOpenTab?(.notes) } label: {
          HStack(spacing: 6) {
            Image(systemName: "doc.text").font(.system(size: 10))
            Text(n.title.isEmpty ? "Ohne Titel" : n.title).font(.system(size: 12)).lineLimit(1)
          }
        }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .padding(.leading, 68)
        .accessibilityLabel("Notiz öffnen: \(n.title)")
      }
      if let deleteError {
        Text(deleteError).font(.system(size: 11)).foregroundStyle(Theme.warn).lineLimit(2)
      }
    }
    .opacity(past ? 0.55 : 1)
    .onHover { hover = $0 }
    .contextMenu {
      Button("Notizen mitnehmen …") { pickNotes = true }
      if !event.readOnly { Button("Termin löschen", role: .destructive) { confirmDelete = true } }
    }
    .accessibilityElement(children: .combine)
    .confirmationDialog("Termin „\(event.title)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Löschen", role: .destructive) { delete() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Das entfernt den Termin aus dem Kalender. Das kann nicht rückgängig gemacht werden.")
    }
  }

  private func toggleNote(_ id: String) {
    let order = MeetingNotes.toggle(id, for: MeetingCompanion.key(event), in: noteEntries)
    Task {
      _ = await model.services.updateSettings(SettingsPatch(meetingNotes: order), apiKey: nil)
      await model.refresh()
    }
  }

  /// „60 Min · Kalender“: Dauer und Quelle.
  private func metaText(_ kind: CalendarSourceKind) -> String {
    guard !event.allDay, let end = event.end, let s = LocalTime.parse(event.start), let e = LocalTime.parse(end),
          e > s else { return kind.chipLabel }
    let m = Int(e.timeIntervalSince(s) / 60)
    return "\(m) Min · \(kind.chipLabel)"
  }

  private func delete() {
    deleting = true
    deleteError = nil
    Task {
      let r = await model.services.deleteEvent(id: event.id, sourceId: event.sourceId)
      deleting = false
      if r.isOk { await onDeleted() } else { deleteError = r.errorMessage }
    }
  }
}

/// Auswahl „Notizen mitnehmen“ am Termin: Suche und Liste mit Haken; jeder Haken speichert sofort.
struct EventNotesPicker: View {
  let notes: [Note]
  let picked: Set<String>
  let onToggle: (String) -> Void
  @State private var query = ""
  @Environment(\.tabySnapshot) private var snapshot

  /// Angehakte zuerst, sonst zuletzt geändert; Termin-Mitschriften (meetingKey) gehören schon zum Termin.
  static func rows(_ notes: [Note], picked: Set<String>, query: String) -> [Note] {
    let q = query.trimmingCharacters(in: .whitespaces).lowercased()
    return notes
      .filter { $0.meetingKey == nil }
      .filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.tags.contains { $0.lowercased().contains(q) } }
      .sorted { (picked.contains($0.id) ? 0 : 1, $1.updatedAt) < (picked.contains($1.id) ? 0 : 1, $0.updatedAt) }
  }

  var body: some View {
    let rows = Self.rows(notes, picked: picked, query: query)
    VStack(alignment: .leading, spacing: 8) {
      Text("Notizen mitnehmen").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
      Text("Erscheinen am Termin und auf der Karte vor dem Termin.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      if !snapshot {
        TextField("Titel oder #Kennzeichen suchen", text: $query)
          .textFieldStyle(.plain).font(.system(size: 12))
          .padding(.horizontal, 8).padding(.vertical, 5)
          .background(Capsule().fill(Theme.capsule))
          .accessibilityLabel("Notiz suchen")
      }
      Divider()
      if rows.isEmpty {
        Text(notes.isEmpty ? "Noch keine Notizen." : "Keine Treffer.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      }
      let list = VStack(alignment: .leading, spacing: 0) {
        ForEach(rows) { n in
          let on = picked.contains(n.id)
          Button { onToggle(n.id) } label: {
            HStack(spacing: 8) {
              Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13)).foregroundStyle(on ? Theme.accent : Theme.tertiary)
              Text(n.title.isEmpty ? "Ohne Titel" : n.title).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
              Spacer(minLength: 0)
            }
            .frame(minHeight: 28).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(on ? .isSelected : [])
        }
      }
      if snapshot { list } else { ScrollView(.vertical, showsIndicators: false) { list }.frame(maxHeight: 240) }
    }
    .padding(12)
    .frame(width: 280)
  }
}
