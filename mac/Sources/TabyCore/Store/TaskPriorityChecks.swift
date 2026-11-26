// Prüfungen für die Priorität einer Aufgabe (Hoch/Mittel/Niedrig): Speicher, Patch und Werkzeuge.
// Nicht zu verwechseln mit der Prioritätsliste des Tagesplans (`TaskPriorityRepository`).
import Foundation

private func priorityStore() throws -> Store {
  try Store.inMemory(clock: ControllableClock("2024-03-04T08:00"))
}

extension StoreChecks {
  static let taskPriorityChecks: [CheckCase] = [
    CheckCase("Priorität: neue Aufgabe hat keine, gesetzte bleibt nach dem Neuladen") {
      let store = try priorityStore()
      let plain = try store.tasks.add(title: "Ohne")
      let high = try store.tasks.add(title: "Wichtig", priority: .high)
      try expectEqual(try store.tasks.get(plain.id)?.priority, TaskPriority.none, "Standard: keine Priorität")
      try expectEqual(try store.tasks.get(high.id)?.priority, TaskPriority.high, "Hoch gespeichert")
      let listed = try store.tasks.list().first { $0.id == high.id }
      try expectEqual(listed?.priority, TaskPriority.high, "auch in der Liste")
    },
    CheckCase("Priorität: ändern, per Patch entfernen, unbekannter Wert lässt sie unverändert") {
      let store = try priorityStore()
      let t = try store.tasks.add(title: "A")
      let medium = try store.tasks.update(t.id, priority: .medium)
      try expectEqual(medium?.priority, TaskPriority.medium, "direkt gesetzt")
      let low = try store.tasks.update(t.id, TaskPatch(priority: "low"))
      try expectEqual(low?.priority, TaskPriority.low, "Patch low")
      let unknown = try store.tasks.update(t.id, TaskPatch(priority: "dringend"))
      try expectEqual(unknown?.priority, TaskPriority.low, "unbekannter Wert ändert nichts")
      let untouched = try store.tasks.update(t.id, TaskPatch(title: "B"))
      try expectEqual(untouched?.priority, TaskPriority.low, "anderes Feld ändern lässt die Priorität stehen")
      let cleared = try store.tasks.update(t.id, TaskPatch(priority: ""))
      try expectEqual(cleared?.priority, TaskPriority.none, "leer = keine Priorität")
    },
    CheckCase("Priorität: Sortierwert hoch vor mittel vor niedrig vor keine") {
      let order = TaskPriority.allCases.sorted { $0.sortRank < $1.sortRank }
      try expectEqual(order, [TaskPriority.high, .medium, .low, .none], "Reihenfolge")
    },
    CheckCase("Werkzeug: add_task und update_task nehmen deutsche und englische Namen, leer = keine") {
      let store = try priorityStore()
      let ctx = ToolContext(store: store, mode: .standard)
      let added = await ToolRegistry.execute(name: "add_task", args: ["title": "Angebot", "priority": "hoch"], ctx: ctx)
      try expectEqual(added["ok"]?.boolValue, true, "hoch angelegt")
      let id = added["task"]?["id"]?.stringValue ?? ""
      try expectEqual(try store.tasks.get(id)?.priority, TaskPriority.high, "Hoch gespeichert")
      let niedrig = await ToolRegistry.execute(name: "update_task", args: ["id": .string(id), "priority": "niedrig"], ctx: ctx)
      try expectEqual(niedrig["ok"]?.boolValue, true, "niedrig gesetzt")
      try expectEqual(try store.tasks.get(id)?.priority, TaskPriority.low, "Niedrig gespeichert")
      let english = await ToolRegistry.execute(name: "update_task", args: ["id": .string(id), "priority": "medium"], ctx: ctx)
      try expectEqual(english["ok"]?.boolValue, true, "englischer Name")
      try expectEqual(try store.tasks.get(id)?.priority, TaskPriority.medium, "Mittel gespeichert")
      let cleared = await ToolRegistry.execute(name: "update_task", args: ["id": .string(id), "priority": ""], ctx: ctx)
      try expectEqual(cleared["ok"]?.boolValue, true, "leer erlaubt")
      try expectEqual(try store.tasks.get(id)?.priority, TaskPriority.none, "Priorität entfernt")
    },
    CheckCase("Werkzeug: unbekannte Priorität wird abgewiesen, die Aufgabe bleibt unverändert") {
      let store = try priorityStore()
      let ctx = ToolContext(store: store, mode: .standard)
      let bad = await ToolRegistry.execute(name: "add_task", args: ["title": "X", "priority": "dringend"], ctx: ctx)
      try expectEqual(bad["ok"]?.boolValue, false, "add_task lehnt ab")
      try expectEqual(try store.tasks.list().count, 0, "keine Aufgabe angelegt")
      let t = try store.tasks.add(title: "Y", priority: .high)
      let badUpdate = await ToolRegistry.execute(name: "update_task", args: ["id": .string(t.id), "priority": "sehr hoch"], ctx: ctx)
      try expectEqual(badUpdate["ok"]?.boolValue, false, "update_task lehnt ab")
      try expectEqual(try store.tasks.get(t.id)?.priority, TaskPriority.high, "bleibt Hoch")
    },
    CheckCase("Werkzeug: list_tasks nennt die Priorität") {
      let store = try priorityStore()
      _ = try store.tasks.add(title: "Dringend", priority: .high)
      let ctx = ToolContext(store: store, mode: .standard)
      let r = await ToolRegistry.execute(name: "list_tasks", args: [:], ctx: ctx)
      let first = (r["tasks"]?.arrayValue ?? []).first
      try expectEqual(first?["priority"]?.stringValue, "high", "Priorität in der Ausgabe")
    },
    CheckCase("Migration: ältere Aufgaben ohne Priorität lesen sich als keine") {
      let store = try priorityStore()
      try store.db.run("""
        INSERT INTO tasks (id, title, done, created_at) VALUES ('alt', 'Alt', 0, '2024-03-01T08:00')
        """)
      try expectEqual(try store.tasks.get("alt")?.priority, TaskPriority.none, "NULL = keine Priorität")
    },
    CheckCase("wiederholte Aufgabe: Folgeaufgabe behält die Priorität") {
      let store = try priorityStore()
      let t = try store.tasks.add(title: "Müll", due: "2024-03-04", recurrence: .weekly, priority: .high)
      _ = try store.tasks.complete(t.id)
      let next = try store.tasks.list().first { $0.id != t.id }
      try expectEqual(next?.priority, TaskPriority.high, "Folgeaufgabe hat Hoch")
    },
    CheckCase("wiederholte Aufgabe: Folgeaufgabe ohne Priorität, wenn die alte keine hat") {
      let store = try priorityStore()
      let t = try store.tasks.add(title: "Gießen", due: "2024-03-04", recurrence: .daily)
      _ = try store.tasks.complete(t.id)
      let next = try store.tasks.list().first { $0.id != t.id }
      try expectEqual(next?.priority, TaskPriority.none, "Folgeaufgabe ohne Priorität")
    },
  ]
}
