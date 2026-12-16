// H7 „Lumi lernt aus dem Verhalten“ gegen den echten Kern: Verschiebe-Zähler (überlebt den Neustart), Karte ab 3×
// genau einmal und nie im Fokus, „Fest einplanen“ in der freien Lücke, gelernte Dauer aus abgeschlossenen Sitzungen.
import Foundation

enum PostponeLearningChecks {
  @MainActor private static func cards(_ log: IntegrationEventLog) -> [TabyNotification] {
    log.flashes.filter { PostponeNudge.taskId(in: $0) != nil }
  }
  /// Verschiebt die Aufgabe `n`-mal um je einen Tag nach hinten.
  @MainActor private static func postpone(_ svc: CoreServices, _ id: String, times n: Int, from day: Int = 13) async {
    for i in 0..<n { _ = await svc.updateTask(id, TaskPatch(due: "2026-10-\(day + i)")) }
  }
  /// Abgeschlossene (oder abgebrochene) Arbeitssitzung auf einer Aufgabe.
  @MainActor private static func session(_ svc: CoreServices, _ title: String, minutes: Int, completed: Bool) throws {
    let t = try svc.store.tasks.add(title: title)
    let f = try svc.store.focus.start(taskId: t.id, title: title, phase: .work, minutes: minutes)
    try svc.store.focus.finish(f.id, completed: completed)
  }

  @MainActor static var integration: [CheckCase] { [
    CheckCase("Verschiebe-Zähler: zählt nur spätere Tage und überlebt den Neustart") {
      let path = NSTemporaryDirectory() + "postpone-\(UUID().uuidString).sqlite"
      defer { try? FileManager.default.removeItem(atPath: path) }
      @MainActor func open() throws -> CoreServices {
        try CoreServices(options: .init(databasePath: path, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil))
      }
      let a = try open()
      guard case .ok(let t) = await a.addTask(title: "Steuer", notes: nil, due: "2026-10-12") else { throw CheckFailure(message: "Aufgabe", location: "") }
      _ = await a.updateTask(t.id, TaskPatch(due: "2026-10-12T15:00"))  // gleicher Tag: kein Verschieben
      try expectEqual(a.store.postponeCount(t.id), 0)
      await postpone(a, t.id, times: 2)
      try expectEqual(a.store.postponeCount(t.id), 2, "zwei Verschiebungen")
      _ = await a.updateTask(t.id, TaskPatch(due: "2026-10-01"))  // vorziehen zählt nicht
      try expectEqual(a.store.postponeCount(t.id), 2)
      let b = try open()
      try expectEqual(b.store.postponeCount(t.id), 2, "nach Neustart")
    },
    CheckCase("Verschiebe-Karte: erst ab 3×, nur einmal, nie im Fokus, „nicht mehr fragen“ gilt") {
      let rig = try IntegrationRig()
      guard case .ok(let t) = await rig.svc.addTask(title: "Steuer", notes: nil, due: "2026-10-12") else { throw CheckFailure(message: "Aufgabe", location: "") }
      await postpone(rig.svc, t.id, times: 2)
      await rig.svc.packageFourTick()
      try expect(cards(rig.log).isEmpty, "2× reicht nicht")
      await postpone(rig.svc, t.id, times: 1, from: 15)
      _ = await rig.svc.startFocus(taskId: t.id, minutes: 25)
      await rig.svc.packageFourTick()
      try expect(cards(rig.log).isEmpty, "im Fokus keine Karte")
      await rig.svc.stopFocus()
      await rig.svc.packageFourTick()
      let shown = cards(rig.log)
      try expectEqual(shown.count, 1, "Karte nach dem Fokus")
      try expectEqual(shown.first?.title, "„Steuer“ hast du 3× verschoben")
      try expectEqual(PostponeNudge.taskId(in: shown.first), t.id)
      rig.svc.p4.suggestions = nil; rig.svc.p4.pendingSuggestions = []  // „Neustart“
      try rig.goTo("2026-10-12T10:00")
      await rig.svc.packageFourTick()
      await postpone(rig.svc, t.id, times: 2, from: 16)
      try rig.goTo("2026-10-12T12:00")
      await rig.svc.packageFourTick()
      try expectEqual(cards(rig.log).count, 1, "je Aufgabe nur einmal")
    },
    CheckCase("Verschiebe-Karte: „nicht mehr fragen“ über das Kanal-Gedächtnis") {
      let rig = try IntegrationRig()
      guard case .ok(let t) = await rig.svc.addTask(title: "Steuer", notes: nil, due: "2026-10-12") else { throw CheckFailure(message: "Aufgabe", location: "") }
      await postpone(rig.svc, t.id, times: 3)
      await rig.svc.muteSuggestion("postponed:\(t.id)")
      await rig.svc.packageFourTick()
      try expect(cards(rig.log).isEmpty, "stumm")
    },
    CheckCase("Fest einplanen: landet in der freien Lücke nach dem Termin, Zähler beginnt neu") {
      let rig = try IntegrationRig()
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Workshop", start: "2026-10-12T08:00", end: "2026-10-12T12:00")))
      guard case .ok(let t) = await rig.svc.addTask(title: "Steuer (45 min)", notes: nil, due: "2026-10-12") else { throw CheckFailure(message: "Aufgabe", location: "") }
      await postpone(rig.svc, t.id, times: 3)
      let planned = await rig.svc.schedulePostponedTask(t.id)
      let slot = try expectNotNil(planned.value, "Lücke gefunden")
      try expectEqual(LocalTime.datePart(slot.start), "2026-10-12", "noch heute")
      try expect(slot.start >= "2026-10-12T12:00", "nicht im Termin: \(slot.start)")
      let due = try expectNotNil(try rig.svc.store.tasks.get(t.id)).due
      try expectEqual(due, slot.start, "Fälligkeit = Lücke")
      try expectEqual(rig.svc.store.postponeCount(t.id), 0, "Einplanen ist kein Verschieben")
    },
    CheckCase("Gelernte Dauer: Median aus ≥3 abgeschlossenen Sitzungen, abgebrochene zählen nicht, sonst alte Schätzung") {
      let rig = try IntegrationRig()
      for m in [40, 30, 50] { try session(rig.svc, "Angebot Müller \(m)", minutes: m, completed: true) }
      try session(rig.svc, "Angebot Abbruch", minutes: 5, completed: false)
      try session(rig.svc, "Angebot Lang", minutes: 5, completed: false)
      let model = rig.svc.store.durationModel()
      try expectEqual(model.estimate("Angebot für Schmidt"), 40, "Median von 30/40/50")
      try expectEqual(AutoPlanner.estimateMinutes("Angebot für Schmidt", default: 25, learned: model), 40)
      try expectEqual(AutoPlanner.estimateMinutes("Angebot für Schmidt", default: 25), 25, "ohne Modell wie bisher")
      try expectEqual(AutoPlanner.estimateMinutes("Angebot (15 min)", default: 25, learned: model), 15, "Angabe im Titel geht vor")
      try session(rig.svc, "Steuer a", minutes: 60, completed: true)
      try session(rig.svc, "Steuer b", minutes: 60, completed: true)
      try expectEqual(rig.svc.store.durationModel().estimate("Steuer c"), nil, "nur 2 Werte: alte Schätzung")
      try expectEqual(rig.svc.learnedDurationSentence(), "„Angebot“ dauert bei dir meist 40 statt \(rig.svc.settings.planBlockMinutes) Min.")
    },
  ] }
}
