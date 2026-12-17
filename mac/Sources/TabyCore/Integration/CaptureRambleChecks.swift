// Prüfungen zu Drauflosreden, Teil 2: Live-Zusammenführung (stabile Zeilen, geschützte Zeilen, endgültige Zerlegung),
// Kalenderwahl (nur beschreibbare), Verschiebe-Vorschlag (nächster freier Slot, kein Slot, Arbeitszeitende),
// Doch anlegen / Wiederherstellen. Heute ist Montag 2026-10-12 08:00; „Mittwoch“ = 2026-10-14, Team-Runde 15:00–16:00.
import Foundation

/// Kalender-Attrappe an der Grenze: schreibbar oder nicht, merkt sich ihre Termine.
final class RambleFakeCalendar: CalendarProvider, @unchecked Sendable {
  let id: String
  let kind: CalendarSourceKind
  let canWrite: Bool
  var events: [CalendarEvent]
  init(id: String, kind: CalendarSourceKind, canWrite: Bool, events: [CalendarEvent] = []) {
    self.id = id; self.kind = kind; self.canWrite = canWrite; self.events = events
  }
  func listEvents(from: String, to: String) async throws -> [CalendarEvent] { events }
  func createEvent(_ e: NewEvent) async throws -> CalendarEvent {
    guard canWrite else { throw CalendarError.notWritable(id) }
    let ev = CalendarEvent(id: UUID().uuidString, sourceId: id, title: e.title, start: e.start, end: e.end, notes: e.notes)
    events.append(ev)
    return ev
  }
  func deleteEvent(id: String) async throws { events.removeAll { $0.id == id } }
  func healthCheck() async -> HealthResult { HealthResult(ok: true) }
}

enum CaptureRambleChecks {
  typealias C = CaptureProposalChecks

  @MainActor static func ids(_ p: [CaptureProposal]) -> [String] { p.map(\.id) }

  @MainActor static func live(_ svc: CoreServices, _ text: String, protecting: Set<String> = [], final: Bool = false) async throws -> [CaptureProposal] {
    guard case .ok(let p) = await svc.liveCaptureProposals(text: text, protecting: protecting, final: final) else {
      throw CheckFailure(message: "Live-Liste fehlgeschlagen", location: "")
    }
    return p
  }

  /// Rig mit lokalem Kalender, einem zweiten beschreibbaren („work“) und einem nur lesbaren („ics1“).
  @MainActor static func calendarRig(_ reply: String? = nil) async throws -> (rig: IntegrationRig, work: RambleFakeCalendar, ics: RambleFakeCalendar) {
    let rig: IntegrationRig
    if let reply { rig = try await C.rig(reply) } else { rig = try IntegrationRig() }
    let work = RambleFakeCalendar(id: "work", kind: .caldav, canWrite: true)
    let ics = RambleFakeCalendar(id: "ics1", kind: .ics, canWrite: false)
    rig.svc.calendarAccess = ProviderCalendarAccess(
      providers: [StoreLocalCalendarProvider(events: rig.svc.store.events), work, ics], defaultWriteId: EventsRepository.localSourceId)
    return (rig, work, ics)
  }

  @MainActor static var integration: [CheckCase] {
    [
      CheckCase("Live-Liste: Zeilen bleiben stabil, wachsen mit, ohne Kalenderprüfung, nichts wird angelegt") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let one = try await live(svc, "Zahnarzt anrufen. Milch")
        try expectEqual(one.map(\.title), ["Zahnarzt anrufen", "Milch"])
        let two = try await live(svc, "Zahnarzt anrufen. Milch kaufen. Mittwoch 15 Uhr mit Jonas wegen Angebot")
        try expectEqual(two.count, 3)
        try expectEqual(Array(ids(two).prefix(2)), ids(one), "bekannte Zeilen behalten ihre Kennung")
        try expectEqual(two[1].title, "Milch kaufen")
        try expectEqual(two[2].kind, .event)
        try expect(two[2].conflicts.isEmpty, "Konflikte erst nach dem Sprechen")
        // Gleicher Text noch einmal: nichts ändert sich.
        let again = try await live(svc, "Zahnarzt anrufen. Milch kaufen. Mittwoch 15 Uhr mit Jonas wegen Angebot")
        try expectEqual(again, two)
        let c = try await C.counts(svc)
        try expectEqual(c.tasks, 0); try expectEqual(c.notes, 0); try expectEqual(c.events, 1)
        try expect(rig.stub?.requests.isEmpty == true, "live nur der Parser: kein Modell-Aufruf")
        // Leerer Zwischenstand ändert nichts.
        let empty = try await live(svc, "   ")
        try expectEqual(empty, two)
      },

      CheckCase("Live-Liste: Geänderte und geschützte Zeilen werden nicht überschrieben, Verworfenes kommt nicht zurück") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let a = try await live(svc, "Zahnarzt anrufen. Milch kaufen")
        guard case .ok(let edited) = await svc.editCaptureProposal(a[0].id, kind: .note, when: nil) else {
          throw CheckFailure(message: "Ändern", location: "")
        }
        try expectEqual(edited.kind, .note)
        let b = try await live(svc, "Zahnarzt anrufen. Milch kaufen und Brot. Folien bis Freitag", protecting: [a[1].id])
        try expectEqual(b[0].kind, .note, "geänderte Zeile bleibt")
        try expectEqual(b[1].title, "Milch kaufen", "geschützte (abgewählte) Zeile behält ihren Titel")
        try expectEqual(b.count, 3)
        // Nach dem Verwerfen ist die Liste leer und nichts Altes kommt zurück.
        svc.discardCaptureProposals()
        let fresh = try await live(svc, "Folien bis Freitag. Rückruf")
        try expectEqual(fresh.count, 2)
        try expect(!ids(fresh).contains(a[0].id), "nach Verwerfen neue Kennungen")
      },

      CheckCase("Live-Liste: endgültige Zerlegung behält Kennungen und Änderungen, prüft jetzt den Kalender, legt nichts an") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let l = try await live(svc, "Zahnarzt anrufen. Mittwoch 15 Uhr mit Jonas wegen Angebot. Milch kaufen")
        try expectEqual(l.count, 3)
        guard case .ok(let note) = await svc.editCaptureProposal(l[0].id, kind: .note, when: nil) else {
          throw CheckFailure(message: "Ändern", location: "")
        }
        let final = try await live(svc, "Zahnarzt anrufen. Mittwoch 15 Uhr mit Jonas wegen Angebot. Milch kaufen", final: true)
        try expectEqual(final.count, 3)
        try expect(final.first { $0.id == note.id }?.kind == .note, "geänderte Zeile bleibt eine Notiz")
        let event = try expectNotNil(final.first { $0.kind == .event })
        try expectEqual(event.id, l[1].id)
        try expectEqual(event.conflicts.count, 1)
        let body = try expectNotNil(rig.stub?.requests.last?.body)
        try expect(body["tools"] == nil, "keine Werkzeuge")
        let c = try await C.counts(svc)
        try expectEqual(c.tasks, 0); try expectEqual(c.notes, 0); try expectEqual(c.events, 1)
        // Leere Endfassung: EMPTY; Notaus: LOCKED.
        guard case .failure(let code, _) = await svc.liveCaptureProposals(text: " ", protecting: [], final: true) else {
          throw CheckFailure(message: "EMPTY erwartet", location: "")
        }
        try expectEqual(code, "EMPTY")
        _ = await svc.emergencyStop()
        guard case .failure(let locked, _) = await svc.liveCaptureProposals(text: "Milch kaufen", protecting: [], final: false) else {
          throw CheckFailure(message: "LOCKED erwartet", location: "")
        }
        try expectEqual(locked, "LOCKED")
        svc.releaseEmergencyStop()
      },

      CheckCase("Live-Liste: Zusammenführen ordnet gleiche Zeilen richtig zu") {
        try expect(CaptureMerge.same("Milch", "Milch kaufen"), "wachsender Satz")
        try expect(CaptureMerge.same("Milch kaufen.", "milch kaufen"), "Satzzeichen und Schreibweise")
        try expect(CaptureMerge.same("mit Jonas wegen Angebot", "Jonas wegen Angebot"), "knapper formuliert")
        try expect(!CaptureMerge.same("Milch kaufen", "Brot kaufen"), "nur ein gemeinsames Wort")
        try expect(!CaptureMerge.same("", "Milch"), "leer")
        let e = CaptureProposal(id: "1", kind: .task, title: "Milch")
        let f = CaptureProposal(id: "x", kind: .task, title: "Milch kaufen")
        let live = CaptureMerge.merge(existing: [e], fresh: [f], protected: [], final: false)
        try expectEqual(live.map(\.id), ["1"]); try expectEqual(live[0].title, "Milch kaufen")
        let gone = CaptureMerge.merge(existing: [e], fresh: [CaptureProposal(id: "y", kind: .task, title: "Anderes")], protected: [], final: false)
        try expectEqual(gone.count, 2, "live: nichts verschwindet")
        let final = CaptureMerge.merge(existing: [e], fresh: [CaptureProposal(id: "y", kind: .task, title: "Anderes")], protected: [], final: true)
        try expectEqual(final.map(\.title), ["Anderes"], "final: ungeschützt ersetzt")
        let kept = CaptureMerge.merge(existing: [e], fresh: [CaptureProposal(id: "y", kind: .task, title: "Anderes")], protected: ["1"], final: true)
        try expectEqual(kept.map(\.title), ["Anderes", "Milch"], "final: geschützt bleibt")
      },

      CheckCase("Kalenderwahl: nur beschreibbare Kalender, Standard zuerst; gewählter Kalender bekommt den Termin") {
        let (rig, work, ics) = try await calendarRig(C.json)
        let svc = rig.svc
        let cals = await svc.captureCalendars()
        try expectEqual(cals.map(\.id), [EventsRepository.localSourceId, "work"])
        try expect(cals[0].isDefault && !cals[1].isDefault, "Standard zuerst")
        try expect(!cals.contains { $0.id == "ics1" }, "lesbarer Kalender wird nicht angeboten")
        let p = try await C.proposals(svc)
        let event = p[1]
        // Nicht beschreibbar / unbekannt / kein Termin: abgelehnt, nichts verändert.
        for bad in ["ics1", "gibt-es-nicht"] {
          guard case .failure(let code, _) = await svc.setCaptureCalendar(event.id, calendar: bad) else {
            throw CheckFailure(message: "INVALID erwartet für \(bad)", location: "")
          }
          try expectEqual(code, "INVALID")
        }
        guard case .failure(let c2, _) = await svc.setCaptureCalendar(p[0].id, calendar: "work") else {
          throw CheckFailure(message: "Aufgabe hat keinen Kalender", location: "")
        }
        try expectEqual(c2, "INVALID")
        guard case .ok(let chosen) = await svc.setCaptureCalendar(event.id, calendar: "work") else {
          throw CheckFailure(message: "Kalender wählen", location: "")
        }
        try expectEqual(chosen.calendar, "work")
        try expectEqual(chosen.conflicts.count, 1, "Konflikt-Prüfung lief neu (Team-Runde im lokalen Kalender)")
        try expect(work.events.isEmpty && ics.events.isEmpty, "bis zur Bestätigung nichts angelegt")
        guard case .ok(let done) = await svc.confirmCapture(ids: [event.id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        try expectEqual(done.created.count, 1)
        try expectEqual(work.events.map(\.title), [event.title], "Termin im gewählten Kalender")
        let local = await svc.listEvents(from: "2026-10-12", to: "2026-10-20").filter { $0.sourceId == EventsRepository.localSourceId }
        try expectEqual(local.count, 1, "lokal nur die Team-Runde")
      },

      CheckCase("Verschiebe-Vorschlag: nächste freie Zeit am selben Tag, gleiche Dauer; Übernehmen prüft neu, legt nichts an") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let p = try await C.proposals(svc)
        let event = p[1]
        try expectEqual(event.conflicts.count, 1)
        let s = svc.settings
        let expectedStart = try expectNotNil(CoreServices.addMinutes("2026-10-14T16:00", s.bufferMinutes))
        let expectedEnd = try expectNotNil(CoreServices.addMinutes(expectedStart, 60))
        guard case .ok(let slot) = await svc.captureSlot(event.id) else { throw CheckFailure(message: "Slot", location: "") }
        try expectEqual(slot, .free(start: expectedStart, end: expectedEnd))
        let c0 = try await C.counts(svc)
        try expectEqual(c0.events, 1, "Vorschlag legt nichts an")
        guard case .ok(let moved) = await svc.setCaptureTime(event.id, start: expectedStart) else { throw CheckFailure(message: "Zeit", location: "") }
        try expectEqual(moved.when, expectedStart)
        try expect(moved.conflicts.isEmpty, "an der neuen Zeit frei")
        let c1 = try await C.counts(svc)
        try expectEqual(c1.events, 1, "auch Übernehmen legt nichts an")
        // Ungültig und falsche Art.
        guard case .failure(let bad, _) = await svc.setCaptureTime(event.id, start: "2026-10-14") else { throw CheckFailure(message: "INVALID", location: "") }
        try expectEqual(bad, "INVALID")
        guard case .failure(let notEvent, _) = await svc.captureSlot(p[0].id) else { throw CheckFailure(message: "Aufgabe hat keinen Slot", location: "") }
        try expectEqual(notEvent, "INVALID")
        // Erst die Bestätigung legt an – ohne Überschneidung, also ohne „Trotzdem“.
        guard case .ok(let done) = await svc.confirmCapture(ids: [event.id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        try expectEqual(done.created.count, 1)
        let events = await svc.listEvents(from: "2026-10-12", to: "2026-10-20")
        try expect(events.contains { $0.start == expectedStart }, "Termin zur vorgeschlagenen Zeit")
      },

      CheckCase("Verschiebe-Vorschlag: kein Slot (Tag voll, Lücke zu kurz) sagt es ehrlich; Arbeitszeitende gilt") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let end = AutoPlanner.window(svc.settings, date: "2026-10-14").end
        // Tag bis Arbeitsende belegt.
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Workshop", start: "2026-10-14T16:00", end: "2026-10-14T\(end)")))
        var p = try await C.proposals(svc)
        guard case .ok(let none) = await svc.captureSlot(p[1].id) else { throw CheckFailure(message: "Slot", location: "") }
        guard case .none(let reason) = none else { throw CheckFailure(message: "kein Slot erwartet, war \(none)", location: "") }
        try expect(reason.contains(end), reason)
        // Lücke von nur 30 Minuten vor Arbeitsende: reicht für 60 Minuten nicht.
        let rig2 = try await C.rig(C.json)
        let end2 = AutoPlanner.window(rig2.svc.settings, date: "2026-10-14").end
        let short = try expectNotNil(CoreServices.addMinutes("2026-10-14T\(end2)", -30 - rig2.svc.settings.bufferMinutes))
        _ = await rig2.svc.addEvent(AddEventRequest(event: NewEvent(title: "Workshop", start: "2026-10-14T16:00", end: short)))
        p = try await C.proposals(rig2.svc)
        guard case .ok(let tooShort) = await rig2.svc.captureSlot(p[1].id) else { throw CheckFailure(message: "Slot", location: "") }
        guard case .none = tooShort else { throw CheckFailure(message: "30 Minuten reichen nicht, war \(tooShort)", location: "") }
        let c = try await C.counts(rig2.svc)
        try expectEqual(c.tasks, 0)
      },

      CheckCase("Verschiebe-Vorschlag: der Slot kann vor einem späteren Termin liegen (Lücke zwischen zwei Terminen)") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let s = svc.settings
        let gapStart = try expectNotNil(CoreServices.addMinutes("2026-10-14T16:00", s.bufferMinutes))
        let nextStart = try expectNotNil(CoreServices.addMinutes(gapStart, 60 + s.bufferMinutes))
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Spät", start: "2026-10-14T\(nextStart.suffix(5))", end: "2026-10-14T20:00")))
        let p = try await C.proposals(svc)
        guard case .ok(let slot) = await svc.captureSlot(p[1].id) else { throw CheckFailure(message: "Slot", location: "") }
        guard case .free(let start, _) = slot else { throw CheckFailure(message: "Lücke erwartet, war \(slot)", location: "") }
        try expectEqual(start, gapStart)
      },

      CheckCase("Doch anlegen und Wiederherstellen: nicht angelegte bleiben offen, zurückgenommene lassen sich neu anlegen") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let p = try await C.proposals(svc)
        // Nur die Aufgabe anlegen: Termin (Konflikt) und Notiz bleiben im Kern offen.
        guard case .ok(let first) = await svc.confirmCapture(ids: [p[0].id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        try expectEqual(first.created.map(\.id), [p[0].id])
        let c1 = try await C.counts(svc)
        try expectEqual(c1.tasks, 1); try expectEqual(c1.events, 1)
        // Doch anlegen: der Termin mit Überschneidung (ausdrücklich), danach die Notiz.
        guard case .ok(let late) = await svc.confirmCapture(ids: [p[1].id, p[2].id]) else { throw CheckFailure(message: "Doch anlegen", location: "") }
        try expectEqual(late.created.count, 2); try expect(late.failed.isEmpty, "keine Fehler")
        let c2 = try await C.counts(svc)
        try expectEqual(c2.events, 2); try expectEqual(c2.notes, 1)
        // Alles zurücknehmen, dann die Aufgabe wiederherstellen.
        for _ in 0..<3 { _ = await svc.undoLast() }
        let c3 = try await C.counts(svc)
        try expectEqual(c3.tasks, 0); try expectEqual(c3.notes, 0); try expectEqual(c3.events, 1)
        guard case .ok(let back) = await svc.restoreCapture(p[0]) else { throw CheckFailure(message: "Wiederherstellen", location: "") }
        try expectEqual(back.created.count, 1)
        let c4 = try await C.counts(svc)
        try expectEqual(c4.tasks, 1)
        try expectEqual(svc.currentUndoLabels().first, "Aufgabe angelegt")
        // Zweites Wiederherstellen derselben Aufgabe legt sie noch einmal an (kein Zurück-Zurück im Kern): ehrlich zwei.
        let audit = await svc.listAudit(limit: 50).filter { $0.tool == "add_task" && $0.confirmed && $0.ok }
        try expectEqual(audit.count, 2)
      },

      CheckCase("Wiederherstellen: ein Termin, der jetzt überschneidet, wird NICHT stillschweigend angelegt") {
        let rig = try IntegrationRig()
        let svc = rig.svc
        let p = try await C.proposals(svc, "Donnerstag 10 Uhr Zahnarzt")
        let event = try expectNotNil(p.first { $0.kind == .event })
        try expect(event.conflicts.isEmpty, "frei")
        guard case .ok = await svc.confirmCapture(ids: [event.id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        _ = await svc.undoLast()
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Blocker", start: "2026-10-15T10:00", end: "2026-10-15T11:00")))
        guard case .ok(let r) = await svc.restoreCapture(event) else { throw CheckFailure(message: "Wiederherstellen", location: "") }
        try expect(r.created.isEmpty, "nichts angelegt")
        try expectEqual(r.failed.count, 1)
        try expect(r.failed[0].message.contains("überschneidet"), r.failed[0].message)
        let events = await svc.listEvents(from: "2026-10-12", to: "2026-10-20")
        try expect(!events.contains { $0.title == event.title }, "kein Termin entstanden")
      },

      CheckCase("Live-Liste: zwei ähnliche Sätze bleiben zwei Zeilen (Brief an Anna / Brief an Jonas), live und final; Milch → Milch kaufen bleibt eine") {
        try expect(!CaptureMerge.same("Brief an Anna schreiben", "Brief an Jonas schreiben"), "Anna ≠ Jonas")
        try expect(CaptureMerge.same("Milch", "Milch kaufen"), "wachsender Satz")
        try expect(CaptureMerge.same("mit Jonas wegen Angebot", "Jonas wegen Angebot"), "knapper formuliert")
        let rig = try await C.rig("""
          {"items":[{"kind":"task","title":"Brief an Anna schreiben"},{"kind":"task","title":"Brief an Jonas schreiben"}]}
          """)
        let svc = rig.svc
        let one = try await live(svc, "Brief an Anna schreiben.")
        try expectEqual(one.count, 1)
        let two = try await live(svc, "Brief an Anna schreiben. Brief an Jonas schreiben")
        try expectEqual(two.count, 2, "live: zwei Zeilen")
        try expectEqual(two[0].id, one[0].id)
        let final = try await live(svc, "Brief an Anna schreiben. Brief an Jonas schreiben", final: true)
        try expectEqual(final.map(\.title), ["Brief an Anna schreiben", "Brief an Jonas schreiben"])
        try expectEqual(final.map(\.id), two.map(\.id), "final: Kennungen bleiben")
        let m = try await live(svc, "Milch", final: false)
        let m2 = try await live(svc, "Milch kaufen", final: false)
        try expect(m2.contains { $0.title == "Milch kaufen" } && m2.count == m.count, "Milch → Milch kaufen: dieselbe Zeile")
      },

      CheckCase("Rückgängig je Eintrag: nur dieser Eintrag; Wiederherstellen nur nach Rückgängig, nie doppelt") {
        let rig = try await C.rig(C.json)
        let svc = rig.svc
        let p = try await C.proposals(svc)
        guard case .ok(let done) = await svc.confirmCapture(ids: [p[0].id, p[2].id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        try expectEqual(done.undoIds.count, 2)
        // Noch angelegt: Wiederherstellen wird abgelehnt, nichts doppelt.
        guard case .failure(let code, _) = await svc.restoreCapture(p[0]) else { throw CheckFailure(message: "STILL_CREATED erwartet", location: "") }
        try expectEqual(code, "STILL_CREATED")
        let c1 = try await C.counts(svc)
        try expectEqual(c1.tasks, 1); try expectEqual(c1.notes, 1)
        // Nur die Aufgabe zurücknehmen: die Notiz bleibt (auch wenn sie nicht oben auf dem Stapel liegt).
        guard case .ok = await svc.undoCaptured(p[0].id) else { throw CheckFailure(message: "Rückgängig", location: "") }
        let c2 = try await C.counts(svc)
        try expectEqual(c2.tasks, 0); try expectEqual(c2.notes, 1)
        guard case .failure(let again, _) = await svc.undoCaptured(p[0].id) else { throw CheckFailure(message: "ALREADY erwartet", location: "") }
        try expectEqual(again, "ALREADY")
        guard case .ok(let back) = await svc.restoreCapture(p[0]) else { throw CheckFailure(message: "Wiederherstellen", location: "") }
        try expectEqual(back.created.count, 1)
        let c3 = try await C.counts(svc)
        try expectEqual(c3.tasks, 1)
        // Nach dem Wiederherstellen ist er wieder „angelegt“.
        guard case .failure(let c4, _) = await svc.restoreCapture(p[0]) else { throw CheckFailure(message: "STILL_CREATED erwartet", location: "") }
        try expectEqual(c4, "STILL_CREATED")
        guard case .failure(let nf, _) = await svc.undoCaptured("gibt-es-nicht") else { throw CheckFailure(message: "NOT_FOUND", location: "") }
        try expectEqual(nf, "NOT_FOUND")
      },

      CheckCase("Zwei schnelle Änderungen (Kalender und Zeit) überschreiben sich nicht") {
        let (rig, _, _) = try await calendarRig(C.json)
        let svc = rig.svc
        let p = try await C.proposals(svc)
        let event = p[1]
        async let cal = svc.setCaptureCalendar(event.id, calendar: "work")
        async let time = svc.setCaptureTime(event.id, start: "2026-10-14T17:30")
        _ = await (cal, time)
        let now = try await live(svc, "   ")  // leerer Zwischenstand liefert den aktuellen Stand
        let e = try expectNotNil(now.first { $0.id == event.id })
        try expectEqual(e.calendar, "work", "Kalenderwahl bleibt")
        try expectEqual(e.when, "2026-10-14T17:30", "Zeit bleibt")
        try expect(e.conflicts.isEmpty, "Überschneidung zur neuen Zeit neu geprüft")
      },

      CheckCase("Kategorie: Vorschlag und Schnellerfassung setzen sie beim Anlegen (nur bekannte, nur Aufgaben), Rückgängig geht") {
        let rig = try IntegrationRig()
        let svc = rig.svc
        let p = try await C.proposals(svc, "Zahnarzt anrufen. Notiz: Idee fürs Logo")
        try expectEqual(p.map(\.kind), [.task, .note])
        guard case .failure(let unknown, _) = await svc.setCaptureCategory(p[0].id, category: "gibt-es-nicht") else { throw CheckFailure(message: "INVALID", location: "") }
        try expectEqual(unknown, "INVALID")
        guard case .failure(let noTask, _) = await svc.setCaptureCategory(p[1].id, category: "arbeit") else { throw CheckFailure(message: "Notiz", location: "") }
        try expectEqual(noTask, "INVALID")
        guard case .ok(let set) = await svc.setCaptureCategory(p[0].id, category: "arbeit") else { throw CheckFailure(message: "Kategorie", location: "") }
        try expectEqual(set.category, "arbeit")
        try expectEqual(try svc.store.tasks.list().count, 0)
        guard case .ok = await svc.confirmCapture(ids: [p[0].id]) else { throw CheckFailure(message: "Bestätigen", location: "") }
        try expectEqual(try svc.store.tasks.list().first?.category?.rawValue, "arbeit")
        // Direkt aus der Schnellerfassung: Datum aus dem Text, Kategorie gesetzt, ein Rückgängig-Schritt.
        guard case .ok(let task) = await svc.addCategorizedTask(text: "Folien fertig machen Freitag", category: "privat") else {
          throw CheckFailure(message: "addCategorizedTask", location: "")
        }
        try expectEqual(task.category?.rawValue, "privat")
        try expectEqual(task.due, "2026-10-16")
        try expectEqual(task.title, "Folien fertig machen")
        try expectEqual(svc.currentUndoLabels().first, "Aufgabe angelegt")
        // „bis Freitag“: das „bis“ geht mit dem Datum aus dem Titel, im Kategorie-Weg wie beim Drauflosreden.
        guard case .ok(let brief) = await svc.addCategorizedTask(text: "Brief an Anna bis Freitag", category: nil) else {
          throw CheckFailure(message: "bis Freitag", location: "")
        }
        try expectEqual(brief.title, "Brief an Anna")
        try expectEqual(brief.due, "2026-10-16")
        let ramble = try await live(svc, "Brief an Anna bis Freitag. Milch kaufen bis morgen", final: true)
        try expectEqual(ramble.map(\.title), ["Brief an Anna", "Milch kaufen"])
        svc.discardCaptureProposals()
        guard case .failure(let bad, _) = await svc.addCategorizedTask(text: "x y", category: "gibt-es-nicht") else { throw CheckFailure(message: "INVALID", location: "") }
        try expectEqual(bad, "INVALID")
        guard case .ok = await svc.addCategorizedTask(text: "Ohne Kategorie", category: nil) else { throw CheckFailure(message: "ohne", location: "") }
        _ = await svc.emergencyStop()
        guard case .failure(let locked, _) = await svc.addCategorizedTask(text: "Gesperrt", category: nil) else { throw CheckFailure(message: "LOCKED", location: "") }
        try expectEqual(locked, "LOCKED")
        svc.releaseEmergencyStop()
      },
    ]
  }
}
