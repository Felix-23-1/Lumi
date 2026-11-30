// Gruppen der Aufgabenliste nach Fälligkeit: Überfällig, Heute, Später, Ohne Datum (Mockup "Ruhig").
import TabyCore

enum TaskDueGroups {
  /// Reihenfolge der offenen Aufgaben bleibt erhalten; leere Gruppen entfallen.
  static func groups(_ open: [TabyTask], now: String) -> [(id: String, name: String, tasks: [TabyTask])] {
    func bucket(_ t: TabyTask) -> Int {
      guard let info = TaskLogic.dueChip(t.due, now: now) else { return 3 }
      switch info.kind {
      case .overdue: return 0
      case .today: return 1
      case .soon, .later: return 2
      }
    }
    let names = ["Überfällig", "Heute", "Später", "Ohne Datum"]
    return names.indices.compactMap { i in
      let items = open.filter { bucket($0) == i }
      return items.isEmpty ? nil : (id: "due-\(i)", name: names[i], tasks: items)
    }
  }

  /// Balkenfarbe einer Fälligkeitsgruppe („due-0“…„due-3“); andere Gruppen haben keinen Balken.
  static func band(_ id: String) -> BandKind? {
    switch id {
    case "due-0": .overdue
    case "due-1": .today
    case "due-2": .later
    case "due-3": .none
    default: nil
    }
  }
}
