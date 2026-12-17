// Prüfungen zu Drauflosreden, Teil 2 (Oberfläche): Entprellen der Live-Liste mit eigener Zeit, stabile Zeilen,
// Abbruch und Notaus, endgültige Zerlegung, Doch anlegen, Wiederherstellen, Kalenderwahl, Verschiebe-Vorschlag, Tastatur.
// Die Grenze zum Kern (`RambleServices`) ist eine geskriptete Attrappe; der echte Kern wird in CaptureRambleChecks geprüft.
import Foundation
import TabyCore

private final class TestClock: TabyCore.Clock {
  var date = Date(timeIntervalSince1970: 1_800_000_000)
  func now() -> Date { date }
  func advance(_ s: TimeInterval) { date = date.addingTimeInterval(s) }
}

private struct RambleFail: Error { let message: String }

@MainActor
private final class RambleFake: RambleServices {
  var liveCalls: [(text: String, protecting: Set<String>, final: Bool)] = []
  var liveScript: (String, Bool) -> ToolResult<[CaptureProposal]> = { _, _ in .ok([]) }
  var calendars: [CaptureCalendar] = []
  var calendarCalls: [(id: String, calendar: String)] = []
  var calendarResult: ToolResult<CaptureProposal>?
  var slots: [String: CaptureSlot] = [:]
  var timeCalls: [(id: String, start: String)] = []
  var timeResult: ToolResult<CaptureProposal>?
  var restored: [String] = []
  var undoCalls: [String] = []
  var undoResult: ToolResult<String> = .ok("Aufgabe angelegt")
  var restoreFail: String?
  var undoFailIds: Set<String> = []

  func liveCaptureProposals(text: String, protecting: Set<String>, final: Bool) async -> ToolResult<[CaptureProposal]> {
    liveCalls.append((text, protecting, final))
    return liveScript(text, final)
  }
  func captureCalendars() async -> [CaptureCalendar] { calendars }
  func setCaptureCalendar(_ id: String, calendar: String) async -> ToolResult<CaptureProposal> {
    calendarCalls.append((id, calendar))
    return calendarResult ?? .failure(code: "INVALID", error: "Dieser Kalender ist nicht beschreibbar.")
  }
  func captureSlot(_ id: String) async -> ToolResult<CaptureSlot> { slots[id].map { .ok($0) } ?? .failure(code: "INVALID", error: "-") }
  func setCaptureTime(_ id: String, start: String) async -> ToolResult<CaptureProposal> {
    timeCalls.append((id, start))
    return timeResult ?? .failure(code: "NOT_FOUND", error: "weg")
  }
  var categoryResult: ToolResult<CaptureProposal> = .failure(code: "INVALID", error: "Diese Kategorie gibt es nicht.")
  func setCaptureCategory(_ id: String, category: String?) async -> ToolResult<CaptureProposal> { categoryResult }
  func addCategorizedTask(text: String, category: String?) async -> ToolResult<TabyTask> { .failure(code: "ERROR", error: "-") }
  func undoCaptured(_ id: String) async -> ToolResult<String> { undoCalls.append(id); if undoFailIds.contains(id) { return .failure(code: "EMPTY", error: "Nichts zum Rückgängigmachen.") }; return undoResult }
  func restoreCapture(_ proposal: CaptureProposal) async -> ToolResult<CaptureConfirmation> {
    restored.append(proposal.id)
    if let restoreFail { return .ok(CaptureConfirmation(created: [], failed: [(proposal.id, restoreFail)])) }
    return .ok(CaptureConfirmation(created: [proposal], failed: []))
  }
}

enum RambleLiveChecks {
  private static func p(_ id: String, _ kind: CaptureKind, _ title: String, when: String? = nil, conflicts: [String] = []) -> CaptureProposal {
    CaptureProposal(id: id, kind: kind, title: title, when: when, conflicts: conflicts)
  }

  private static let two = "Zahnarzt anrufen. Milch kaufen"

  @MainActor private static func rig(proposals: [CaptureProposal] = RambleChecks.seven)
    -> (stub: StubServices, fake: RambleFake, clock: TestClock, model: RambleModel) {
    let extra = RambleFake()
    let stub = StubServices()
    stub.rambleProposals = proposals
    let clock = TestClock()
    // „Warten“ lässt die Prüfzeit vorrücken, statt wirklich zu schlafen.
    let model = RambleModel(services: stub, extra: extra, clock: clock, sleeper: { s in clock.advance(s); await Task.yield() })
    return (stub, extra, clock, model)
  }

  @MainActor private static func wait(_ cond: @MainActor () -> Bool) async {
    for _ in 0..<300 where !cond() { try? await Task.sleep(nanoseconds: 10_000_000) }
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Live-Liste (Regel): Satzende oder Pause, mindestens 3 s Abstand, spätestens nach 8 s, nie ohne neuen Text") {
        var g = RambleLiveGate()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        try expectEqual(g.feed("   ", now: t0), .idle)
        // Mitten im Satz: erst Pause abwarten.
        guard case .wait(let w1) = g.feed("Zahnarzt anrufen und", now: t0) else { throw RambleFail(message: "warten erwartet") }
        try expectEqual(w1, 1.5)
        try expectEqual(g.decide(t0.addingTimeInterval(1.5)), .run)
        // Weitersprechen setzt die Pause zurück.
        guard case .wait(let w2) = g.feed("Zahnarzt anrufen und Milch", now: t0.addingTimeInterval(1)) else { throw RambleFail(message: "warten") }
        try expectEqual(w2, 1.5)
        // Satzende: sofort.
        try expectEqual(g.feed("Zahnarzt anrufen. Milch kaufen.", now: t0.addingTimeInterval(1.2)), .run)
        g.ran(at: t0.addingTimeInterval(1.2))
        try expectEqual(g.decide(t0.addingTimeInterval(1.3)), .idle, "gleicher Text: kein neuer Lauf")
        // Neuer Satz kurz danach: mindestens 3 s Abstand.
        guard case .wait(let w3) = g.feed("Zahnarzt anrufen. Milch kaufen. Folien.", now: t0.addingTimeInterval(2)) else { throw RambleFail(message: "Abstand") }
        try expect(abs(w3 - 2.2) < 0.001, "3 s nach dem letzten Lauf: \(w3)")
        try expectEqual(g.decide(t0.addingTimeInterval(4.2)), .run)
        // Ohne Pause und ohne Satzende läuft es spätestens nach 8 s.
        var h = RambleLiveGate()
        _ = h.feed("a", now: t0)
        var last = h.feed("a b", now: t0.addingTimeInterval(1))
        for i in 2...9 { last = h.feed("a b c d e f g h i j".prefix(i * 2 + 1).description, now: t0.addingTimeInterval(Double(i))) }
        try expectEqual(last, .run, "nach 8 s Dauersprechen")
      },

      CheckCase("Live-Liste: Entprellen am Modell – Mehr-Dinge-Text löst höchstens alle 3 s einen Lauf aus, ein Gedanke keinen") {
        let r = rig()
        r.fake.liveScript = { _, _ in .ok([RambleLiveChecks.p("a", .task, "Zahnarzt anrufen"), RambleLiveChecks.p("c", .task, "Milch kaufen")]) }
        r.model.beginLive()
        r.model.liveFeed("Zahnarzt anrufen")  // ein Gedanke
        r.model.liveFeed("Zahnarzt anrufen und noch")
        try? await Task.sleep(nanoseconds: 50_000_000)
        try expectEqual(r.fake.liveCalls.count, 0, "ein Gedanke bleibt ohne Liste")
        r.model.liveFeed(two)  // Pause abwarten (1,5 s)
        await wait { r.fake.liveCalls.count == 1 }
        try expectEqual(r.fake.liveCalls.count, 1)
        try expectEqual(r.fake.liveCalls[0].final, false)
        try expectEqual(r.model.phase, .live)
        try expectEqual(r.model.proposals.map(\.id), ["a", "c"])
        // Zwei Sätze schnell hintereinander: höchstens ein weiterer Lauf, und der erst nach dem Mindestabstand.
        let before = r.clock.now()
        r.model.liveFeed(two + ". Folien fertig.")
        r.model.liveFeed(two + ". Folien fertig. Rückruf.")
        await wait { r.fake.liveCalls.count == 2 }
        try expectEqual(r.fake.liveCalls.count, 2)
        try expect(r.clock.now().timeIntervalSince(before) >= 2.9, "mindestens 3 s seit dem letzten Lauf")
        try expectEqual(r.fake.liveCalls[1].text, two + ". Folien fertig. Rückruf.")
        let id = r.stub.rambleConfirmed.count
        try expectEqual(id, 0, "nichts angelegt")
      },

      CheckCase("Live-Liste: Zeilen bleiben stabil, Abgewähltes bleibt abgewählt und wird geschützt, Neues ist gewählt") {
        let r = rig()
        var round = 0
        r.fake.liveScript = { _, _ in
          round += 1
          var l = [RambleLiveChecks.p("a", .task, "Zahnarzt anrufen"), RambleLiveChecks.p("c", .task, "Milch kaufen")]
          if round > 1 { l.append(RambleLiveChecks.p("d", .task, "Folien fertig machen")) }
          return .ok(l)
        }
        r.model.beginLive()
        r.model.liveFeed(two + ".")
        await wait { r.model.phase == .live }
        try expectEqual(r.model.selected, ["a", "c"])
        r.model.toggle("a")  // abwählen
        r.model.liveFeed(two + ". Folien fertig machen.")
        await wait { r.fake.liveCalls.count == 2 }
        await wait { r.model.proposals.count == 3 }
        try expectEqual(r.model.proposals.map(\.id), ["a", "c", "d"])
        try expectEqual(r.model.selected, ["c", "d"], "a bleibt abgewählt, d ist neu und gewählt")
        try expect(r.fake.liveCalls[1].protecting.contains("a"), "abgewählte Zeile ist dem Kern als geschützt gemeldet")
      },

      CheckCase("Live-Liste: Ende des Diktats – endgültige Zerlegung mit Modell, Auswahl bleibt, Überschneidung entzieht den Haken, Kalender und Vorschläge laden") {
        let r = rig()
        r.fake.calendars = [CaptureCalendar(id: "local", name: "Lokal", isDefault: true), CaptureCalendar(id: "work", name: "CalDAV-Kalender", isDefault: false)]
        r.fake.slots["b"] = .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00")
        r.fake.liveScript = { _, final in
          final ? .ok(RambleChecks.seven)
                : .ok([RambleLiveChecks.p("a", .task, "Zahnarzt anrufen"), RambleLiveChecks.p("b", .event, "Angebot besprechen", when: "2026-12-16T15:00")])
        }
        r.model.beginLive()
        r.model.liveFeed(RambleChecks.heard)
        await wait { r.model.phase == .live }
        r.model.toggle("a")
        await r.model.finishLive(RambleChecks.heard)
        try expectEqual(r.fake.liveCalls.last?.final, true)
        try expectEqual(r.model.phase, .list)
        try expect(!r.model.finalizing && !r.model.liveActive, "Live ist vorbei")
        try expect(!r.model.selected.contains("a"), "Abgewähltes bleibt abgewählt")
        try expect(!r.model.selected.contains("b"), "neue Überschneidung: nicht gewählt")
        try expect(r.model.selected.contains("c") && r.model.selected.contains("g"), "Neues ohne Überschneidung gewählt")
        try expectEqual(r.model.calendars.count, 2)
        try expectEqual(r.model.slots["b"], .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00"))
        try expect(r.stub.rambleConfirmed.isEmpty, "nichts angelegt")
        // Ein Gedanke ohne Zeilen: kein Live-Ablauf, nichts passiert.
        let r2 = rig()
        r2.model.beginLive()
        await r2.model.finishLive("Zahnarzt anrufen")
        try expectEqual(r2.model.phase, .idle)
        try expect(r2.stub.rambleTexts.isEmpty, "kein Zerlegen")
      },

      CheckCase("Live-Liste: Abbruch und Notaus beenden das Mitwachsen") {
        let r = rig()
        r.fake.liveScript = { _, _ in .ok([RambleLiveChecks.p("a", .task, "Zahnarzt anrufen")]) }
        r.model.beginLive()
        r.model.liveFeed(two + ".")
        await wait { r.model.phase == .live }
        r.model.discard()  // Esc
        try expectEqual(r.model.phase, .idle)
        try expect(!r.model.liveActive, "beendet")
        let calls = r.fake.liveCalls.count
        r.model.liveFeed(two + ". Mehr. Und mehr.")
        try? await Task.sleep(nanoseconds: 50_000_000)
        try expectEqual(r.fake.liveCalls.count, calls, "kein Lauf mehr nach Abbruch")
        try expectEqual(r.stub.rambleDiscards, 1)
        // Notaus mitten im Diktat: Zeilen bleiben lesbar (als Liste), es wächst nichts mehr.
        let n = rig()
        n.fake.liveScript = { _, _ in .ok([RambleLiveChecks.p("a", .task, "Zahnarzt anrufen")]) }
        n.model.beginLive()
        n.model.liveFeed(two + ".")
        await wait { n.model.phase == .live }
        n.model.stopLive()
        try expectEqual(n.model.phase, .list)
        let c2 = n.fake.liveCalls.count
        n.model.liveFeed(two + ". Mehr. Und mehr.")
        try? await Task.sleep(nanoseconds: 50_000_000)
        try expectEqual(n.fake.liveCalls.count, c2)
        await n.model.finishLive("x")
        try expectEqual(n.fake.liveCalls.count, c2, "nach Notaus keine endgültige Zerlegung")
        // Der Kern meldet LOCKED mitten im Lauf: Sperre erkannt, Mitwachsen endet.
        let k = rig()
        k.fake.liveScript = { _, _ in .failure(code: "LOCKED", error: "angehalten") }
        k.model.beginLive()
        k.model.liveFeed(two + ".")
        await wait { k.model.lockedSeen }
        try expect(k.model.lockedSeen && !k.model.liveActive, "LOCKED beendet das Mitwachsen")
        // Notaus bei der endgültigen Zerlegung: die Live-Zeilen bleiben als Liste, nichts wird angelegt.
        let f = rig()
        var first = true
        f.fake.liveScript = { _, final in
          if !final { return .ok([RambleLiveChecks.p("a", .task, "Zahnarzt anrufen")]) }
          first = false
          return .failure(code: "LOCKED", error: "angehalten")
        }
        f.model.beginLive()
        f.model.liveFeed(two + ".")
        await wait { f.model.phase == .live }
        await f.model.finishLive(two)
        try expect(!first && f.model.lockedSeen, "Sperre bei der endgültigen Zerlegung erkannt")
        try expectEqual(f.model.phase, .list)
        try expectEqual(f.model.proposals.map(\.id), ["a"])
        try expect(f.stub.rambleConfirmed.isEmpty, "nichts angelegt")
      },

      CheckCase("Doch anlegen: ein abgewählter und ein abgelehnter Vorschlag lassen sich nach dem Anlegen noch anlegen") {
        let r = rig()
        r.model.sort(RambleChecks.heard)
        await wait { r.model.phase == .list }
        r.model.toggle("g")
        r.model.declineConflict("b")
        await r.model.create(all: false)
        try expectEqual(r.model.skipped.map(\.id), ["b", "g"])
        try expect(!r.model.created.contains { $0.id == "b" }, "Termin noch nicht angelegt")
        await r.model.createLater("b")
        try expectEqual(r.stub.rambleConfirmed.last ?? [], ["b"])
        try expect(r.model.created.contains { $0.id == "b" }, "Termin jetzt angelegt")
        try expectEqual(r.model.skipped.map(\.id), ["g"])
        await r.model.createLater("g")
        try expectEqual(r.stub.rambleConfirmed.last ?? [], ["g"])
        try expect(r.model.skipped.isEmpty, "nichts mehr offen")
        try expectEqual(r.model.created.count, 7)
        // Notaus: „Doch anlegen“ wird abgelehnt, nichts entsteht.
        let l = rig()
        l.model.sort(RambleChecks.heard)
        await wait { l.model.phase == .list }
        l.model.toggle("g")
        await l.model.create(all: false)
        l.stub.stopped = true
        await l.model.createLater("g")
        try expect(l.model.lockedSeen, "Sperre erkannt")
        try expect(!l.model.created.contains { $0.id == "g" }, "nichts angelegt")
      },

      CheckCase("Wiederherstellen: zurückgenommene Einträge werden einzeln oder alle neu angelegt, Fehler stehen ehrlich da") {
        let r = rig()
        r.model.sort(RambleChecks.heard)
        await wait { r.model.phase == .list }
        r.model.selected = ["a", "f"]
        await r.model.create(all: false)
        r.stub.rambleUndos = [.ok("Notiz angelegt"), .ok("Aufgabe angelegt")]
        await r.model.undoAll()
        try expect(r.model.undone, "alle zurückgenommen")
        try expectEqual(r.model.undoneIds, ["a", "f"])
        await r.model.restore("a")
        try expectEqual(r.fake.restored, ["a"])
        try expectEqual(r.model.undoneIds, ["f"])
        try expect(!r.model.undone, "nur noch einer zurückgenommen")
        r.fake.restoreFail = "Der Termin überschneidet sich mit einem bestehenden Termin."
        await r.model.restoreAll()
        try expectEqual(r.model.undoneIds, ["f"], "bleibt zurückgenommen")
        try expect(r.model.notice?.contains("nicht wiederherstellen") == true, r.model.notice ?? "nil")
        r.fake.restoreFail = nil
        await r.model.restoreAll()
        try expect(r.model.undoneIds.isEmpty, "alle wiederhergestellt")
        try expectEqual(r.model.created.count, 2, "keine Doppelten in der Zusammenfassung")
        // Teilweises Rückgängig: nur der gemeldete Schritt gilt als zurückgenommen.
        let q = rig()
        q.model.sort(RambleChecks.heard)
        await wait { q.model.phase == .list }
        q.model.selected = ["a", "f"]
        await q.model.create(all: false)
        q.fake.undoFailIds = ["f"]
        await q.model.undoAll()
        try expectEqual(q.model.undoneIds, ["a"])
        try expect(q.model.notice != nil, "Hinweis")
      },

      CheckCase("Anderer Kalender: Wahl nur mit mehr als einem beschreibbaren, Fehlschlag mit anderem Kalender erneut, Fehler an der Zeile") {
        let r = rig()
        r.fake.calendars = [CaptureCalendar(id: "local", name: "Lokal", isDefault: true)]
        r.model.sort(RambleChecks.heard)
        await wait { r.model.phase == .list }
        try expect(!r.model.offersCalendars, "ein Kalender: keine Wahl")
        let r2 = rig()
        r2.fake.calendars = [CaptureCalendar(id: "local", name: "Lokal", isDefault: true), CaptureCalendar(id: "work", name: "Arbeit", isDefault: false)]
        r2.model.sort(RambleChecks.heard)
        await wait { r2.model.phase == .list }
        try expect(r2.model.offersCalendars, "zwei Kalender: Wahl")
        let event = RambleChecks.seven[1]
        try expectEqual(r2.model.calendarName(event), "Lokal")
        try expectEqual(r2.model.otherCalendars(event).map(\.id), ["work"])
        // Ablehnung des Kerns (nicht beschreibbar): Fehler an der Zeile, Vorschlag unverändert.
        await r2.model.setCalendar("b", "ics1")
        try expectEqual(r2.model.rowErrors["b"], "Dieser Kalender ist nicht beschreibbar.")
        var moved = event
        moved.calendar = "work"
        r2.fake.calendarResult = .ok(moved)
        await r2.model.setCalendar("b", "work")
        try expectEqual(r2.model.proposals.first { $0.id == "b" }?.calendar, "work")
        try expectEqual(r2.model.calendarName(r2.model.proposals[1]), "Arbeit")
        try expect(!r2.model.selected.contains("b"), "mit Überschneidung bleibt der Haken weg")
        try expect(r2.stub.rambleConfirmed.isEmpty, "Wahl legt nichts an")
        // Fehlgeschlagener Termin: „Anderen Kalender“ wechselt und legt erneut an.
        r2.stub.rambleConfirmFail = ["b": "Kalender „Arbeit“ ist nur lesbar."]
        r2.model.acceptConflict("b")
        await r2.model.create(all: true)
        try expectEqual(r2.model.failures.map(\.id), ["b"])
        r2.stub.rambleConfirmFail = [:]
        await r2.model.retry("b", calendar: "work")
        try expectEqual(r2.fake.calendarCalls.last?.calendar, "work")
        try expectEqual(r2.stub.rambleConfirmed.last ?? [], ["b"])
        try expect(r2.model.failures.isEmpty, "Fehler weg")
      },

      CheckCase("Verschiebe-Vorschlag: ein Klick übernimmt die Zeit und wählt an; kein Slot wird ehrlich gesagt; nichts wird angelegt") {
        let r = rig()
        r.fake.slots["b"] = .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00")
        r.model.sort(RambleChecks.heard)
        await wait { r.model.phase == .list }
        try expectEqual(r.model.slots["b"], .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00"))
        let t = RambleLogic.slotText(r.model.slots["b"]!)
        try expectEqual(t.action, "16:00 nehmen")
        try expect(t.line.contains("16:00–17:00"), t.line)
        r.fake.timeResult = .ok(p("b", .event, "Angebot besprechen", when: "2026-12-16T16:00"))
        await r.model.takeSlot("b")
        try expectEqual(r.fake.timeCalls.last?.start, "2026-12-16T16:00")
        try expectEqual(r.model.proposals.first { $0.id == "b" }?.when, "2026-12-16T16:00")
        try expect(r.model.selected.contains("b"), "übernommen und angekreuzt")
        try expect(r.model.slots["b"] == nil, "kein Vorschlag mehr ohne Überschneidung")
        try expect(r.stub.rambleConfirmed.isEmpty, "nichts angelegt ohne Bestätigung")
        // Kein Slot: Satz, kein Knopf, takeSlot tut nichts.
        let n = rig()
        n.fake.slots["b"] = .none(reason: "Am gleichen Tag ist bis 18:00 nichts mehr frei.")
        n.model.sort(RambleChecks.heard)
        await wait { n.model.phase == .list }
        let nt = RambleLogic.slotText(try expectNotNil(n.model.slots["b"]))
        try expect(nt.action == nil && nt.line.contains("nichts mehr frei"), nt.line)
        await n.model.takeSlot("b")
        try expect(n.fake.timeCalls.isEmpty, "kein Aufruf ohne Slot")
        // Der Kern lehnt ab (Notaus): Sperre erkannt, Zeile bleibt.
        let k = rig()
        k.fake.slots["b"] = .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00")
        k.fake.timeResult = .failure(code: "LOCKED", error: "angehalten")
        k.model.sort(RambleChecks.heard)
        await wait { k.model.phase == .list }
        await k.model.takeSlot("b")
        try expect(k.model.lockedSeen, "Sperre erkannt")
        try expectEqual(k.model.proposals.first { $0.id == "b" }?.when, "2026-12-16T15:00")
      },

      CheckCase("Tastatur in der Liste: Pfeile wandern ohne Umlauf, Leertaste setzt den Haken") {
        let ids = ["a", "b", "c"]
        try expectEqual(RambleLogic.moveCursor(ids: ids, current: nil, delta: 1), "a")
        try expectEqual(RambleLogic.moveCursor(ids: ids, current: nil, delta: -1), "c")
        try expectEqual(RambleLogic.moveCursor(ids: ids, current: "a", delta: 1), "b")
        try expectEqual(RambleLogic.moveCursor(ids: ids, current: "c", delta: 1), "c")
        try expectEqual(RambleLogic.moveCursor(ids: ids, current: "a", delta: -1), "a")
        try expectEqual(RambleLogic.moveCursor(ids: [], current: nil, delta: 1), nil)
        let r = rig()
        r.model.sort(RambleChecks.heard)
        await wait { r.model.phase == .list }
        r.model.toggleCursor()  // ohne Zeiger: nichts
        try expectEqual(r.model.selectedCount, 6)
        r.model.moveCursor(1)
        try expectEqual(r.model.cursor, "a")
        r.model.toggleCursor()
        try expect(!r.model.selected.contains("a"), "abgewählt")
        r.model.toggleCursor()
        try expect(r.model.selected.contains("a"), "wieder gewählt")
        r.model.moveCursor(1)
        r.model.toggleCursor()  // Zeile b hat eine Überschneidung: Haken = ausdrücklich
        try expect(r.model.selected.contains("b"), "ausdrücklich gewählt")
        try expect(r.stub.rambleConfirmed.isEmpty, "Tasten legen nichts an")
      },
    ]
  }
}
