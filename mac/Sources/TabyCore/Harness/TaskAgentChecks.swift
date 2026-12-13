// Prüfungen „Aufgabe an den Agenten abgeben“: Lauf trägt taskId, Ergebnis hängt an der Aufgabe, Abbruch und Fehler hängen nichts an,
// „abhaken?“ kommt einmal. Prozess ist die Attrappe `ScriptedAgentProcess`, Uhr ist fest.
import Foundation

enum TaskAgentChecks {
  typealias H = HarnessChecks

  @MainActor static func task(_ svc: CoreServices, notes: String? = "Neue Kapitel ergänzen") async throws -> TabyTask {
    let r = await svc.addTask(title: "README aktualisieren", notes: notes, due: nil)
    return try expectNotNil(r.value, r.errorMessage ?? "Aufgabe")
  }

  @MainActor static func notes(_ svc: CoreServices, _ id: String) -> String { ((try? svc.store.tasks.get(id)) ?? nil)?.notes ?? "" }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Aufgabe an Agenten: Lauf trägt taskId, Auftrag aus Titel und Notizen, Ergebnis hängt danach an der Aufgabe, „abhaken?“ einmal") {
      let launches = H.Box<[H.Launch]>([])
      let (svc, log) = try H.rig(process: { ScriptedAgentProcess(lines: [H.assistantText, H.resultOK]) }, launches: launches)
      let t = try await task(svc)
      let started = await svc.handOverTask(t.id, directory: try H.folder())
      let run = try expectNotNil(started.value, started.errorMessage ?? "kein Lauf")
      try expectEqual(run.taskId, t.id)
      let done = await H.finished(svc, run.id)
      try expectEqual(done.status, .done); try expectEqual(done.taskId, t.id)
      try expectEqual(launches.value.first?.args.last, "README aktualisieren\n\nNeue Kapitel ergänzen")
      let n = notes(svc, t.id)
      try expect(n.hasPrefix("Neue Kapitel ergänzen\n\n— Agent-Ergebnis (2026-10-12 09:00) —\nAlle Tests laufen.\nLauf: lumi://agent/\(run.id)"), n)
      let asks = log.flashes.filter { $0.taskId == t.id }
      try expectEqual(asks.count, 1); try expect(asks[0].title.hasSuffix("abhaken?"), asks[0].title)
      await svc.taskAgentFinished(done)  // zweites Ende desselben Laufs: weder neuer Block noch zweite Frage
      try expectEqual(notes(svc, t.id), n)
      try expectEqual(log.flashes.filter { $0.taskId == t.id }.count, 1)
      // Der Auftrag eines zweiten Laufs enthält das frühere Ergebnis nicht.
      try expectEqual(TaskAgentRules.prompt(title: t.title, notes: n), "README aktualisieren\n\nNeue Kapitel ergänzen")
    },
    CheckCase("Aufgabe an Agenten: Fehler und Abbruch hängen nichts an und fragen nicht „abhaken?“; ein Lauf je Aufgabe") {
      let (bad, badLog) = try H.rig(process: { ScriptedAgentProcess(lines: [H.assistantText], status: 1, stderr: "kaputt") })
      let t1 = try await task(bad, notes: nil)
      let s1 = await bad.handOverTask(t1.id, directory: try H.folder())
      let r1 = try expectNotNil(s1.value, "Lauf")
      let f1 = await H.finished(bad, r1.id)
      try expectEqual(f1.status, .failed)
      try expectEqual(notes(bad, t1.id), "")
      try expect(!badLog.flashes.contains { $0.taskId == t1.id }, "keine Frage nach Fehler")

      let (stop, stopLog) = try H.rig(process: { ScriptedAgentProcess(lines: [H.assistantText], blocking: true) })
      let t2 = try await task(stop, notes: nil)
      let s2 = await stop.handOverTask(t2.id, directory: try H.folder())
      let r2 = try expectNotNil(s2.value, "Lauf")
      let again = await stop.handOverTask(t2.id, directory: try H.folder())
      try expectEqual(again.errorMessage, "Ein Agent arbeitet schon an dieser Aufgabe.")
      await stop.stopAgentRun(r2.id)
      let f2 = await H.finished(stop, r2.id)
      try expectEqual(f2.status, .stopped)
      try expectEqual(notes(stop, t2.id), "")
      try expect(!stopLog.flashes.contains { $0.taskId == t2.id }, "keine Frage nach Abbruch")

      let missing = await stop.handOverTask("gibt-es-nicht", directory: try H.folder())
      try expect(!missing.isOk, "unbekannte Aufgabe")
    },
    CheckCase("Aufgabe an Agenten: Ergebnis-Block ersetzt den des gleichen Laufs, lässt eigene Notizen und andere Läufe stehen") {
      let a = TaskAgentRules.attach(to: "Eigene Notiz", runId: "r1", summary: "Eins", at: "2026-10-12T09:00")
      let b = TaskAgentRules.attach(to: a, runId: "r2", summary: "Zwei", at: "2026-10-12T10:00")
      let c = TaskAgentRules.attach(to: b, runId: "r1", summary: "Eins neu", at: "2026-10-12T11:00")
      try expect(c.hasPrefix("Eigene Notiz") && c.contains("Zwei") && c.contains("Eins neu") && !c.contains("(2026-10-12 09:00)"), c)
      try expectEqual(TaskAgentRules.removeBlocks(c).trimmingCharacters(in: .whitespacesAndNewlines), "Eigene Notiz")
      try expectEqual(AgentRun(id: "x", prompt: "p", directory: "/w", startedAt: "").taskId, nil, "ältere Läufe ohne Aufgabe")
    },
  ] }
}
