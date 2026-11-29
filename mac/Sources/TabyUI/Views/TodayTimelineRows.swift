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

  /// Leise Zeile mit Zähler und Pfeil: „● 2 überfällig ›“, „Vorbei · 1 ›“.
  private func quietLine(_ text: String, warn: Bool, open: Binding<Bool>) -> some View {
    Button { withAnimation(Theme.spring) { open.wrappedValue.toggle() } } label: {
      HStack(spacing: 6) {
        if warn { RuhigDot(kind: .warn) }
        Text(text).font(.system(size: 12))
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
          .rotationEffect(.degrees(open.wrappedValue ? 90 : 0))
        Spacer(minLength: 0)
      }
      .foregroundStyle(Theme.tertiary)
      .padding(.leading, 58)
      .frame(height: 30)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(text)
    .accessibilityValue(open.wrappedValue ? "ausgeklappt" : "eingeklappt")
    .accessibilityHint("Zeigt oder verbirgt die Einträge")
  }

  // MARK: Überfällig

  func overdueBlock(_ tasks: [TabyTask]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      quietLine("\(tasks.count) überfällig", warn: true, open: $overdueOpen)
      if overdueOpen {
        ForEach(tasks) { taskRow($0, time: nil, overdue: true).transition(.ruhigFold) }
      }
    }
  }

  // MARK: Ablauf

  func timelineView(_ tl: TodayTimeline.Model) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if !tl.past.isEmpty || tl.pastEvents > 0 {
        quietLine("Vorbei · \(tl.pastEvents)", warn: false, open: $pastOpen)
        if pastOpen {
          ForEach(tl.past) { entryView($0) }.padding(.bottom, 6)
        }
      }
      ForEach(tl.allDay) { allDayRow($0) }
      ForEach(tl.entries) { entryView($0) }
    }
  }

  @ViewBuilder private func entryView(_ e: TodayTimeline.Entry) -> some View {
    switch e {
    case .event(let ev, let rel): eventRow(ev, rel: rel)
    case .task(let t, let time): taskRow(t, time: time, overdue: false).transition(.ruhigFold)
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

  /// „11:20 JETZT ───── ⏱ Fokus 25 Min“; läuft ein Fokus, steht seine Zeile darunter.
  private func nowLine(_ time: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Text(time).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.accent)
          .frame(width: 46, alignment: .leading)
        Text("JETZT").font(.system(size: 11, weight: .semibold)).kerning(0.5).foregroundStyle(Theme.accent)
        Rectangle().fill(Theme.accent.opacity(0.45)).frame(height: 1)
        if state.focus == nil {
          Button { startFocus(nil) } label: {
            Label("Fokus \(state.settings.focusMinutes) Min", systemImage: "timer").lineLimit(1)
          }
          .buttonStyle(RuhigLinkStyle(muted: true))
          .help("Fokus starten, \(state.settings.focusMinutes) Minuten")
        }
      }
      .frame(minHeight: 42)
      .accessibilityElement(children: .contain)
      if let f = state.focus { RunningFocusRow(focus: f).padding(.leading, 66) }
    }
  }

  // MARK: Termine

  private func allDayRow(_ e: CalendarEvent) -> some View {
    HStack(spacing: 12) {
      timeColumn("")
      iconColumn { eventDot }
      Text(e.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
      Spacer(minLength: 8)
      RuhigMeta(text: "ganztägig", tone: Theme.tertiary)
    }
    .frame(minHeight: 42)
    .accessibilityElement(children: .combine)
  }

  private func eventRow(_ e: CalendarEvent, rel: TodayTimeline.Rel) -> some View {
    let past = rel == .past
    let meta = TodayTimeline.eventMeta(e, rel: rel, now: now)
    let minutes = TodayTimeline.eventMinutes(e)
    let canRecord = rel == .current || rel == .next
    let clock = TodayLogic.clock(e.start)
    let label = [clock, e.title, meta, minutes.map(TodayTimeline.duration)].compactMap { $0 }.joined(separator: ", ")
    return TodayRow(label: label) {
      timeColumn(clock)
      iconColumn { eventDot }
      Text(e.title).font(.system(size: 13)).foregroundStyle(past ? Theme.tertiary : Theme.text).lineLimit(1)
        .layoutPriority(1)
      Spacer(minLength: 8)
      if let meta { RuhigMeta(text: meta, tone: Theme.secondary) }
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
    }
    .accessibilityAction(named: "Meeting mitschreiben") { if canRecord { startMeeting(e, listen: true) } }
    .accessibilityAction(named: "Meeting vorbereiten") { startMeeting(e, listen: false) }
    .contextMenu {
      if let minutes { Text("Dauer: \(TodayTimeline.duration(minutes))") }
      Button("Mitschreiben") { startMeeting(e, listen: true) }
      Button("Vorbereiten") { startMeeting(e, listen: false) }
    }
  }

  // MARK: Aufgaben

  func taskRow(_ t: TabyTask, time: String?, overdue: Bool) -> some View {
    let done = completing.contains(t.id)
    let live = state.focus?.taskId == t.id
    // „seit Fr.“ – kurz, damit der Titel Platz behält.
    let chip = overdue ? t.due.map { "seit " + (GermanDate.short(LocalTime.datePart($0)).split(separator: " ").first.map(String.init) ?? "") } : nil
    let minutes = t.minutes
    let canFocus = !live && !done
    let label = [t.title, time, chip, minutes.map(TodayTimeline.duration), live ? "Fokus läuft" : nil]
      .compactMap { $0 }.joined(separator: ", ")
    return TodayRow(label: "Aufgabe: " + label) {
      timeColumn(time ?? "")
      RuhigRing(checked: done) { complete(t) }
      RuhigStrikeText(text: t.title, struck: done)
        .frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
      if live { RuhigMeta(text: "Fokus läuft", dot: .accent, tone: Theme.secondary).fixedSize() }
      if let chip { RuhigMeta(text: chip, dot: .warn, tone: Theme.secondary).fixedSize() }
    } extra: { f in
      if let minutes { Text(TodayTimeline.duration(minutes)).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
      if canFocus {
        Button("Fokus") { startFocus(t.id) }
          .buttonStyle(RuhigLinkStyle(muted: true))
          .focused(f, equals: .extra)
          .help("Fokus für diese Aufgabe starten")
      }
    }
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

  func looseBlock(_ tasks: [TabyTask]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      RuhigCap(text: "Ohne Uhrzeit")
      ForEach(tasks) { taskRow($0, time: nil, overdue: false).transition(.ruhigFold) }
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
