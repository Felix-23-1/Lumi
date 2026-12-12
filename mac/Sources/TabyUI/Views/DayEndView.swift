// Tagesabschluss am Abend: "Das ist heute noch offen" – einzeln auf morgen
// schieben oder abhaken, oder alles auf einmal verschieben. Die Hülle zeigt
// diese Ansicht, solange `model.state?.dayEndPrompt == true`.
import SwiftUI
import TabyCore

enum DayEndLogic {
  /// Offene Aufgaben für den Abschluss: überfällige zuerst, dann heutige (ohne Doppelte, ohne erledigte).
  static func openTasks(_ o: Overview) -> [TabyTask] {
    var seen = Set<String>()
    return (o.overdueTasks + o.todayTasks).filter { !$0.done && seen.insert($0.id).inserted }
  }
}

public struct DayEndView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var busy: Set<String> = []
  @State private var answering = false
  @State private var appeared = false

  /// Nur für Vorschaubilder: Überblick direkt vorgeben (sonst aus `model.state`).
  var preview: Overview?
  /// Termine von morgen; nil = beim Erscheinen laden (Vorschau gibt sie vor).
  @State private var tomorrowEvents: [CalendarEvent]?
  @State private var morningDone = false

  public init() {}
  init(preview: Overview?, tomorrowEvents: [CalendarEvent]? = nil) {
    self.preview = preview
    _tomorrowEvents = State(initialValue: tomorrowEvents)
  }

  private var morning: DayProposal.Morning? {
    guard !morningDone, let ev = tomorrowEvents, !tasks.isEmpty else { return nil }
    let now = NowResolver.now(nowEnv)
    let tomorrow = StoreDates.shiftDateOnly(LocalTime.datePart(now), 1)
    return DayProposal.tomorrow(leftovers: tasks, events: ev.filter { LocalTime.datePart($0.start) == tomorrow },
                                settings: model.state?.settings ?? .defaults, now: now)
  }

  private var tasks: [TabyTask] { DayEndLogic.openTasks(preview ?? model.state?.overview ?? .empty) }

  public var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tasks.isEmpty ? "Alles erledigt." : "Feierabend.").font(.system(size: 26)).tracking(-0.2).foregroundStyle(Theme.text)
      Text(tasks.isEmpty ? "Stark – für heute bleibt nichts liegen." : "Schieb es auf morgen oder hak es ab.")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
      if !tasks.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          RuhigCap(text: "Noch offen", count: tasks.count)
          CappedScroll(maxHeight: 170) {
            VStack(spacing: 0) {
              ForEach(tasks) { t in row(t).transition(.ruhigFold) }
            }
          }
        }
      }
      if let m = morning { MorningProposalCard(morning: m, onDone: { morningDone = true }) }
      HStack(spacing: 8) {
        Button("Heute nicht mehr fragen") { answer(.skip) }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer()
        if !tasks.isEmpty {
          Button("Später · 30 Min") { answer(.later) }
            .buttonStyle(PillButtonStyle(kind: .secondary))
          Button("Alles auf morgen") { answer(.moveAllToTomorrow) }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .keyboardShortcut(.return, modifiers: [])
        } else {
          Button("Fertig") { answer(.done) }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .keyboardShortcut(.return, modifiers: [])
        }
      }
      .disabled(answering)
    }
    .calm(Theme.spring, value: tasks.map(\.id))
    .tabyCard(padding: 14)
    .tabyPage()
    .onAppear { appeared = true }
    .task {
      guard tomorrowEvents == nil else { return }
      let d = StoreDates.shiftDateOnly(LocalTime.datePart(NowResolver.now(nowEnv)), 1)
      tomorrowEvents = await model.services.listEvents(from: d, to: StoreDates.shiftDateOnly(d, 1))
    }
  }

  private func row(_ t: TabyTask) -> some View {
    RuhigRow {
      RuhigRing(checked: false) {
        act(t.id) {
          _ = await model.services.completeTask(t.id)
          model.react(.taskCompleted)
        }
      }
      Text(t.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
      Spacer(minLength: 4)
      if let chip = TaskLogic.dueChip(t.due, now: NowResolver.now(nowEnv)) {
        RuhigMeta(text: chip.label, dot: chip.kind == .overdue ? .warn : nil)
      }
      Button("Morgen") { act(t.id) { _ = await model.services.moveTasksToTomorrow([t.id]) } }
        .buttonStyle(RuhigLinkStyle())
    }
    .disabled(busy.contains(t.id))
  }

  private func act(_ id: String, _ work: @escaping () async -> Void) {
    busy.insert(id)
    Task {
      await work()
      await model.refresh()
      busy.remove(id)
    }
  }

  private func answer(_ a: DayEndAnswer) {
    answering = true
    Task {
      await model.services.answerDayEnd(a)
      if a == .moveAllToTomorrow { model.react(.celebrate) }
      await model.refresh()
      answering = false
    }
  }
}
