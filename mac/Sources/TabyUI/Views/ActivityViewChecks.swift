// Prüfungen und Snapshots der Seite „Aktivität“ (Was hat Lumi getan?).
import SwiftUI
import TabyCore

enum ActivityViewChecks {
  static let today = "2026-12-15"

  static var sample: [ActivityEntry] {
    [
      ActivityEntry(id: "a1", at: "2026-12-15T16:30", source: .chat, text: "Aufgabe gelöscht", undo: .available),
      ActivityEntry(id: "a2", at: "2026-12-15T14:20", source: .agent, text: "Code-Agent: 3 Dateien geändert", undo: .notPossible,
                    files: ["README.md", "docs/install.md", "scripts/bundle.sh"]),
      ActivityEntry(id: "a3", at: "2026-12-15T13:05", source: .chat, text: "Gemerkt", undo: .available),
      ActivityEntry(id: "a4", at: "2026-12-15T11:40", source: .telegram, text: "Unterwegs: Aufgabe angelegt", undo: .reverted),
      ActivityEntry(id: "a5", at: "2026-12-15T09:13", source: .chat, text: "Mail gesendet", undo: .sent),
      ActivityEntry(id: "a6", at: "2026-12-15T09:12", source: .chat, text: "Termin verschoben", undo: .expired),
      ActivityEntry(id: "a7", at: "2026-12-15T07:45", source: .dayStart, text: "Tagesplan erstellt", undo: .notPossible),
      ActivityEntry(id: "o1", at: "2026-12-14T18:00", source: .chat, text: "Notiz gelöscht", undo: .expired),
      ActivityEntry(id: "o2", at: "2026-12-01T18:00", source: .chat, text: "Zu alt", undo: .expired),
    ]
  }

  @MainActor static func page(_ entries: [ActivityEntry], range: ActivityRange = .day, toast: String? = nil) -> AnyView {
    let list = ActivityListView(entries: entries, range: range, today: today, onRange: { _ in }, onUndo: { _ in })
    return AnyView(VStack(spacing: 8) { list; if let toast { Spacer(); ActivityToast(text: toast) } }
      .tabyPage().tabyNow("\(today)T18:02").environment(\.tabySnapshot, true))
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Aktivität: Tag zeigt nur heute, Woche sieben Tage, neueste oben; Satz zählt ehrlich") {
        let day = ActivityLogic.visible(sample, range: .day, today: today)
        try expectEqual(day.map(\.id), ["a1", "a2", "a3", "a4", "a5", "a6", "a7"], "neueste oben")
        let week = ActivityLogic.visible(sample, range: .week, today: today)
        try expectEqual(week.map(\.id).last, "o1", "gestern dabei, vor sieben Tagen nicht")
        try expectEqual(ActivityLogic.sentence(count: 7, range: .day), "Heute hat Lumi 7 Dinge getan.")
        try expectEqual(ActivityLogic.sentence(count: 1, range: .day), "Heute hat Lumi 1 Ding getan.")
        try expectEqual(ActivityLogic.sentence(count: 0, range: .day), "Heute noch nichts.")
        try expectEqual(ActivityLogic.groups(week, range: .week, today: today).map(\.title), ["Heute", "Gestern"])
      },
      CheckCase("Aktivität: Knopf nur bei „zurücknehmbar“; gesendet, zurückgenommen, abgelaufen und Agent ohne Knopf") {
        let by = Dictionary(uniqueKeysWithValues: sample.map { ($0.id, $0) })
        try expectEqual(ActivityLogic.trailing(by["a1"]!), .undo)
        try expectEqual(ActivityLogic.trailing(by["a5"]!), .note("gesendet"))
        try expectEqual(ActivityLogic.trailing(by["a4"]!), .note("Zurückgenommen"))
        try expectEqual(ActivityLogic.trailing(by["a6"]!), .note("Zeit vorbei"))
        try expectEqual(ActivityLogic.trailing(by["a2"]!), .none)
        try expect(ActivityLogic.detail(by["a2"]!)?.contains("Zurücksetzen gibt es noch nicht") == true, "ehrlich")
        try expect(ActivityLogic.detail(by["a2"]!)?.contains("README.md") == true, "Dateiliste")
        try expect(ActivityLogic.detail(by["a1"]!) == nil, "nur Agentenzeilen haben eine zweite Zeile")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 520)
    return [
      SnapshotSpec("view-activity-day", size: size) { page(sample) },
      SnapshotSpec("view-activity-week", size: size) { page(sample, range: .week) },
      SnapshotSpec("view-activity-empty", size: CGSize(width: TabLayout.contentWidth, height: 160)) { page([]) },
      SnapshotSpec("view-activity-toast", size: CGSize(width: TabLayout.contentWidth, height: 320)) {
        page(Array(sample.prefix(1) + sample.dropFirst(3).prefix(1)), toast: "Zurückgenommen: Aufgabe gelöscht")
      },
    ]
  }
}
