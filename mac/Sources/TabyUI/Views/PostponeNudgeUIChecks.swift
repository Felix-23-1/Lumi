// Verschiebe-Karte (H7): Bilder in Pfirsich und Ruhig, dazu der Wochenrückblick mit dem Lern-Satz.
import Foundation
import TabyCore

enum PostponeNudgeUIChecks {
  @MainActor static var cases: [CheckCase] { [
    CheckCase("Verschiebe-Karte: Titel nennt die Zahl, die Aufgabe hängt an der Karte und zählt nicht als Erinnerung") {
      let task = TabyTask(id: "t1", title: "Steuer", createdAt: "2026-10-12T08:00")
      let n = PostponeNudge.note(task: task, count: 4)
      try expectEqual(n.title, "„Steuer“ hast du 4× verschoben")
      try expectEqual(PostponeNudge.taskId(in: n), "t1")
      try expect(InboxActionRules.isProposal(n.taskId), "keine Aufgaben-Knöpfe, keine ⌘⏎-Erledigt-Taste")
      try expect(PostponeNudge.isUndo(PostponeNudge.droppedNote(title: "Steuer")), "Streichen bestätigt mit Rückgängig")
    },
  ] }

  @MainActor static var snapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    for p in [ThemePalette.pfirsich, .ruhig] {
      out.append(ShellSnapshots.island("flash-postponed-\(p.id)", height: 200) { s, fake in
        s.previewState?.settings.theme = p.id
        s.previewState?.settings.insetCard = p.insetDefault
        fake.emit(.flash(PostponeNudge.note(task: TabyTask(id: "t1", title: "Steuer", createdAt: "2026-10-12T08:00"), count: 4)))
      })
    }
    return out
  }
}
