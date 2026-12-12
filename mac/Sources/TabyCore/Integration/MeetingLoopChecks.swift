// Meeting-Schleife (H6) gegen den echten Kern: Vorher-Karte einmal, Nachher-Karte einmal, beides über den Kanal
// und über einen „Neustart“ hinweg; nach dem Termin-Ende „Als Nächstes“, aber nie im Fokus und nie vor der Nachbereitung.
import Foundation

enum MeetingLoopChecks {
  /// „Neustart“: Laufzeit-Zustand weg, Speicher (Kanal-Gedächtnis) bleibt.
  @MainActor private static func restart(_ svc: CoreServices) {
    svc.p4.handledMeetings = []; svc.p4.suggestions = nil; svc.p4.meeting = nil; svc.p4.pendingSuggestions = []
  }
  @MainActor private static func prompts(_ log: IntegrationEventLog, _ phase: MeetingBrief.Phase) -> Int {
    log.events.filter { if case .meetingPrompt(let b) = $0 { return b.phase == phase }; return false }.count
  }
  @MainActor private static func nextUps(_ log: IntegrationEventLog) -> [TabyNotification] {
    log.flashes.filter { $0.title.hasPrefix("Als Nächstes: ") }
  }

  @MainActor static var integration: [CheckCase] { [
    CheckCase("Meeting-Schleife: Vorher-Karte 5 Min vorher genau einmal, auch nach Neustart nicht wieder") {
      let rig = try IntegrationRig()
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Design Review", start: "2026-10-12T08:05", end: "2026-10-12T09:00")))
      await rig.svc.packageFourTick()
      try expectEqual(prompts(rig.log, .upcoming), 1, "Karte kommt")
      await rig.svc.packageFourTick()
      try expectEqual(prompts(rig.log, .upcoming), 1, "kein Doppel")
      restart(rig.svc)
      try rig.goTo("2026-10-12T08:02")
      await rig.svc.packageFourTick()
      try expectEqual(prompts(rig.log, .upcoming), 1, "nach Neustart nicht noch einmal")
      let after = await rig.svc.state().meeting
      try expect(after == nil, "keine Karte")
    },
    CheckCase("Meeting-Schleife: Nachher-Karte einmal; nach Neustart nichts erneut") {
      let rig = try IntegrationRig()
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Kundentermin", start: "2026-10-12T08:30", end: "2026-10-12T09:15")))
      try rig.goTo("2026-10-12T09:20")
      await rig.svc.packageFourTick()
      try expectEqual(prompts(rig.log, .ended), 1)
      restart(rig.svc)
      await rig.svc.packageFourTick()
      try expectEqual(prompts(rig.log, .ended), 1, "nicht noch einmal")
      let after = await rig.svc.state().meeting
      try expect(after == nil, "keine Karte")
    },
    CheckCase("Meeting-Schleife: kurzer Termin vorbei → „Als Nächstes“ einmal, auch nach Neustart nicht wieder") {
      let rig = try IntegrationRig()
      _ = await rig.svc.addTask(title: "Steuer machen", notes: nil, due: nil)
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Standup", start: "2026-10-12T08:30", end: "2026-10-12T08:40")))
      try rig.goTo("2026-10-12T08:35")
      await rig.svc.packageFourTick()
      try expect(nextUps(rig.log).isEmpty, "Termin läuft noch")
      try rig.goTo("2026-10-12T08:41")
      await rig.svc.packageFourTick()
      try expectEqual(nextUps(rig.log).map(\.title), ["Als Nächstes: Steuer machen"])
      try expect(nextUps(rig.log).first?.taskId != nil, "Aufgabe hängt an der Karte")
      await rig.svc.packageFourTick()
      restart(rig.svc)
      await rig.svc.packageFourTick()
      try expectEqual(nextUps(rig.log).count, 1, "weder Doppel noch erneut nach Neustart")
    },
    CheckCase("Meeting-Schleife: Nachbereitung geht vor – „Als Nächstes“ erst nach ihrem Schließen und der Drosselung") {
      let rig = try IntegrationRig()
      _ = await rig.svc.addTask(title: "Steuer machen", notes: nil, due: nil)
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Kundentermin", start: "2026-10-12T08:30", end: "2026-10-12T09:15")))
      try rig.goTo("2026-10-12T09:20")
      await rig.svc.packageFourTick()
      let open = await rig.svc.state().meeting
      let meeting = try expectNotNil(open)
      try expect(nextUps(rig.log).isEmpty, "Karte offen: noch kein Vorschlag")
      await rig.svc.dismissMeeting(meeting.id)
      try rig.goTo("2026-10-12T09:25")
      await rig.svc.packageFourTick()
      try expect(nextUps(rig.log).isEmpty, "Drosselung: höchstens eine Karte je 30 Min")
      try rig.goTo("2026-10-12T09:51")
      await rig.svc.packageFourTick()
      try expectEqual(nextUps(rig.log).count, 1, "danach kommt er")
    },
    CheckCase("Meeting-Schleife: nichts im Fokus – weder jetzt noch später") {
      let rig = try IntegrationRig()
      guard case .ok(let task) = await rig.svc.addTask(title: "Steuer machen", notes: nil, due: nil) else {
        throw CheckFailure(message: "Aufgabe fehlt", location: "")
      }
      _ = await rig.svc.addEvent(AddEventRequest(event: NewEvent(title: "Standup", start: "2026-10-12T08:30", end: "2026-10-12T08:40")))
      try rig.goTo("2026-10-12T08:41")
      _ = await rig.svc.startFocus(taskId: task.id, minutes: 25)
      await rig.svc.packageFourTick()
      try expect(nextUps(rig.log).isEmpty, "im Fokus keine Karte")
    },
  ] }
}
