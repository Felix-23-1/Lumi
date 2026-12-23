// Antwort im Chat (Plan T): Markdown-Blöcke, Termin-/Aufgabenzeilen aus dem Code und „Kopieren“ beim Darüberfahren.
// Design „Ruhig (Flow)“: nur Bausteine (cap, Zeile, chk, link, Punkt) und Theme-Tokens, keine Karten, Rahmen oder neuen Farben.
import AppKit
import SwiftUI
import TabyCore

/// Nur für Bilder: „Kopieren“ so zeigen, als läge die Maus über der Antwort; Zeilen aufgeklappt; Antwort als roher Text (Vorher).
struct ChatAnswerPreview {
  var hover = false
  var expanded = false
  var raw = false
}

private struct ChatAnswerPreviewKey: EnvironmentKey { static let defaultValue = ChatAnswerPreview() }

extension EnvironmentValues {
  var chatAnswerPreview: ChatAnswerPreview {
    get { self[ChatAnswerPreviewKey.self] }
    set { self[ChatAnswerPreviewKey.self] = newValue }
  }
}

private struct ChatAreaDefsKey: EnvironmentKey { static let defaultValue: [TaskCategoryDef] = [] }

extension EnvironmentValues {
  /// Bereiche (Farbplätze) für Streifen und Label der Chat-Zeilen (Plan Y).
  var chatAreaDefs: [TaskCategoryDef] {
    get { self[ChatAreaDefsKey.self] }
    set { self[ChatAreaDefsKey.self] = newValue }
  }
}

/// Streifen links (nur Zeilen mit Bereich) und Textlabel rechts; schmal steht der Name in der Metazeile. Farbe nie allein.
private struct ChatAreaMark: ViewModifier {
  let area: ChatLists.Area?
  @Environment(\.chatAreaDefs) private var defs

  func body(content: Content) -> some View {
    if let area {
      content
        .padding(.leading, 8)
        .background(alignment: .leading) { AreaStripe(slot: defs.first { $0.id == area.id }?.colorSlot).padding(.vertical, -4) }
    } else { content }
  }
}

extension View {
  fileprivate func chatAreaMark(_ area: ChatLists.Area?) -> some View { modifier(ChatAreaMark(area: area)) }
}

/// Eine Antwort von Lumi: Satz davor, Zeilen, Satz danach; Kopieren (Klartext) beim Darüberfahren und per VoiceOver-Aktion.
struct ChatAnswerView: View {
  let text: String
  var rows: ChatLists.Rows?
  var streaming = false
  /// Uhrzeit der Antwort („14:58“): nur im großen Fenster, beim Darüberfahren links von „Kopieren“.
  var time: String?
  @State private var hover = false
  @State private var copied = false
  @Environment(\.chatAnswerPreview) private var preview
  @Environment(\.tabyReadingWidth) private var readingWidth

  var body: some View {
    // Wiederholt die Antwort die Zeilen als Liste, blendet die Ansicht nur diesen Teil aus (Text und Kopie bleiben).
    let parts = rows.map { ChatLists.layout(text, rows: $0) } ?? (lead: text, rest: "")
    VStack(alignment: .leading, spacing: readingWidth != nil ? 10 : 8) {
      if preview.raw { Text(text).font(.system(size: 13)).foregroundStyle(Theme.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
      if !preview.raw, !parts.lead.isEmpty { markdown(parts.lead, streaming: streaming && parts.rest.isEmpty) }
      if !preview.raw, let rows, !rows.isEmpty { ChatRowsView(rows: rows, expanded: preview.expanded) }
      if !preview.raw, !parts.rest.isEmpty { markdown(parts.rest, streaming: streaming) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, hoverOn ? 6 : 0)
    .padding(.horizontal, hoverOn ? 10 : 0)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hoverOn ? Theme.surface2.opacity(0.6) : .clear))
    .padding(.horizontal, hoverOn ? -10 : 0)
    .padding(.vertical, hoverOn ? -6 : 0)
    .overlay(alignment: .topTrailing) {
      if hoverOn {
        HStack(spacing: 4) {
          if let time { Text(time).font(.system(size: 12)).foregroundStyle(Theme.tertiary).monospacedDigit() }
          Button(copied ? "Kopiert" : "Kopieren", action: copy)
            .buttonStyle(RuhigLinkStyle(muted: copied))
        }
        .padding(.top, -2).padding(.trailing, -6)
        .transition(.opacity)
        .accessibilityHidden(true)
      }
    }
    .onHover { h in withAnimation(Theme.snappy) { hover = h } }
    .accessibilityAction(named: "Antwort kopieren") { copy() }
    .accessibilityHint(time.map { "Gesendet um \($0)" } ?? "")
  }

  private var hoverOn: Bool { (hover || preview.hover) && !streaming }

  private func markdown(_ t: String, streaming: Bool) -> some View {
    // Großes Fenster: 14/22 statt 13/20 (Plan X, Entscheidung des Nutzers).
    AgentMarkdownView(text: t, size: readingWidth != nil ? 14 : 13, streaming: streaming, rich: true, lineSpacing: readingWidth != nil ? 4.5 : 2)
  }

  private func copy() {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(ChatLists.copyText(text, rows: rows), forType: .string)
    withAnimation(Theme.snappy) { copied = true }
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 1_600_000_000)
      withAnimation(Theme.snappy) { copied = false }
    }
  }
}

/// Termine und Aufgaben der Runde, in dieser Reihenfolge.
struct ChatRowsView: View {
  let rows: ChatLists.Rows
  var expanded = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !rows.days.isEmpty { ChatEventsView(days: rows.days, expanded: expanded) }
      if !rows.groups.isEmpty { ChatTasksView(groups: rows.groups, expanded: expanded) }
    }
  }
}

/// Bereichsname in der Zeile (wie in Heute: 12 pt, `tertiary`).
private func areaLabel(_ a: ChatLists.Area) -> some View {
  Text(a.name).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize().padding(.top, 1)
}

// MARK: - Termine

struct ChatEventsView: View {
  let days: [ChatLists.Day]
  @State private var expanded: Bool
  init(days: [ChatLists.Day], expanded: Bool = false) { self.days = days; _expanded = State(initialValue: expanded) }
  @Environment(\.tabyPageWidth) private var pageWidth

  private var narrow: Bool { pageWidth < 420 }

  var body: some View {
    let all = days.flatMap(\.events)
    let starts = days.indices.map { d in days[..<d].reduce(0) { $0 + $1.events.count } }
    let conflicts = Set(all.indices.filter { all[$0].conflict })
    let visible = expanded ? Set(all.indices)
      : Set(ChatCollapse.visible(count: all.count, threshold: ChatCollapse.eventThreshold, shown: ChatCollapse.eventShown, always: conflicts))
    let hidden = all.count - visible.count
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(days.enumerated()), id: \.offset) { d, day in
        let range = starts[d]..<(starts[d] + day.events.count)
        if range.contains(where: { visible.contains($0) }) {
          dayHead(day).padding(.top, range.lowerBound == 0 ? 0 : 14).padding(.bottom, 2)
          ForEach(Array(day.events.enumerated()), id: \.offset) { i, e in
            if visible.contains(range.lowerBound + i) { eventRow(e) }
          }
        }
      }
      if hidden > 0 || (expanded && all.count >= ChatCollapse.eventThreshold) {
        Button(expanded ? ChatCollapse.lessLabel : ChatCollapse.moreLabel(hidden: hidden)) { withAnimation(Theme.snappy) { expanded.toggle() } }
          .buttonStyle(RuhigLinkStyle())
          .frame(minHeight: 34, alignment: .leading)
          .padding(.leading, narrow ? 52 : 60)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(all.count == 1 ? "1 Termin" : "\(all.count) Termine")
  }

  private func dayHead(_ day: ChatLists.Day) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(day.label).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5)
        .foregroundStyle(day.isToday ? Theme.accent : Theme.tertiary)
      if !day.sub.isEmpty { Text(day.sub).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
    }
    .accessibilityAddTraits(.isHeader)
  }

  private func eventRow(_ e: ChatLists.Event) -> some View {
    HStack(alignment: .top, spacing: narrow ? 8 : 10) {
      Group {
        if e.allDay { Text("ganztägig").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.8) } else {
          Text(e.time).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(e.past ? Theme.tertiary : Theme.text)
        }
      }
      .frame(width: narrow ? 46 : 54, alignment: .leading)
      .frame(minHeight: 20, alignment: .leading)
      RuhigDot(kind: e.conflict ? .warn : (e.allDay ? .off : .accent)).padding(.top, 7)
      VStack(alignment: .leading, spacing: 0) {
        Text(e.title).font(.system(size: 13, weight: e.conflict ? .semibold : .regular))
          .foregroundStyle(e.past ? Theme.tertiary : Theme.text)
          .fixedSize(horizontal: false, vertical: true)
        let meta = narrow ? [e.meta, e.area?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") : e.meta
        if !meta.isEmpty { Text(meta).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true) }
        if let n = e.conflictNote { Text(n).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
      }
      Spacer(minLength: 0)
      if !narrow, let a = e.area { areaLabel(a) }
    }
    .chatAreaMark(e.area)
    .padding(.vertical, 6)
    .frame(minHeight: 38, alignment: .top)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(e.spoken)
  }
}

// MARK: - Aufgaben

struct ChatTasksView: View {
  let groups: [ChatLists.TaskGroup]
  @State private var expanded: Bool
  init(groups: [ChatLists.TaskGroup], expanded: Bool = false) { self.groups = groups; _expanded = State(initialValue: expanded) }
  @Environment(\.tabyPageWidth) private var pageWidth

  private var narrow: Bool { pageWidth < 420 }

  var body: some View {
    let all = groups.flatMap(\.tasks)
    let starts = groups.indices.map { g in groups[..<g].reduce(0) { $0 + $1.tasks.count } }
    let visible = expanded ? Set(all.indices)
      : Set(ChatCollapse.visible(count: all.count, threshold: ChatCollapse.taskThreshold, shown: ChatCollapse.taskShown, always: Set(all.indices.filter { all[$0].overdue })))
    let hidden = all.count - visible.count
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(groups.enumerated()), id: \.offset) { g, group in
        let range = starts[g]..<(starts[g] + group.tasks.count)
        if range.contains(where: { visible.contains($0) }) {
          RuhigCap(text: group.title).padding(.top, range.lowerBound == 0 ? 0 : 14).padding(.bottom, 2)
          ForEach(Array(group.tasks.enumerated()), id: \.offset) { i, t in
            if visible.contains(range.lowerBound + i) { taskRow(t) }
          }
        }
      }
      if hidden > 0 || (expanded && all.count >= ChatCollapse.taskThreshold) {
        Button(expanded ? ChatCollapse.lessLabel : ChatCollapse.moreLabel(hidden: hidden)) { withAnimation(Theme.snappy) { expanded.toggle() } }
          .buttonStyle(RuhigLinkStyle())
          .frame(minHeight: 34, alignment: .leading)
          .padding(.leading, 28)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(all.count == 1 ? "1 Aufgabe" : "\(all.count) Aufgaben")
  }

  private func taskRow(_ t: ChatLists.Task) -> some View {
    // Schmal rutscht die Priorität in die Metazeile.
    let meta = narrow ? [t.meta, t.priority, t.area?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") : t.meta
    return HStack(alignment: .top, spacing: 10) {
      checkCircle(t.done).padding(.top, 2)
      VStack(alignment: .leading, spacing: 0) {
        Text(t.title).font(.system(size: 13)).foregroundStyle(t.done ? Theme.tertiary : Theme.text)
          .strikethrough(t.done, color: Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
        if !meta.isEmpty {
          Text(meta).font(.system(size: 12)).foregroundStyle(t.overdue ? Theme.warn : Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
      if !narrow, let a = t.area { areaLabel(a) }
      if !narrow, !t.priority.isEmpty {
        Text(t.priority).font(.system(size: 12, weight: t.high ? .semibold : .regular))
          .foregroundStyle(t.high ? Theme.text : Theme.tertiary).lineLimit(1).padding(.top, 1)
      }
    }
    .chatAreaMark(t.area)
    .padding(.vertical, 7)
    .frame(minHeight: 38, alignment: .top)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(t.spoken)
  }

  /// `chk`: Kreis 16, erledigt = Akzent mit Haken.
  @ViewBuilder private func checkCircle(_ done: Bool) -> some View {
    ZStack {
      if done {
        Circle().fill(Theme.accent)
        Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.onAccent)
      } else {
        Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5)
      }
    }
    .frame(width: 16, height: 16)
    .accessibilityHidden(true)
  }
}
