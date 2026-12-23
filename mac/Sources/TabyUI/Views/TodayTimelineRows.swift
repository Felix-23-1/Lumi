// Zeilen des Ablaufs auf „Heute“ (Konzept 3c): Zeit-Spalte, Punkt oder Ring, Titel, leise Zusatzangaben.
// Dauer, „Fokus“ und „Mitschreiben“ erscheinen beim Darüberfahren und bei Tastaturfokus; für VoiceOver stehen sie als
// Aktionen an der Zeile, und das Kontextmenü bietet dieselben Einträge.
import SwiftUI
import TabyCore

private enum RowFocus: Hashable { case row, extra }

/// Eine Zeile (42 pt): `lead` steht immer, `extra` nur bei Hover oder Fokus. Für VoiceOver ist die Zeile ein Element
/// mit `label`; Aktionen hängt der Aufrufer an.
private struct TodayRow<Lead: View, Extra: View>: View {
  let label: String
  @ViewBuilder var lead: () -> Lead
  @ViewBuilder var extra: (FocusState<RowFocus?>.Binding) -> Extra
  @State private var hover = false
  @FocusState private var focus: RowFocus?
  @Environment(\.tabySnapshot) private var snapshot
  var forceShown = false

  var body: some View {
    let shown = hover || focus != nil || forceShown
    RuhigRow(minHeight: 42) {
      lead()
      // Nur bei Hover oder Fokus im Layout, damit die Zeile sonst Platz für Titel und Angaben hat.
      if shown {
        HStack(spacing: 4) { extra($focus) }
          .lineLimit(1).fixedSize()
          .transition(.opacity)
      }
    }
    .calm(value: shown)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
      .fill(Theme.accent.opacity(focus == .row ? 0.12 : 0)).padding(.horizontal, -10))
    .onHover { hover = $0 }
    .focusable()
    .focused($focus, equals: .row)
    .focusEffectDisabled()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
  }
}

extension TodayView {
  // MARK: Bereich (Plan Y): Streifen links und Label rechts nur in „Alle“ mit mindestens zwei Bereichen

  private func slotOf(_ area: String) -> Int? { state.settings.taskCategories.first { $0.id == area }?.colorSlot }

  private func areaId(_ e: CalendarEvent) -> String { TodayAreaLogic.areaId(e, settings: state.settings) }
  private func areaId(_ t: TabyTask) -> String { TodayAreaLogic.areaId(t, defs: state.settings.taskCategories) }

  /// Streifen am linken Rand der Zeile; die Zeile rückt dafür um 8 pt ein (nur in „Alle“ mit mindestens zwei Bereichen).
  private func striped<V: View>(_ view: V, _ area: String, _ ctx: TodayAreaLogic.Context) -> some View {
    view.padding(.leading, ctx.marks ? 8 : 0).background(alignment: .leading) {
      if ctx.marks { AreaStripe(slot: slotOf(area)) }
    }
  }

  /// Textlabel in der Meta („Arbeit“); schmal entfällt es, der Punkt im Umschalter genügt.
  @ViewBuilder private func areaLabel(_ area: String, _ ctx: TodayAreaLogic.Context) -> some View {
    if ctx.marks && areaWidth >= 520 {
      Text(TodayAreaLogic.name(area, defs: state.settings.taskCategories))
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
    }
  }

  private func spokenArea(_ area: String, _ ctx: TodayAreaLogic.Context) -> String {
    ctx.marks ? TodayAreaLogic.name(area, defs: state.settings.taskCategories) + ": " : ""
  }

  // MARK: Bausteine

  private func timeColumn(_ text: String, tone: Color = Theme.tertiary) -> some View {
    Text(text).font(.system(size: 12)).monospacedDigit().foregroundStyle(tone)
      .frame(width: 46, alignment: .leading)
  }

  private func iconColumn<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    content().frame(width: 22, height: 22)
  }

  private var eventDot: some View {
    Circle().fill(Theme.tertiary.opacity(0.7)).frame(width: 6, height: 6).accessibilityHidden(true)
  }

  /// Einklappbarer Balken mit Zähler und Pfeil: „Überfällig 2“, „Vorbei 1“ (Gruppenfarbe, themes.html).
  private func quietLine(_ title: String, count: Int, kind: BandKind, label: String, open: Binding<Bool>) -> some View {
    Button { withAnimation(Theme.spring) { open.wrappedValue.toggle() } } label: {
      RuhigBand(text: title, kind: kind, count: count, folded: !open.wrappedValue)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.top, 8)
    .padding(.bottom, 4)
    .accessibilityLabel(label)
    .accessibilityValue(open.wrappedValue ? "ausgeklappt" : "eingeklappt")
    .accessibilityHint("Zeigt oder verbirgt die Einträge")
  }

  // MARK: Überfällig

  func overdueBlock(_ tasks: [TabyTask], _ ctx: TodayAreaLogic.Context) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      quietLine("Überfällig", count: tasks.count, kind: .overdue, label: "\(tasks.count) überfällig", open: $overdueOpen)
      if overdueOpen {
        ForEach(tasks) { taskRow($0, time: nil, overdue: true, ctx).transition(.ruhigFold) }
      }
    }
  }

  // MARK: Ablauf

  func timelineView(_ tl: TodayTimeline.Model, _ ctx: TodayAreaLogic.Context) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if !tl.past.isEmpty || tl.pastEvents > 0 {
        quietLine("Vorbei", count: tl.pastEvents, kind: .none, label: "Vorbei · \(tl.pastEvents)", open: $pastOpen)
        if pastOpen {
          ForEach(tl.past) { entryView($0, ctx) }.padding(.bottom, 6)
        }
      }
      ForEach(tl.allDay) { allDayRow($0, ctx) }
      ForEach(tl.entries) { entryView($0, ctx) }
    }
  }

  @ViewBuilder private func entryView(_ e: TodayTimeline.Entry, _ ctx: TodayAreaLogic.Context) -> some View {
    switch e {
    case .event(let ev, let rel): eventRow(ev, rel: rel, ctx)
    case .task(let t, let time): taskRow(t, time: time, overdue: false, ctx).transition(.ruhigFold)
    case .now(let t): nowLine(t)
    case .workStart(let t): markRow(t, "Arbeitsbeginn")
    case .workEnd(let t): markRow(t, "Feierabend")
    }
  }

  private func markRow(_ time: String, _ label: String) -> some View {
    HStack(spacing: 12) {
      timeColumn(time)
      Color.clear.frame(width: 22, height: 22)
      Text(label).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      Spacer(minLength: 0)
    }
    .frame(minHeight: 36)
    .accessibilityElement(children: .combine)
  }

  /// Balken „JETZT · 11:20 ⏱ Fokus 25 Min“ in der Heute-Farbe; läuft ein Fokus, steht seine Zeile darunter.
  private func nowLine(_ time: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigBand(text: "Jetzt · \(time)", kind: .today) {
        if state.focus == nil {
          Button { startFocus(nil) } label: {
            Label("Fokus \(state.settings.focusMinutes) Min", systemImage: "timer").lineLimit(1)
              .font(.system(size: 12, weight: .semibold))
          }
          .buttonStyle(.plain)
          .help("Fokus starten, \(state.settings.focusMinutes) Minuten")
        }
      }
      .padding(.vertical, 7)
      .accessibilityElement(children: .contain)
      if let f = state.focus { RunningFocusRow(focus: f).padding(.leading, 66) }
    }
  }

  // MARK: Termine

  private func allDayRow(_ e: CalendarEvent, _ ctx: TodayAreaLogic.Context) -> some View {
    let area = areaId(e)
    return striped(HStack(spacing: 12) {
      timeColumn("")
      iconColumn { eventDot }
      Text(e.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
      Spacer(minLength: 8)
      RuhigMeta(text: "ganztägig", tone: Theme.tertiary)
      areaLabel(area, ctx)
    }
    .frame(minHeight: 42), area, ctx)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(spokenArea(area, ctx) + e.title + ", ganztägig")
  }

  private func eventRow(_ e: CalendarEvent, rel: TodayTimeline.Rel, _ ctx: TodayAreaLogic.Context) -> some View {
    let area = areaId(e)
    let partner = ctx.partners[e.id].map { "Überschneidet sich mit \($0)" }
    let past = rel == .past
    let meta = TodayTimeline.eventMeta(e, rel: rel, now: now)
    let minutes = TodayTimeline.eventMinutes(e)
    let canRecord = rel == .current || rel == .next
    let clock = TodayLogic.clock(e.start)
    let label = spokenArea(area, ctx) + [clock, e.title, meta, partner, minutes.map(TodayTimeline.duration)]
      .compactMap { $0 }.joined(separator: ", ")
    return striped(TodayRow(label: label) {
      timeColumn(clock)
      iconColumn { eventDot }
      Text(e.title).font(.system(size: 13)).foregroundStyle(past ? Theme.tertiary : Theme.text).lineLimit(1)
        .layoutPriority(1)
      Spacer(minLength: 8)
      if let meta { RuhigMeta(text: meta, tone: Theme.secondary) }
      if let partner { RuhigMeta(text: partner, dot: .warn, tone: Theme.secondary) }
      areaLabel(area, ctx)
    } extra: { f in
      if meta == nil, let minutes {
        Text(TodayTimeline.duration(minutes)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      if canRecord {
        Button("Mitschreiben") { startMeeting(e, listen: true) }
          .buttonStyle(RuhigLinkStyle())
          .focused(f, equals: .extra)
          .help("Meeting mitschreiben (Aufnahme als Text, lokal, nach Zustimmung aller)")
      }
    }, area, ctx)
    .accessibilityAction(named: "Meeting mitschreiben") { if canRecord { startMeeting(e, listen: true) } }
    .accessibilityAction(named: "Meeting vorbereiten") { startMeeting(e, listen: false) }
    .contextMenu {
      if let minutes { Text("Dauer: \(TodayTimeline.duration(minutes))") }
      Button("Mitschreiben") { startMeeting(e, listen: true) }
      Button("Vorbereiten") { startMeeting(e, listen: false) }
      areaMenu(e, area)
    }
  }

  /// „Bereich: …“ je Termin (Ausnahme, gilt für die ganze Serie); „Wie der Kalender“ nimmt die Ausnahme zurück.
  @ViewBuilder private func areaMenu(_ e: CalendarEvent, _ current: String) -> some View {
    let s = state.settings
    if s.showAreasInToday {
      Menu("Bereich (ganze Serie)") {
        ForEach(s.taskCategories) { d in
          Button { setArea(e, d.id) } label: { Text(current == d.id ? "✓ \(d.name)" : d.name) }
        }
        Button { setArea(e, "") } label: { Text(current == TodayAreaLogic.none ? "✓ Ohne Bereich" : "Ohne Bereich") }
        if s.eventCategoryOverrides[EventCategoryLogic.seriesKey(e.id)] != nil || s.eventCategoryOverrides[e.id] != nil {
          Divider()
          Button("Wie der Kalender") { setArea(e, nil) }
        }
      }
    }
  }

  /// nil nimmt die Ausnahme zurück, "" = bewusst ohne Bereich.
  private func setArea(_ e: CalendarEvent, _ category: String?) {
    var map = state.settings.eventCategoryOverrides
    let key = EventCategoryLogic.seriesKey(e.id)
    map[e.id] = nil
    map[key] = category
    Task {
      _ = await model.services.updateSettings(SettingsPatch(eventCategoryOverrides: map), apiKey: nil)
      await model.refresh()
    }
  }

  // MARK: Aufgaben

  func taskRow(_ t: TabyTask, time: String?, overdue: Bool, _ ctx: TodayAreaLogic.Context) -> some View {
    let area = areaId(t)
    let done = completing.contains(t.id)
    let live = state.focus?.taskId == t.id
    // „seit Fr.“ – kurz, damit der Titel Platz behält.
    let chip = overdue ? t.due.map { "seit " + (GermanDate.short(LocalTime.datePart($0)).split(separator: " ").first.map(String.init) ?? "") } : nil
    let minutes = t.minutes
    let canFocus = !live && !done
    let label = [t.title, time, chip, minutes.map(TodayTimeline.duration), live ? "Fokus läuft" : nil]
      .compactMap { $0 }.joined(separator: ", ")
    return striped(TodayRow(label: spokenArea(area, ctx) + "Aufgabe: " + label) {
      timeColumn(time ?? "")
      RuhigRing(checked: done) { complete(t) }
      RuhigStrikeText(text: t.title, struck: done)
        .frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
      if live { RuhigMeta(text: "Fokus läuft", dot: .accent, tone: Theme.secondary).fixedSize() }
      if let chip { RuhigMeta(text: chip, dot: .warn, tone: Theme.secondary).fixedSize() }
      areaLabel(area, ctx)
    } extra: { f in
      if let minutes { Text(TodayTimeline.duration(minutes)).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
      if canFocus {
        Button("Fokus") { startFocus(t.id) }
          .buttonStyle(RuhigLinkStyle(muted: true))
          .focused(f, equals: .extra)
          .help("Fokus für diese Aufgabe starten")
      }
    }, area, ctx)
    .onKeyPress(.return) { complete(t); return .handled }
    .accessibilityAction { complete(t) }
    .accessibilityAction(named: "Fokus starten") { if canFocus { startFocus(t.id) } }
    .contextMenu {
      if let minutes { Text("Dauer: \(TodayTimeline.duration(minutes))") }
      Button("Abhaken") { complete(t) }
      if canFocus { Button("Fokus starten") { startFocus(t.id) } }
      Button("In Aufgaben öffnen") { model.onOpenTab?(.tasks) }
    }
  }

  func looseBlock(_ tasks: [TabyTask], _ ctx: TodayAreaLogic.Context) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      RuhigBand(text: "Ohne Uhrzeit", kind: .none, count: tasks.count)
      ForEach(tasks) { taskRow($0, time: nil, overdue: false, ctx).transition(.ruhigFold) }
    }
  }

  // MARK: Leerer Tag

  var emptyBlock: some View {
    VStack(spacing: 10) {
      EmptyState(symbol: "sun.max", title: "Alles frei für heute",
                 subtitle: "Keine Aufgaben oder Termine offen. Genieß den Tag!")
      HStack(spacing: 8) {
        Button("Aufgabe anlegen") {
          TasksView.focusInputOnAppear = true
          model.onOpenTab?(.tasks)
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Lumi fragen") { model.onOpenTab?(.chat) }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 18)
  }
}
