// Snapshots „Aufgabe an den Agenten abgeben“: aufgeklappte Aufgabe mit der Aktion und mit angehängtem Ergebnis, je hell (Pfirsich) und dunkel (Ruhig).
import Foundation
import SwiftUI
import TabyCore

enum TaskAgentUIChecks {
  private static let now = "2026-10-11T09:00"

  @MainActor private static func spec(_ name: String, _ palette: ThemePalette, notes: String?, running: Bool = false) -> SnapshotSpec {
    SnapshotSpec(name, size: CGSize(width: TabLayout.contentWidth, height: 560)) {
      Theme.palette = palette
      let fake = FakeServices(sample: false)
      fake.current.tasks = [
        TabyTask(id: "t1", title: "README aktualisieren", notes: notes, due: "2026-10-14", createdAt: "2026-10-01T08:00"),
        TabyTask(id: "t2", title: "Zahnarzt anrufen", createdAt: "2026-10-11T08:00"),
      ]
      if running {
        fake.current.agentRuns = [AgentRun(id: "r1", prompt: "README aktualisieren", directory: "/Users/ich/Lumi Agenten/web",
                                           startedAt: "2026-10-11T09:00", taskId: "t1")]
      }
      let model = AppModel(services: fake, preloaded: fake.current)
      return AnyView(TasksView(tasks: fake.current.tasks, notes: [], expandedId: "t1")
        .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
        .frame(maxHeight: .infinity, alignment: .top).background(Theme.palette.island))
    }
  }

  private static let result = TaskAgentRules.attach(to: "Neue Kapitel ergänzen", runId: "3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b",
                                                     summary: "README um Installation und Schnellstart ergänzt, Beispiele geprüft.", at: "2026-10-11T08:52")

  @MainActor static var snapshots: [SnapshotSpec] { [
    spec("view-task-agent-action-pfirsich", .pfirsich, notes: "Neue Kapitel ergänzen"),
    spec("view-task-agent-action-ruhig", .ruhig, notes: "Neue Kapitel ergänzen", running: true),
    spec("view-task-agent-result-pfirsich", .pfirsich, notes: result),
    spec("view-task-agent-result-ruhig", .ruhig, notes: result),
  ] }
}
