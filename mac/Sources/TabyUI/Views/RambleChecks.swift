// Prüfungen und Bilder für „Drauflosreden“: reine Regeln (Einstieg, Vorauswahl ohne Überschneidung, „Alle anlegen“,
// Texte, Mehrzahl) und der Ablauf des Modells gegen eine Test-Implementierung der Grenze (StubServices).
// Bilder: `swift run TabyChecks --snapshots <ordner> ramble`; Vorlage: docs/design-team/mockups/drauflosreden.html.
import SwiftUI
import TabyCore

enum RambleChecks {
  private static func p(_ id: String, _ kind: CaptureKind, _ title: String, when: String? = nil, notes: String? = nil,
                        conflicts: [String] = [], hint: String? = nil) -> CaptureProposal {
    CaptureProposal(id: id, kind: kind, title: title, when: when, notes: notes, conflicts: conflicts, hint: hint)
  }

  static let conflictText = "Überschneidet sich mit „Team-Runde“ (Arbeit) 15:00–16:00"

  /// Die sieben Vorschläge des Mockups (Mi 16.12. = 2026-12-16).
  static var seven: [CaptureProposal] {
    [
      p("a", .task, "Zahnarzt anrufen"),
      p("b", .event, "Angebot besprechen", when: "2026-12-16T15:00", notes: "mit Jonas", conflicts: [conflictText]),
      p("c", .task, "Milch kaufen"),
      p("d", .task, "Folien fertig machen", when: "2026-12-18"),
      p("e", .task, "Physio", when: "2026-12-24", hint: "Uhrzeit fehlt – als Aufgabe statt Termin."),
      p("f", .note, "Newsletter: Rückblick im Januar"),
      p("g", .note, "Wochenende war schön"),
    ]
  }

  static let heard = "Zahnarzt anrufen, Mittwoch um drei mit Jonas wegen Angebot, Milch kaufen, und bis Freitag die Folien. Physio nächste Woche Donnerstag. Ach, Idee für den Newsletter: Rückblick im Januar. Wochenende war übrigens schön."

  @MainActor private static func rig() -> (stub: StubServices, model: RambleModel) {
    let stub = StubServices()
    stub.rambleProposals = seven
    return (stub, RambleModel(services: stub))
  }

  @MainActor private static func waitUntil(_ cond: @MainActor () -> Bool) async {
    for _ in 0..<300 where !cond() { try? await Task.sleep(nanoseconds: 10_000_000) }
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Drauflosreden: ein Gedanke bleibt Einzel-Erfassung, mehrere Dinge werden zur Liste (nur Automatisch)") {
        try expect(!RambleLogic.looksLikeMany("Zahnarzt anrufen"), "ein Gedanke")
        try expect(!RambleLogic.looksLikeMany("Zahnarzt anrufen, Milch kaufen"), "ein Komma ist noch ein Gedanke")
        try expect(!RambleLogic.looksLikeMany("   "), "leer")
        try expect(RambleLogic.looksLikeMany(heard), "Diktat mit Sätzen")
        try expect(RambleLogic.looksLikeMany("Milch kaufen\nBrot kaufen"), "zwei Zeilen")
        try expect(RambleLogic.looksLikeMany("Anrufen, Milch kaufen, Folien machen"), "drei Teile")
        try expect(!RambleLogic.looksLikeMany("Termin am 15.10. um 15 Uhr"), "Datum mit Punkt ist kein Satzende")
        try expect(RambleLogic.looksLikeMany(String(repeating: "wort ", count: 40)), "sehr lang")
        try expect(RambleLogic.usesList(kind: .auto, text: heard), "Automatisch zerlegt")
        try expect(!RambleLogic.usesList(kind: .note, text: heard), "vorgegebene Art bleibt ein Eintrag")
      },

      CheckCase("Drauflosreden: Vorschläge mit Überschneidung sind nie vorgewählt, „Alle anlegen“ legt nur Konfliktfreie an") {
        let list = seven
        let sel = RambleLogic.defaultSelection(list)
        try expectEqual(sel, ["a", "c", "d", "e", "f", "g"])
        try expect(!sel.contains("b"), "Konflikt nie vorgewählt")
        try expectEqual(RambleLogic.allIds(list, selected: sel), ["a", "c", "d", "e", "f", "g"])
        try expectEqual(RambleLogic.heldBack(list, selected: sel), 1)
        try expectEqual(RambleLogic.heldBackText(1), "1 Vorschlag mit Überschneidung bleibt draußen, bis du ihn ankreuzt.")
        try expectEqual(RambleLogic.heldBackText(2), "2 Vorschläge mit Überschneidung bleiben draußen, bis du sie ankreuzt.")
        try expectEqual(RambleLogic.heldBackText(0), nil)
        // Ausdrücklich angekreuzt: jetzt zählt der Termin mit.
        let with = sel.union(["b"])
        try expectEqual(RambleLogic.allIds(list, selected: with).count, 7)
        try expectEqual(RambleLogic.heldBack(list, selected: with), 0)
        // Wahl-Stand der Konfliktzeile.
        try expectEqual(RambleLogic.choice(list[1], selected: sel, declined: []), .undecided)
        try expectEqual(RambleLogic.choice(list[1], selected: with, declined: []), .accepted)
        try expectEqual(RambleLogic.choice(list[1], selected: sel, declined: ["b"]), .declined)
        try expectEqual(RambleLogic.choice(list[0], selected: sel, declined: []), .accepted)
      },

      CheckCase("Drauflosreden: Knöpfe wie im Mockup (Alle N anlegen / Nur Gewählte anlegen · n) und Mehrzahl") {
        let list = seven
        let sel = RambleLogic.defaultSelection(list)
        let all = RambleLogic.buttons(list, selected: sel)
        try expectEqual(all.primary, "Alle 6 anlegen")
        try expectEqual(all.secondary, "Nur Gewählte anlegen")
        try expect(!all.primaryIsChosen && all.canCreate, "Hauptknopf legt alle an")
        let some = RambleLogic.buttons(list, selected: sel.subtracting(["g"]))
        try expectEqual(some.primary, "Nur Gewählte anlegen · 5")
        try expectEqual(some.secondary, "Alle 6 anlegen")
        try expect(some.primaryIsChosen, "Hauptknopf legt die Gewählten an")
        let none = RambleLogic.buttons(list, selected: [])
        try expect(none.secondary == nil && none.canCreate, "ohne Haken bleibt „Alle“ möglich")
        let onlyConflict = RambleLogic.buttons([list[1]], selected: [])
        try expect(!onlyConflict.canCreate, "nur Überschneidung, nichts gewählt: nichts anzulegen")
        try expectEqual(RambleLogic.createdTitle(1), "1 Eintrag angelegt")
        try expectEqual(RambleLogic.createdTitle(3), "3 Einträge angelegt")
        try expectEqual(RambleLogic.summarySubtitle(created: 2, failed: 1), "2 angelegt · 1 fehlgeschlagen")
        try expectEqual(RambleLogic.listSubtitle(count: 1, usedFallback: false), "1 Vorschlag · noch nichts angelegt")
        try expectEqual(RambleLogic.listSubtitle(count: 5, usedFallback: true), "5 Vorschläge · ohne Modell zerlegt")
        try expectEqual(RambleLogic.capTitle(selected: 6, total: 7), "Vorschläge · 6 von 7 gewählt")
        try expectEqual(RambleLogic.moreText(hidden: 18), "… 18 weitere")
      },

      CheckCase("Drauflosreden: Zeiten und Orte in Worten") {
        try expectEqual(RambleLogic.dayText("2026-12-16T15:00"), "Mi 16.12.")
        try expectEqual(RambleLogic.rowTime(seven[1]), "Mi 16.12. · 15:00")
        try expectEqual(RambleLogic.rowTime(seven[0]), "ohne Datum")
        try expectEqual(RambleLogic.rowTime(seven[3]), "bis Fr 18.12.")
        try expectEqual(RambleLogic.rowTime(seven[5]), "Notiz")
        try expectEqual(RambleLogic.whereText(seven[0]), "in Aufgaben · ohne Datum")
        try expectEqual(RambleLogic.whereText(seven[5]), "in Notizen")
        try expectEqual(RambleLogic.whereText(seven[1]), "im Kalender · Mi 16.12. · 15:00")
        try expect(RambleLogic.isMissingTimeHint(seven[4].hint), "Hinweis erkannt")
        try expect(!RambleLogic.isMissingTimeHint(nil), "ohne Hinweis")
        try expectEqual(RambleLogic.heardLine("a\nb"), "a b")
        try expect(RambleLogic.heardLine(String(repeating: "x", count: 300)).hasSuffix("…"), "gekürzt")
      },

      CheckCase("Drauflosreden: Zustände – Mikrofon, Modell, Sperre, Grenze") {
        try expect(RambleLogic.isMicDenied(failureBody: "Lumi darf das Mikrofon oder die Spracherkennung nicht nutzen. Systemeinstellungen"), "Freigabe fehlt")
        try expect(!RambleLogic.isMicDenied(failureBody: "Das Mikrofon liefert nur Stille."), "anderer Fehler")
        try expectEqual(RambleLogic.fallbackReason(model: "", limitReached: false), .noModel)
        try expectEqual(RambleLogic.fallbackReason(model: "x/y", limitReached: true), .limit)
        try expectEqual(RambleLogic.fallbackReason(model: "x/y", limitReached: false), nil)
        try expect(RambleLogic.isLocked(code: "LOCKED") && RambleLogic.isLocked(code: "STOPPED") && !RambleLogic.isLocked(code: "EMPTY"), "Sperre am Code")
        try expect(RambleLogic.isTruncated(inputChars: 100, proposals: 20), "20 Einträge")
        try expect(RambleLogic.isTruncated(inputChars: 7000, proposals: 3), "über 6000 Zeichen")
        try expect(!RambleLogic.isTruncated(inputChars: 100, proposals: 7), "normal")
      },

      CheckCase("Drauflosreden: Zerlegen legt nichts an; „Alle anlegen“ sendet nur Konfliktfreie, ausdrücklich Gewählte zählen mit") {
        let (stub, m) = rig()
        m.sort("  \(heard) ")
        await waitUntil { m.phase == .list }
        try expectEqual(m.phase, .list)
        try expectEqual(stub.rambleTexts, [heard])
        try expect(stub.rambleConfirmed.isEmpty, "nichts angelegt, bevor bestätigt wird")
        try expect(!m.selected.contains("b"), "Konflikt nicht vorgewählt")
        try expectEqual(m.selectedCount, 6)
        await m.create(all: true)
        try expectEqual(stub.rambleConfirmed.last ?? [], ["a", "c", "d", "e", "f", "g"])
        try expectEqual(m.phase, .created)
        try expectEqual(m.created.count, 6)
        // Zweite Runde: ausdrücklich „Trotzdem anlegen“.
        let (stub2, m2) = rig()
        m2.sort(heard)
        await waitUntil { m2.phase == .list }
        m2.acceptConflict("b")
        try expectEqual(m2.choice(seven[1]), .accepted)
        await m2.create(all: true)
        try expectEqual(stub2.rambleConfirmed.last?.count, 7)
        try expect(stub2.rambleConfirmed.last?.contains("b") == true, "Termin mit Überschneidung nur nach ausdrücklicher Wahl")
      },

      CheckCase("Drauflosreden: Nur Gewählte, Abwählen, Nicht anlegen und Ändern") {
        let (stub, m) = rig()
        m.sort(heard)
        await waitUntil { m.phase == .list }
        m.toggle("g")
        try expect(!m.selected.contains("g"), "abgewählt")
        m.declineConflict("b")
        try expectEqual(m.choice(seven[1]), .declined)
        m.reopenConflict("b")
        try expectEqual(m.choice(seven[1]), .undecided)
        m.toggle("b")  // Haken auf Überschneidung = ausdrücklich
        try expect(m.selected.contains("b"), "angekreuzt")
        m.toggle("b")
        try expectEqual(m.choice(seven[1]), .declined)
        await m.create(all: false)
        try expectEqual(stub.rambleConfirmed.last ?? [], ["a", "c", "d", "e", "f"])
        try expectEqual(m.skipped.map(\.id), ["b", "g"])
      },

      CheckCase("Drauflosreden: Fehlschlag bleibt mit Grund stehen, „Nochmal“ legt nur diesen an") {
        let (stub, m) = rig()
        stub.rambleConfirmFail = ["b": "Kalender „Arbeit“ ist nur lesbar."]
        m.sort(heard)
        await waitUntil { m.phase == .list }
        m.acceptConflict("b")
        await m.create(all: true)
        try expectEqual(m.created.count, 6)
        try expectEqual(m.failures.map(\.id), ["b"])
        try expectEqual(m.failures.first?.title, "Angebot besprechen")
        try expectEqual(RambleLogic.summarySubtitle(created: m.created.count, failed: m.failures.count), "6 angelegt · 1 fehlgeschlagen")
        stub.rambleConfirmFail = [:]
        await m.retry("b")
        try expectEqual(stub.rambleConfirmed.last ?? [], ["b"])
        try expect(m.failures.isEmpty, "Fehler weg nach Erfolg")
        try expectEqual(m.created.count, 7)
      },

      CheckCase("Drauflosreden: Alles rückgängig geht Schritt für Schritt, hält bei fremdem Schritt an") {
        let (stub, m) = rig()
        m.sort(heard)
        await waitUntil { m.phase == .list }
        m.selected = ["a", "f"]
        await m.create(all: false)
        stub.rambleUndos = [.ok("Notiz angelegt"), .ok("Aufgabe angelegt")]
        await m.undoAll()
        try expectEqual(stub.rambleUndoCalls, 2)
        try expect(m.undone, "zurückgenommen")
        try expect(m.notice == nil, "ohne Hinweis")
        // Fremder Schritt oben auf dem Stapel: nicht weiterlaufen.
        let (stub2, m2) = rig()
        m2.sort(heard)
        await waitUntil { m2.phase == .list }
        m2.selected = ["a", "f"]
        await m2.create(all: false)
        stub2.rambleUndos = [.ok("Aufgabe geändert"), .ok("Aufgabe angelegt")]
        await m2.undoAll()
        try expectEqual(stub2.rambleUndoCalls, 1)
        try expect(m2.notice?.contains("Aufgabe geändert") == true, m2.notice ?? "nil")
      },

      CheckCase("Drauflosreden: Ändern ersetzt die Zeile, Überschneidung entzieht den Haken, Fehler stehen an der Zeile") {
        let (stub, m) = rig()
        m.sort(heard)
        await waitUntil { m.phase == .list }
        // Uhrzeit ergänzt: Termin mit neuer Überschneidung → Haken weg.
        stub.rambleEditResult = .ok(p("e", .event, "Physio", when: "2026-12-24T15:00", conflicts: ["Überschneidet sich mit „Kurs“"]))
        await m.edit("e", when: "15 Uhr")
        try expectEqual(stub.rambleEdits.last?.when, "15 Uhr")
        try expectEqual(m.proposals.first { $0.id == "e" }?.kind, .event)
        try expect(!m.selected.contains("e"), "neue Überschneidung: nicht angekreuzt")
        // Konfliktfreie Änderung behält den Haken.
        stub.rambleEditResult = .ok(p("c", .note, "Milch kaufen"))
        await m.edit("c", kind: .note)
        try expect(m.selected.contains("c"), "Haken bleibt")
        // Unverständliche Zeit: Fehler an der Zeile, Vorschlag unverändert.
        stub.rambleEditResult = .failure(code: "INVALID", error: "Die Zeit habe ich nicht verstanden.")
        await m.edit("d", when: "irgendwann")
        try expectEqual(m.rowErrors["d"], "Die Zeit habe ich nicht verstanden.")
        try expectEqual(m.proposals.first { $0.id == "d" }?.when, "2026-12-18")
      },

      CheckCase("Drauflosreden: Notaus – Zerlegen und Anlegen zeigen LOCKED statt zu hängen, die Liste bleibt lesbar") {
        let (stub, m) = rig()
        stub.stopped = true
        m.sort(heard)
        await waitUntil { m.lockedSeen }
        try expect(m.lockedSeen, "Sperre erkannt")
        try expectEqual(m.phase, .idle)
        try expect(m.notice == nil, "kein Fehlertext, sondern die Sperre")
        // Liste offen, dann Notaus: Anlegen wird abgelehnt, nichts entsteht.
        let (stub2, m2) = rig()
        m2.sort(heard)
        await waitUntil { m2.phase == .list }
        stub2.stopped = true
        await m2.create(all: true)
        try expect(m2.lockedSeen, "Sperre beim Anlegen")
        try expectEqual(m2.phase, .list)
        try expect(m2.created.isEmpty, "nichts angelegt")
        try expectEqual(m2.proposals.count, 7)
      },

      CheckCase("Drauflosreden: nichts erkannt, Fehler und ohne Modell/Limit ehrlich") {
        let (stub, m) = rig()
        stub.rambleProposals = []
        m.sort("Ähm, also … ja")
        await waitUntil { m.phase == .empty }
        try expectEqual(m.phase, .empty)
        try expectEqual(m.heard, "Ähm, also … ja")
        let (s2, m2) = rig()
        s2.rambleFailure = ("EMPTY", "Es gibt nichts zu erfassen.")
        m2.sort(heard)
        await waitUntil { m2.notice != nil }
        try expectEqual(m2.notice, "Es gibt nichts zu erfassen.")
        try expectEqual(m2.phase, .idle)
        let (s3, m3) = rig()
        s3.inner.current.settings.llmModel = ""
        m3.sort(heard)
        await waitUntil { m3.phase == .list }
        try expectEqual(m3.fallback, .noModel)
        let (s4, m4) = rig()
        s4.inner.current.settings.llmModel = "anthropic/claude-sonnet-4.5"
        s4.inner.current.usage.limitReached = true
        m4.sort(heard)
        await waitUntil { m4.phase == .list }
        try expectEqual(m4.fallback, .limit)
      },

      CheckCase("Drauflosreden: Verwerfen räumt im Kern auf, Abbrechen beim Sortieren behält den Text") {
        let (stub, m) = rig()
        m.sort(heard)
        await waitUntil { m.phase == .list }
        m.discard()
        try expectEqual(stub.rambleDiscards, 1)
        try expectEqual(m.phase, .idle)
        try expect(m.proposals.isEmpty && m.created.isEmpty, "alles weg")
        let (s2, m2) = rig()
        m2.sort(heard)
        m2.cancelSorting()
        await waitUntil { s2.rambleTexts.count == 1 }
        try expectEqual(m2.phase, .idle)
        try expectEqual(s2.rambleDiscards, 1)
      },
    ] + RambleLiveChecks.cases
  }

  // MARK: - Bilder

  @MainActor private static func wrap<V: View>(_ v: V, _ model: AppModel) -> AnyView {
    AnyView(v.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
  }

  /// Die Schnellerfassung mit vorbereitetem Zustand (400 hoch, damit die Liste ganz zu sehen ist).
  @MainActor private static func card(locked: Bool = false, micDenied: Bool = false, text: String = "", dictating: String? = nil,
                                      kind: QuickCaptureModel.Kind = .auto, category: String? = nil, addingCategory: Bool = false,
                                      _ setup: (RambleModel) -> Void) -> AnyView {
    let stub = StubServices()
    let model = AppModel(services: stub)
    if let dictating { model.listening = true; model.transcript = dictating; model.listenLevel = 0.5 }
    model.stop.preview(locked: locked)
    let ramble = RambleModel(services: stub)
    setup(ramble)
    model.captureDraft = text.isEmpty ? nil : text
    return wrap(QuickCaptureView(onDone: {}, preview: QuickCapturePreview(ramble: ramble, micDenied: micDenied, kind: kind, category: category, addingCategory: addingCategory)), model)
  }

  private static let size = CGSize(width: TabLayout.contentWidth, height: 600)

  @MainActor static var snapshots: [SnapshotSpec] {
    [
      SnapshotSpec("view-ramble-1-entry", size: CGSize(width: TabLayout.contentWidth, height: 130)) { card { _ in } },
      SnapshotSpec("view-ramble-1c-sorting", size: CGSize(width: TabLayout.contentWidth, height: 130)) {
        card(text: heard) { $0.preview(phase: .sorting, heard: heard, heardSeconds: 22) }
      },
      SnapshotSpec("view-ramble-2a-list", size: size) {
        card { $0.preview(phase: .list, proposals: seven, heard: heard) }
      },
      SnapshotSpec("view-ramble-2b-list-chosen", size: size) {
        card { $0.preview(phase: .list, proposals: seven, selected: RambleLogic.defaultSelection(seven).subtracting(["g"]), heard: heard) }
      },
      SnapshotSpec("view-ramble-3b-conflict-accepted", size: size) {
        card { $0.preview(phase: .list, proposals: Array(seven.prefix(3)), selected: ["a", "b", "c"], heard: heard) }
      },
      SnapshotSpec("view-ramble-3c-conflict-declined", size: size) {
        card { $0.preview(phase: .list, proposals: Array(seven.prefix(3)), selected: ["a", "c"], declined: ["b"], heard: heard) }
      },
      SnapshotSpec("view-ramble-3d-conflict-many", size: size) {
        let two = p("x", .event, "Lesekreis", when: "2026-12-17T17:00",
                    conflicts: ["Überschneidet sich mit „1:1 mit Jonas“ 16:30–17:30", "Überschneidet sich mit „Fahrt zur Mama“ 18:00"])
        return card { $0.preview(phase: .list, proposals: [two, p("y", .task, "Buch zurückgeben", when: "2026-12-17"),
                                                           p("z", .note, "Zitat aus Kapitel 3 merken")], heard: heard) }
      },
      SnapshotSpec("view-ramble-4a-created", size: size) {
        let done = [seven[0], seven[3], seven[5]]
        return card { $0.preview(phase: .created, created: done, skipped: [seven[1], seven[6]], restorable: true, toast: 3) }
      },
      SnapshotSpec("view-ramble-4b-failed", size: size) {
        card {
          $0.preview(phase: .created, created: [seven[0], seven[5]],
                     failures: [.init(id: "b", title: "Angebot besprechen", message: "Kalender „Arbeit“ ist nur lesbar.")])
        }
      },
      SnapshotSpec("view-ramble-4c-undone", size: size) {
        card { $0.preview(phase: .created, created: [seven[0], seven[3], seven[5]], undone: true) }
      },
      SnapshotSpec("view-ramble-5-no-model", size: size) {
        let fallback = [p("a", .task, "Zahnarzt anrufen"),
                        p("b", .event, "Mittwoch um drei mit Jonas wegen Angebot", when: "2026-12-16T15:00", conflicts: [conflictText]),
                        p("c", .task, "Milch kaufen"),
                        p("d", .task, "Bis Freitag die Folien", when: "2026-12-18")]
        return card { $0.preview(phase: .list, proposals: fallback, heard: heard, fallback: .noModel) }
      },
      SnapshotSpec("view-ramble-7a-task-categories", size: CGSize(width: TabLayout.contentWidth, height: 200)) {
        card(text: "Folien fertig machen", kind: .task, category: "arbeit") { _ in }
      },
      SnapshotSpec("view-ramble-7b-new-category", size: CGSize(width: TabLayout.contentWidth, height: 240)) {
        card(text: "Folien fertig machen", kind: .task, addingCategory: true) { _ in }
      },
      SnapshotSpec("view-ramble-1b-live", size: size) {
        let spoken = "… Milch kaufen, und bis Freitag die Folien. Physio nächste Woche"
        return card(dictating: spoken) {
          $0.preview(phase: .live, proposals: [p("a", .task, "Zahnarzt anrufen"), p("b", .event, "Angebot besprechen", when: "2026-12-16T15:00", notes: "mit Jonas"),
                                                 p("c", .task, "Milch kaufen"), p("d", .task, "Folien fertig machen", when: "2026-12-18")],
                     heard: spoken, listening: true, elapsed: 14)
        }
      },
      SnapshotSpec("view-ramble-1b2-live-finalizing", size: size) {
        card(text: heard) {
          $0.preview(phase: .live, proposals: Array(seven.prefix(4)), heard: heard, finalizing: true)
        }
      },
      SnapshotSpec("view-ramble-3a-conflict-slot-calendar", size: size) {
        card {
          $0.preview(phase: .list, proposals: Array(seven.prefix(3)), heard: heard,
                     calendars: [CaptureCalendar(id: "local", name: "Lokal", isDefault: true), CaptureCalendar(id: "work", name: "CalDAV-Kalender", isDefault: false)],
                     slots: ["b": .free(start: "2026-12-16T16:00", end: "2026-12-16T17:00")])
        }
      },
      SnapshotSpec("view-ramble-3e-no-slot", size: size) {
        card {
          $0.preview(phase: .list, proposals: Array(seven.prefix(3)), heard: heard,
                     slots: ["b": .none(reason: "Am gleichen Tag ist bis 18:00 nichts mehr frei.")])
        }
      },
      SnapshotSpec("view-ramble-4d-restore", size: size) {
        card {
          $0.preview(phase: .created, proposals: [seven[1], seven[6]], created: [seven[0], seven[3], seven[5]],
                     failures: [.init(id: "b", title: "Angebot besprechen", message: "Kalender „Arbeit“ ist nur lesbar.")],
                     skipped: [seven[6]], undoneIds: ["d"],
                     calendars: [CaptureCalendar(id: "local", name: "Lokal", isDefault: true), CaptureCalendar(id: "work", name: "Arbeit", isDefault: false)],
                     restorable: true)
        }
      },
      SnapshotSpec("view-ramble-6a-empty", size: CGSize(width: TabLayout.contentWidth, height: 200)) {
        card { $0.preview(phase: .empty, heard: "Ähm, also … ja, mal sehen, was da noch war.") }
      },
      SnapshotSpec("view-ramble-6b-mic-denied", size: CGSize(width: TabLayout.contentWidth, height: 200)) {
        card(micDenied: true) { _ in }
      },
      SnapshotSpec("view-ramble-6c-twenty", size: size) {
        let many = (1...20).map { p("n\($0)", .task, "Eintrag \($0)") }
        return card { $0.preview(phase: .list, proposals: many, heard: heard, truncated: true) }
      },
      SnapshotSpec("view-ramble-6d-locked-list", size: size) {
        card(locked: true) { $0.preview(phase: .list, proposals: seven, heard: heard) }
      },
      SnapshotSpec("view-ramble-6d-locked-field", size: CGSize(width: TabLayout.contentWidth, height: 160)) {
        card(locked: true) { _ in }
      },
    ]
  }
}
