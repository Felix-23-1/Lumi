// Prüfungen H5: Tagesvorschlag, Konfliktknopf, Morgen-Vorschlag. Feste Uhr, kein Modell, kein Netz.
import Foundation

private func dpTask(_ id: String, _ title: String? = nil, due: String? = nil) -> TabyTask {
  TabyTask(id: id, title: title ?? id, due: due, createdAt: "2026-10-01T09:00:\(id.count)")
}

private func dpEvent(_ id: String, _ day: String, _ from: String, _ to: String, title: String = "Termin") -> CalendarEvent {
  CalendarEvent(id: id, sourceId: "local", title: title, start: "\(day)T\(from)", end: "\(day)T\(to)")
}

private let dpMon = "2026-10-12"
private let dpTue = "2026-10-13"
private var dpSettings: TabySettings {
  TabySettings(bufferMinutes: 0, planBlockMinutes: 30, workHours: Array(repeating: "09:00-17:00", count: 7))
}

/// Kein Block liegt über einem Termin oder einem anderen Block.
private func dpDisjoint(_ blocks: [PlannedBlock], _ events: [CalendarEvent]) -> Bool {
  var spans = blocks.map { ($0.start, $0.end) } + events.map { ($0.start, $0.end ?? $0.start) }
  spans.sort { $0.0 < $1.0 }
  return zip(spans, spans.dropFirst()).allSatisfy { $0.1 <= $1.0 }
}

enum DayProposalChecks {
  static let pureChecks: [CheckCase] = [
    CheckCase("H5 Tagesvorschlag: höchstens 4 Blöcke, nur in freien Lücken, ohne Überschneidung") {
      let ev = [dpEvent("e", dpMon, "09:00", "10:00")]
      let tasks = (1...6).map { dpTask("t\($0)") }
      let p = DayProposal.today(tasks: tasks, events: ev, plan: nil, settings: dpSettings, now: "\(dpMon)T08:00")
      try expectEqual(p?.blocks.count, 4)
      try expect(dpDisjoint(p?.blocks ?? [], ev), "Blöcke überschneiden sich mit Termin oder untereinander")
      try expect((p?.blocks ?? []).allSatisfy { $0.start >= "\(dpMon)T10:00" && $0.end <= "\(dpMon)T17:00" }, "außerhalb der Lücke")
      try expectEqual(p?.items.map(\.taskId), p?.blocks.map(\.taskId))
    },
    CheckCase("H5 Tagesvorschlag: fest gesetzte Aufgabe über einem Termin wird nicht vorgeschlagen") {
      let ev = [dpEvent("e", dpMon, "11:45", "12:30")]
      let p = DayProposal.today(tasks: [dpTask("fix", due: "\(dpMon)T11:40"), dpTask("free")], events: ev, plan: nil,
                                settings: dpSettings, now: "\(dpMon)T08:00")
      try expect(!(p?.blocks ?? []).contains { $0.taskId == "fix" }, "Block über Termin vorgeschlagen")
      try expect(dpDisjoint(p?.blocks ?? [], ev), "Überschneidung mit Termin")
    },
    CheckCase("H5 Tagesvorschlag: keine Aufgaben, keine Lücke oder schon ein Plan: kein Abschnitt") {
      try expect(DayProposal.today(tasks: [], events: [], plan: nil, settings: dpSettings, now: "\(dpMon)T08:00") == nil, "ohne Aufgaben")
      try expect(DayProposal.today(tasks: [dpTask("a")], events: [dpEvent("e", dpMon, "09:00", "17:00")], plan: nil,
                                   settings: dpSettings, now: "\(dpMon)T08:00") == nil, "ohne Lücke")
      try expect(DayProposal.today(tasks: [dpTask("a")], events: [], plan: nil, settings: dpSettings,
                                   now: "\(dpMon)T16:50") == nil, "Lücke zu kurz")
      let plan = DayPlan(date: dpMon, blocks: [PlannedBlock(id: "b", taskId: "a", title: "a", start: "\(dpMon)T09:00", end: "\(dpMon)T09:30")])
      try expect(DayProposal.today(tasks: [dpTask("a")], events: [], plan: plan, settings: dpSettings,
                                   now: "\(dpMon)T08:00") == nil, "Plan steht schon")
      try expect(DayProposal.today(tasks: [TabyTask(id: "d", title: "d", done: true, createdAt: "2026-10-01T09:00")],
                                   events: [], plan: nil, settings: dpSettings, now: "\(dpMon)T08:00") == nil, "erledigt zählt nicht")
    },
    CheckCase("H5 Konfliktknopf: nur für eigene Blöcke über einem Termin, auf die nächste freie Zeit") {
      let ev = [dpEvent("e", dpMon, "09:00", "10:00", title: "Standup")]
      let over = PlannedBlock(id: "b1", taskId: "a", title: "Bericht", start: "\(dpMon)T09:30", end: "\(dpMon)T10:00", pinned: true)
      let free = PlannedBlock(id: "b2", taskId: "b", title: "Mail", start: "\(dpMon)T11:00", end: "\(dpMon)T11:30")
      let fixes = DayProposal.fixes(plan: DayPlan(date: dpMon, blocks: [over, free]), events: ev, settings: dpSettings,
                                    now: "\(dpMon)T08:00")
      try expectEqual(fixes.count, 1)
      try expectEqual(fixes.first?.block.id, "b1")
      try expectEqual(fixes.first?.withTitle, "Standup")
      try expectEqual(fixes.first?.newStart, "10:00")
      let moved = fixes.first?.items.first { $0.taskId == "a" }
      try expectEqual(moved?.start, "10:00")
      try expectEqual(fixes.first?.items.first { $0.taskId == "b" }?.start, nil)
      // Termin gegen Termin (kein eigener Block) und gestartete Blöcke: nie ein Knopf.
      try expectEqual(DayProposal.fixes(plan: nil, events: ev + [dpEvent("e2", dpMon, "09:30", "10:30")], settings: dpSettings,
                                        now: "\(dpMon)T08:00").count, 0)
      try expectEqual(DayProposal.fixes(plan: DayPlan(date: dpMon, blocks: [over]), events: ev, settings: dpSettings,
                                        now: "\(dpMon)T09:40").count, 0)
      // Keine freie Zeit mehr: kein Knopf statt eines falschen.
      try expectEqual(DayProposal.fixes(plan: DayPlan(date: dpMon, blocks: [over]), events: [dpEvent("e", dpMon, "09:00", "17:00")],
                                        settings: dpSettings, now: "\(dpMon)T08:00").count, 0)
    },
    CheckCase("H5 Feierabend: Liegengebliebenes in morgige Lücken, nicht über Termine, leer = kein Vorschlag") {
      let ev = [dpEvent("e", dpTue, "09:00", "10:00")]
      let m = DayProposal.tomorrow(leftovers: [dpTask("a"), dpTask("b")], events: ev, settings: dpSettings, now: "\(dpMon)T20:00")
      try expectEqual(m?.blocks.count, 2)
      try expect(dpDisjoint(m?.blocks ?? [], ev), "überschneidet sich")
      try expect((m?.blocks ?? []).allSatisfy { $0.start.hasPrefix(dpTue) && $0.start >= "\(dpTue)T10:00" }, "nicht morgen nach dem Termin")
      try expectEqual(m?.due["a"], m?.blocks.first { $0.taskId == "a" }?.start)
      try expect(DayProposal.tomorrow(leftovers: [], events: [], settings: dpSettings, now: "\(dpMon)T20:00") == nil, "leer")
      try expect(DayProposal.tomorrow(leftovers: [dpTask("a")], events: [dpEvent("e", dpTue, "09:00", "17:00")],
                                      settings: dpSettings, now: "\(dpMon)T20:00") == nil, "morgen voll")
    },
  ]

  @MainActor static var integrationCheck: CheckCase {
    CheckCase("H5 Integration: Übernehmen legt genau die Blöcke an, Konfliktknopf und Morgen über die vorhandenen Wege") {
      let rig = try IntegrationRig()  // Montag 08:00
      let svc = rig.svc
      for t in ["Alpha", "Beta", "Gamma"] { _ = await svc.addTask(title: t, notes: nil, due: nil) }
      _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Standup", start: "\(dpMon)T09:00", end: "\(dpMon)T10:00")))
      let st = await svc.state()
      guard let p = DayProposal.today(tasks: st.tasks, events: st.overview.eventsToday, plan: st.plan, settings: st.settings,
                                      priority: st.taskPriority, now: "\(dpMon)T08:00") else {
        throw CheckFailure(message: "kein Vorschlag", location: "")
      }
      try expectEqual(p.blocks.count, 3)
      guard case .ok(let plan) = await svc.planTasks(p.items) else { throw CheckFailure(message: "planTasks", location: "") }
      try expectEqual(plan.blocks.map { [$0.taskId, $0.start, $0.end] }, p.blocks.map { [$0.taskId, $0.start, $0.end] })
      try expect(dpDisjoint(plan.blocks, st.overview.eventsToday), "angelegte Blöcke kollidieren")
      let after = await svc.state()
      try expect(DayProposal.today(tasks: after.tasks, events: after.overview.eventsToday, plan: after.plan,
                                   settings: after.settings, now: "\(dpMon)T08:00") == nil, "danach kein Vorschlag mehr")

      // Morgen: Übernehmen setzt die Fälligkeit mit Uhrzeit.
      let open = after.tasks.filter { !$0.done }
      guard let m = DayProposal.tomorrow(leftovers: open, events: [], settings: after.settings, now: "\(dpMon)T20:00") else {
        throw CheckFailure(message: "kein Morgen-Vorschlag", location: "")
      }
      for (id, due) in m.due { _ = await svc.updateTask(id, TaskPatch(due: due)) }
      let tasks = await svc.state().tasks
      for b in m.blocks { try expectEqual(tasks.first { $0.id == b.taskId }?.due, b.start) }
    }
  }
}
