// Tagesstart-Frage (BAUPLAN 9, Szenario B): Ja / Später / Heute nicht.
import SwiftUI
import TabyCore

public struct DayStartView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var answering = false
  @State private var appeared = false

  public init() {}

  public var body: some View {
    let o = model.state?.overview ?? .empty
    VStack(alignment: .leading, spacing: 12) {
      Text("Guten Morgen.").font(.system(size: 26)).tracking(-0.2).foregroundStyle(Theme.text)
      Text("Soll ich dein Briefing für heute vorbereiten?")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 2) {
        RuhigCap(text: "Heute")
        let lines = summaryLines(o)
        if lines.isEmpty {
          Text("Heute ist noch nichts eingetragen.").font(.system(size: 13)).foregroundStyle(Theme.tertiary)
            .frame(minHeight: 38, alignment: .leading)
        }
        ForEach(lines, id: \.0) { l in
          RuhigRow(minHeight: 34) {
            Text(l.0).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            RuhigMeta(text: l.1)
          }
        }
      }
      HStack(spacing: 8) {
        Button("Heute nicht") { answer(.skip) }
          .buttonStyle(PillButtonStyle(kind: .ghost))
          .keyboardShortcut(.escape, modifiers: [])
        Spacer()
        Button("Später · 30 Min") { answer(.later) }
          .buttonStyle(PillButtonStyle(kind: .secondary))
        Button("Ja") { answer(.yes) }
          .buttonStyle(PillButtonStyle(kind: .primary))
          .keyboardShortcut(.return, modifiers: [])
      }
      .disabled(answering)
    }
    .tabyCard(padding: 14)
    .tabyPage()
    .onAppear { appeared = true }
  }

  private func summaryLines(_ o: Overview) -> [(String, String)] {
    var l: [(String, String)] = []
    if !o.eventsToday.isEmpty { l.append(("Termine", "\(o.eventsToday.count)")) }
    let tasks = o.todayTasks.count + o.overdueTasks.count
    if tasks > 0 { l.append(("Aufgaben", "\(tasks)")) }
    if !o.missed.isEmpty { l.append(("Verpasst", "\(o.missed.count)")) }
    return l
  }

  private func answer(_ a: DayStartAnswer) {
    answering = true
    Task {
      await model.services.answerDayStart(a)
      await model.refresh()
      if a == .yes { model.react(.celebrate) }
      answering = false
    }
  }
}
