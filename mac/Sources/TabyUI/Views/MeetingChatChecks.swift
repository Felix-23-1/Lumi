// Prüfungen und Snapshots für „Meeting zusammenfassen“ im Chat: Logik (Zeilen, Texte, Änderungen), Vorlage-Editor
// und der Ablauf der Sitzung gegen FakeServices (Kern-Grenze); den echten Kern prüft TabyCore (MeetingChatChecks).
import SwiftUI
import TabyCore

/// FakeServices als Kern-Ersatz für den Chat-Ablauf (nur Prüfungen und Vorschauen füllen die Werte).
@MainActor enum MeetingChatFakeData {
  static var start: ToolResult<MeetingChatStart> = .failure(code: "EMPTY", error: "In der Termin-Notiz steht noch nichts.")
  static var summary: ToolResult<MeetingSummaryDraft> = .failure(code: "NO_MODEL", error: "Ohne Modell kann ich nicht zusammenfassen.")
  static var revise: ToolResult<MeetingChatRevision> = .failure(code: "NO_MODEL", error: "Ohne Modell kann ich das nicht umschreiben – ändere die Zeile mit „Ändern“.")
  static var written: [String] = []
  static var forceAsk: [Bool] = []
  static var saved: MeetingChatSnapshot?
  static var undoneEntries: [MeetingChatCreated] = []
  static var undoResult: ToolResult<Empty> = .ok(Empty())
  static var touched: [String] = []
}

extension FakeServices: MeetingChatServices {
  public func meetingChatStart(_ id: String, forceAsk: Bool) async -> ToolResult<MeetingChatStart> {
    MeetingChatFakeData.forceAsk.append(forceAsk)
    return MeetingChatFakeData.start
  }
  public func meetingChatSummarize(_ id: String, template: String?) async -> ToolResult<MeetingSummaryDraft> { MeetingChatFakeData.summary }
  public func meetingChatRevise(_ id: String, proposals: [ActionCandidate], instruction: String) async -> ToolResult<MeetingChatRevision> {
    MeetingChatFakeData.revise
  }
  public func meetingChatTouch(_ id: String) { MeetingChatFakeData.touched.append(id) }
  public func meetingChatUndoCreated(_ entry: MeetingChatCreated) async -> ToolResult<Empty> {
    MeetingChatFakeData.undoneEntries.append(entry)
    if MeetingChatFakeData.undoResult.isOk { current.tasks.removeAll { $0.id == entry.id } }
    return MeetingChatFakeData.undoResult
  }
  public func meetingChatSave(_ snapshot: MeetingChatSnapshot) { MeetingChatFakeData.saved = snapshot }
  public func meetingChatRestore() async -> MeetingChatSnapshot? { MeetingChatFakeData.saved }
  public func meetingChatClear(_ id: String) { if MeetingChatFakeData.saved?.meetingId == id { MeetingChatFakeData.saved = nil } }
  public func meetingChatWriteSummary(_ id: String, text: String) async -> ToolResult<Note> {
    MeetingChatFakeData.written.append(text)
    return .ok(Note(id: "n", title: "T", content: text, createdAt: "", updatedAt: ""))
  }
}

enum MeetingChatUIChecks {
  static let title = "Angebot Müller GmbH"
  static let own1 = ActionCandidate(id: "a", text: "Angebot an Müller schicken", owner: "ich", due: "2026-10-16", confidence: .clear,
                                    evidence: "ich schicke bis Freitag das Angebot", atSeconds: 761)
  static let own2 = ActionCandidate(id: "b", text: "Abnahme-Termin vorschlagen", owner: "ich", due: "2026-10-19", confidence: .clear,
                                    evidence: "Lass uns nächsten Montag abnehmen", atSeconds: 1815)
  static let unclear = ActionCandidate(id: "c", text: "Über Q2-Budget reden", owner: nil, due: nil, confidence: .guess,
                                       evidence: "Wir sollten mal über Q2 reden", atSeconds: 1623)
  static let anna = ActionCandidate(id: "d", text: "Folie 3 mit neuen Preisen", owner: "Anna", due: "2026-10-14", confidence: .clear,
                                    evidence: "Anna, passt du Folie 3 an?", atSeconds: 1267)

  static func settings(vacation: Bool = true) -> TabySettings {
    var s = TabySettings.defaults
    if vacation { s.freeDays.vacations = ["2026-10-19..2026-10-23"] }
    return s
  }

  static func start(own: [ActionCandidate] = [own1, unclear, own2], others: [ActionCandidate] = [anna], fromCode: Bool = false,
                    hasModel: Bool = true, lines: Int = 146) -> MeetingChatStart {
    MeetingChatStart(title: title, lineCount: lines, minutes: 38, own: own, others: others, fromCode: fromCode, hasModel: hasModel)
  }

  static let draft = MeetingSummaryDraft(text: "### Kurz\n- Müller will das Angebot in zwei Varianten.\n- Start im Januar, Preis bleibt offen.\n\n### Entscheidungen\n- Zwei Varianten: Basis und Plus\n- Projektstart 11. Januar\n\n### Offene Fragen\n- Wer gibt das Q2-Budget frei?\n\n### Aufgaben\n- Angebot an Müller schicken\n- Folie 3 mit neuen Preisen")

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Meeting im Chat: nur klare eigene Zusagen vorgewählt, unklare und Vermutungen nicht") {
        let rows = MeetingChatLogic.rows(start(), settings: settings())
        try expectEqual(rows.map(\.selected), [true, false, true])
        try expectEqual(MeetingChatLogic.selectedCount(rows), 2)
        try expectEqual(MeetingChatLogic.createLabel(2), "2 Aufgaben anlegen")
        try expectEqual(MeetingChatLogic.createLabel(1), "1 Aufgabe anlegen")
        try expectEqual(MeetingChatLogic.createLabel(0), "Aufgaben anlegen")
        try expect(rows[1].unclear, "Zuständig unklar")
      },

      CheckCase("Meeting im Chat: Zeile mit Zitat, [mm:ss], Zuständigem und Datum; Urlaub und Konflikt vom Code") {
        let rows = MeetingChatLogic.rows(start(), settings: settings())
        let meta = MeetingChatLogic.meta(rows[0], fromCode: false, today: "2026-10-11").replacingOccurrences(of: "\u{00A0}", with: " ")
        try expectEqual(meta, "„ich schicke bis Freitag das Angebot“ · [12:41] · Ich · Fr. 16. Okt.")
        try expectEqual(rows[0].warning, nil)
        try expectEqual(rows[2].warning, "Urlaub")
        let steps = MeetingChatLogic.startSteps(start(), rows: rows)
        try expect(steps.contains { $0.text == "Mitschrift gelesen: 146 Zeilen, 38 Min" }, steps.map(\.text).joined(separator: "|"))
        try expect(steps.contains { $0.kind == .warn && $0.text.contains("Urlaub") }, "Konfliktzeile")
        let unclearMeta = MeetingChatLogic.meta(rows[1], fromCode: false, today: "2026-10-11")
        try expect(unclearMeta.contains("Zuständig unklar") && unclearMeta.contains("klingt nach offener Frage"), unclearMeta)
      },

      CheckCase("Meeting im Chat: Aufgaben anderer stehen nur als Hinweis, nie in der Liste") {
        let s = start()
        let rows = MeetingChatLogic.rows(s, settings: settings())
        try expect(!rows.contains { $0.candidate.owner == "Anna" }, "Anna nicht in der Liste")
        try expectEqual(MeetingChatLogic.othersLine(s.others), "Für andere, wird nicht angelegt: Anna – Folie 3 mit neuen Preisen")
        try expectEqual(MeetingChatLogic.othersLine([]), nil)
        try expectEqual(MeetingChatLogic.talkOnly(lineCount: 146, rows: rows, others: 1), 142)
      },

      CheckCase("Meeting im Chat: ehrlich ohne Modell und ohne Treffer") {
        let noModel = start(own: [own1], fromCode: true, hasModel: false)
        try expect(MeetingChatLogic.lead(noModel, rows: MeetingChatLogic.rows(noModel, settings: settings())).hasPrefix("Ohne Modell kann ich nicht zusammenfassen."), "Hinweis")
        let rows = MeetingChatLogic.rows(noModel, settings: settings())
        try expect(MeetingChatLogic.meta(rows[0], fromCode: true, today: "2026-10-11").contains("Auslöser „ich schicke“, „bis Freitag“"), MeetingChatLogic.meta(rows[0], fromCode: true, today: ""))
        try expect(MeetingChatLogic.startSteps(noModel, rows: rows).contains { $0.kind == .err && $0.text == "Kein Modell erreichbar" }, "Fehlerzeile")
        let none = start(own: [], others: [])
        try expectEqual(MeetingChatLogic.lead(none, rows: []), "Ich habe keine Aufgabe von dir gefunden.")
      },

      CheckCase("Meeting im Chat: Ändern setzt Titel und Datum neu (Parser), prüft Urlaub neu und macht die Zeile zu deiner") {
        let rows = MeetingChatLogic.rows(start(), settings: settings())
        let e = MeetingChatLogic.edited(rows[1], title: "Q2-Budget klären", dueText: "bis Montag", now: "2026-10-11T09:00", settings: settings())
        try expectEqual(e.candidate.text, "Q2-Budget klären")
        try expectEqual(e.candidate.due, "2026-10-12")
        try expectEqual(e.candidate.owner, "ich")
        try expectEqual(e.warning, nil)
        let vac = MeetingChatLogic.edited(rows[1], title: "", dueText: "20.10.2026", now: "2026-10-11T09:00", settings: settings())
        try expectEqual(vac.candidate.text, "Über Q2-Budget reden", "leerer Titel ändert nichts")
        try expectEqual(vac.warning, "Urlaub")
        let same = MeetingChatLogic.edited(rows[0], title: "", dueText: "irgendwann", now: "2026-10-11T09:00", settings: settings())
        try expectEqual(same.candidate.due, "2026-10-16", "nicht verstandenes Datum bleibt")
      },

      CheckCase("Meeting im Chat: Zusammenfassung in Abschnitte, Vorlage-Zeile") {
        let secs = MeetingChatLogic.sections(draft)
        try expectEqual(secs.map(\.heading), ["Kurz", "Entscheidungen", "Offene Fragen", "Aufgaben"])
        try expectEqual(secs[1].items, ["Zwei Varianten: Basis und Plus", "Projektstart 11. Januar"])
        try expectEqual(MeetingChatLogic.templateLine(["Kurz", "Risiken"]), "Nach deiner Vorlage: Kurz · Risiken")
        try expectEqual(MeetingChatLogic.templateLine([]), nil)
        try expectEqual(MeetingChatLogic.writtenText(now: "2026-10-11T14:41"), "In die Termin-Notiz übernommen · 14:41")
      },

      CheckCase("Vorlage-Editor: ziehen, umbenennen (nicht doppelt), entfernen (einer bleibt), hinzufügen, Standard") {
        typealias L = MeetingTemplateLogic
        let base = MeetingSummary.defaultSections
        try expectEqual(L.move(base, from: 3, to: 0).map(\.name), ["Aufgaben", "Kurz", "Entscheidungen", "Offene Fragen"])
        try expectEqual(L.rename(base, at: 0, to: "Überblick").first?.name, "Überblick")
        try expectEqual(L.rename(base, at: 0, to: "entscheidungen").first?.name, "Kurz", "Dublette abgelehnt")
        try expectEqual(L.remove(base, at: 1).map(\.name), ["Kurz", "Offene Fragen", "Aufgaben"])
        try expectEqual(L.remove([MeetingSummary.Section(name: "Kurz")], at: 0).count, 1)
        try expectEqual(L.add(base, name: "Risiken").last?.name, "Risiken")
        try expectEqual(L.add(base, name: "  ").count, 4)
        try expectEqual(L.add(base, name: "kurz").count, 4)
        try expectEqual(MeetingSummary.template(from: L.move(L.move(base, from: 3, to: 0), from: 0, to: 3)), "", "zurückgezogen = Standard")
        try expect(MeetingTemplateLogic.autoText(false).hasPrefix("Aus (Standard):") && MeetingTemplateLogic.autoText(true).hasPrefix("An:"), "Satz")
      },

      CheckCase("Vorlage-Editor: Vorschau nimmt die letzte Zusammenfassung, fehlende Abschnitte bleiben leer") {
        let old = Note(id: "1", title: "Alt – Agenda", content: "## Zusammenfassung\n### Kurz\n- alt\n", createdAt: "", updatedAt: "2026-10-01T10:00", meetingKey: "a")
        let new = Note(id: "2", title: "Müller – Agenda", content: "## Zusammenfassung\n### Kurz\n- Erster\n- Zweiter\n- Dritter\n\n### Entscheidungen\n- Start Januar\n", createdAt: "", updatedAt: "2026-10-05T10:00", meetingKey: "b")
        let p = MeetingTemplateLogic.preview(sections: [.init(name: "Kurz"), .init(name: "Risiken")], notes: [old, new])
        try expectEqual(p?.title, "Müller")
        try expectEqual(p?.rows.first?.items, ["Erster", "Zweiter"])
        try expectEqual(p?.rows.last?.items, [])
        try expect(MeetingTemplateLogic.preview(sections: [], notes: []) == nil, "ohne Meeting keine Vorschau")
      },

      CheckCase("Sitzung: Knopf öffnet den Chat, Mitschrift lesen, nichts angelegt bis zum Klick; Anlegen, Zusammenfassung, Notiz") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        var opened: TabyTab?
        model.onOpenTab = { opened = $0 }
        MeetingChatFakeData.start = .ok(start())
        MeetingChatFakeData.summary = .ok(draft)
        MeetingChatFakeData.written = []
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        try expectEqual(opened, .chat)
        try expectEqual(s.phase, .loading)
        await s.settled()
        try expectEqual(s.phase, .asking)
        try expectEqual(s.rows.count, 3)
        try expectEqual(fake.current.tasks.count, 0, "nichts angelegt vor dem Klick")
        s.toggle("c")
        s.createTasks(model: model)
        await s.settled()
        try expectEqual(s.phase, .summary)
        try expectEqual(fake.current.tasks.map(\.title), ["Angebot an Müller schicken", "Über Q2-Budget reden", "Abnahme-Termin vorschlagen"])
        try expect(s.steps.contains { $0.text == "3 Aufgaben angelegt" && $0.undoCount == 3 }, s.steps.map(\.text).joined(separator: "|"))
        try expect(s.summary != nil && !s.noteWritten, "Zusammenfassung steht im Chat, Notiz noch nicht")
        try expectEqual(MeetingChatFakeData.written.count, 0, "Notiz erst nach „In die Notiz übernehmen“")
        s.writeNote(model: model)
        await s.settled()
        try expect(s.noteWritten && MeetingChatFakeData.written == [draft.text], "Notiz geschrieben")
        try expect(s.toast?.text == "In die Notiz übernommen" && s.toast?.undoStepId == s.steps.last?.id, "Toast mit Rückgängig an diesem Schritt")
        let last = try expectNotNil(s.steps.last)
        try expect(s.undoable(last) && !s.undoable(s.steps.first { $0.id.hasPrefix("made") }!), "nur die jüngste Zeile bietet Rückgängig")
      },

      CheckCase("Rückgängig je Eintrag: nimmt genau diesen zurück, die Sammelzeile zählt mit, der Stand überlebt den Neustart, Fehler bleibt ehrlich") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.saved = nil; MeetingChatFakeData.undoneEntries = []; MeetingChatFakeData.undoResult = .ok(Empty())
        var st = start()
        st.threadId = "t1"
        MeetingChatFakeData.start = .ok(st)
        MeetingChatFakeData.summary = .ok(draft)
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.createTasks(model: model)
        await s.settled()
        try expectEqual(s.created.map(\.title), ["Angebot an Müller schicken", "Abnahme-Termin vorschlagen"], "je Vorschlag die erzeugte Id gemerkt")
        try expectEqual(s.created.map(\.id), fake.current.tasks.map(\.id))
        try expect(s.showsCreatedList, "ab zwei Einträgen die Liste mit Rückgängig je Eintrag")
        let second = s.created[1]
        s.undoCreated(second.id, model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expectEqual(MeetingChatFakeData.undoneEntries.map(\.id), [second.id], "genau dieser Eintrag, sonst keiner")
        try expectEqual(fake.current.tasks.map(\.title), ["Angebot an Müller schicken"], "nur er ist weg")
        try expect(s.undoneCreated == [second.id], "als zurückgenommen markiert")
        let made = try expectNotNil(s.steps.first { $0.id.hasPrefix("made") })
        try expectEqual(made.undoCount, 1, "Sammelzeile zählt mit")
        try expectEqual(MeetingChatFakeData.saved?.created?.map(\.id), [s.created[0].id], "Stand ohne den zurückgenommenen")
        // Neustart: die Einträge sind wieder da, einzeln rücknehmbar (die Sammelzeile gibt es nicht mehr).
        let fresh = MeetingChatSession()
        fresh.restore(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expectEqual(fresh.created.map(\.title), ["Angebot an Müller schicken"])
        try expect(fresh.showsCreatedList && fresh.steps.contains { $0.text == "1 Aufgabe angelegt" && $0.undoCount == nil }, "nach dem Neustart: Liste, keine Sammelzeile")
        // Fehler: nichts als zurückgenommen markiert, ehrlicher Hinweis.
        MeetingChatFakeData.undoResult = .failure(code: "EXPIRED", error: "Das lässt sich nicht mehr zurücknehmen.")
        fresh.undoCreated(fresh.created[0].id, model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fresh.undoneCreated.isEmpty && fresh.steps.contains { $0.kind == .warn && $0.text.contains("nicht mehr zurücknehmen") }, "Fehler bleibt sichtbar")
        MeetingChatFakeData.undoResult = .ok(Empty())
      },

      CheckCase("Erinnerungs-Karte: „Weitermachen“ springt in den Meeting-Chat, „Später“ zählt die Minuten neu, beide schließen die Karte") {
        try await MainActor.run {
          let (store, model, _, _) = ShellChecks.makeStore(sample: false)
          MeetingChatFakeData.touched = []
          MeetingChatFakeData.start = .failure(code: "EMPTY", error: "x")
          var opened: TabyTab?
          model.onOpenTab = { opened = $0 }
          let note = TabyNotification(title: "Meeting-Notizen noch offen", body: "b", meetingNotesId: "m9")
          model.showFlash(note); store.tick()
          try expectEqual(store.machine.mode, .flash)
          try expectEqual(store.machine.flashDuration, store.machine.timing.flashWithActions, "Karte mit Knöpfen bleibt länger")
          store.snoozeMeetingNotes("m9")
          try expectEqual(MeetingChatFakeData.touched, ["m9"], "Später: Wartezeit zählt neu")
          try expect(store.machine.mode != .flash, "Karte zu")
          model.showFlash(note); store.tick()
          try expectEqual(store.machine.mode, .flash)
          store.continueMeetingNotes("m9")
          try expectEqual(opened, .chat, "Weitermachen: Chat offen")
          try expectEqual(MeetingChatSession.shared.meetingId, "m9")
          try expect(store.machine.mode != .flash, "Karte zu")
          MeetingChatSession.shared.reset()
          // Bei offener Insel wartet die Karte, bis sie schließt.
          var m = IslandStateMachine()
          m.open(tab: nil, now: 0)
          m.showFlash(note, now: 0)
          try expect(m.flash == nil, "offen: nicht sofort")
          m.close(); m.tick(now: 1)
          try expectEqual(m.flash?.meetingNotesId, "m9", "nach dem Schließen erscheint sie")
        }
      },

      CheckCase("Sitzung: Rückgängig nimmt nur zurück, was oben liegt; sonst ehrlicher Hinweis, nichts Fremdes") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        MeetingChatFakeData.summary = .ok(draft)
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.createTasks(model: model)
        await s.settled()
        let made = try expectNotNil(s.steps.first { $0.id.hasPrefix("made") })
        // Oben auf dem Stapel liegt etwas anderes: nichts wird zurückgenommen.
        fake.current.undoLabel = "Aufgabe gelöscht"
        await model.refresh()
        s.undo(made.id, model: model)
        try await Task.sleep(for: .milliseconds(150))
        try expect(fake.current.undoLabel == "Aufgabe gelöscht", "fremder Schritt bleibt")
        try expect(!(s.steps.first { $0.id == made.id }?.undone ?? true), "nicht als zurückgenommen markiert")
        try expect(s.steps.contains { $0.kind == .warn && $0.text.contains("nicht mehr zurücknehmen") }, "ehrlicher Hinweis")
      },

      CheckCase("Sitzung: „Nur Zusammenfassung“ legt nichts an; ohne Modell ehrlicher Fehler und Wiederholen") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start(own: [own1], hasModel: false, lines: 1))
        MeetingChatFakeData.summary = .failure(code: "NO_MODEL", error: "Ohne Modell kann ich nicht zusammenfassen.")
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.summarizeOnly(model: model)
        await s.settled()
        try expectEqual(s.phase, .summary)
        try expectEqual(s.summaryError, "Ohne Modell kann ich nicht zusammenfassen.")
        try expectEqual(fake.current.tasks.count, 0)
        MeetingChatFakeData.summary = .ok(draft)
        s.retrySummary(model: model)
        await s.settled()
        try expect(s.summary != nil && s.summaryError == nil, "Wiederholen klappt")
      },

      CheckCase("Sitzung: leere Mitschrift zeigt den Hinweis; „Diesmal nachfragen“ reicht forceAsk durch; Auto schreibt schon geschrieben") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .failure(code: "EMPTY", error: "In der Termin-Notiz steht noch nichts.")
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        try expectEqual(s.phase, .empty("In der Termin-Notiz steht noch nichts."))
        var auto = start()
        auto.summary = draft; auto.summaryWritten = true; auto.templateSections = ["Kurz", "Entscheidungen"]
        MeetingChatFakeData.start = .ok(auto)
        MeetingChatFakeData.forceAsk = []
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T14:41", forceAsk: true, model: model)
        await s.settled()
        try expectEqual(MeetingChatFakeData.forceAsk, [true])
        try expectEqual(s.phase, .summary)
        try expect(s.noteWritten && s.noteWrittenAt == "2026-10-11T14:41", "Notiz schon geschrieben")
        try expect(s.steps.contains { $0.id.hasPrefix("note") && $0.undoCount == 1 }, "Rückgängig an der Notiz-Zeile")
        try expectEqual(fake.current.tasks.count, 0, "auch mit Vorlage keine Aufgabe ohne Klick")
      },

      CheckCase("Karte bleibt: Klick auf „Meeting zusammenfassen“ erledigt nichts; erst Liste UND Zusammenfassung erledigen sie") {
        let fake = FakeServices(sample: false)
        fake.current.meeting = MeetingBrief(id: "m1", phase: .ended, title: title, start: "2026-10-11T14:00", end: "2026-10-11T14:38", prepNoteId: "n")
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        MeetingChatFakeData.summary = .ok(draft)
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        try expect(fake.current.meeting != nil && s.holds("m1") && !s.holds("m2"), "Karte noch da, Sitzung hält sie nur zurück")
        // Schließen bei offener Liste: Abbruch, Karte kommt wieder (nicht erledigt).
        s.finish(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting != nil && !s.holds("m1"), "Abbruch: Karte bleibt erhalten und wird wieder gezeigt")
        // Liste angelegt, Zusammenfassung steht: „Schließen“ verwirft sie bewusst, dann ist das Meeting fertig.
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.createTasks(model: model)
        await s.settled()
        try expect(fake.current.meeting != nil, "nach Anlegen noch nicht erledigt")
        s.finish(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting == nil, "Liste abgeschlossen + Zusammenfassung abgeschlossen: Karte erledigt")
      },

      CheckCase("Karte bleibt: Zusammenfassung ohne entschiedene Liste, Chat leeren und Neustart erledigen die Karte nicht; „Nur Zusammenfassung“ + übernehmen schon") {
        let fake = FakeServices(sample: false)
        let brief = MeetingBrief(id: "m1", phase: .ended, title: title, start: "2026-10-11T14:00", end: "2026-10-11T14:38", prepNoteId: "n")
        fake.current.meeting = brief
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        MeetingChatFakeData.summary = .ok(draft)
        let s = MeetingChatSession()
        var auto = start()
        auto.summary = draft; auto.summaryWritten = true
        MeetingChatFakeData.start = .ok(auto)
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        try expectEqual(s.phase, .summary)
        s.finish(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting != nil, "Notiz geschrieben, aber Liste nie entschieden: Karte bleibt")
        MeetingChatFakeData.start = .ok(start())
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.reset(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting != nil && !s.holds("m1"), "Chat leeren = Abbruch: Karte kommt wieder")
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.summarizeOnly(model: model)
        await s.settled()
        s.writeNote(model: model)
        await s.settled()
        s.finish(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting == nil && fake.current.tasks.isEmpty, "Nur Zusammenfassung + Notiz: erledigt, nichts angelegt")
      },

      CheckCase("Später zusammenfassen: Sitzung bleibt erhalten, Karte kommt zurück, „Weiter zusammenfassen“ setzt fort, „Verwerfen“ erledigt ohne Anlegen") {
        let fake = FakeServices(sample: false)
        fake.current.meeting = MeetingBrief(id: "m1", phase: .ended, title: title, start: "2026-10-11T14:00", end: "2026-10-11T14:38", prepNoteId: "n")
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.toggle("c")
        s.park(model: model)
        try expect(s.isParked("m1") && !s.holds("m1") && s.undecided == 3, "geparkt: Karte darf erscheinen, 3 offen")
        try expect(fake.current.meeting != nil, "nicht erledigt")
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:10", model: model)
        try expect(s.holds("m1") && s.rows.count == 3 && s.rows[1].selected, "Weiter: Liste wie verlassen")
        s.park(model: model)
        s.discard(meeting: "m1", model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fake.current.meeting == nil && fake.current.tasks.isEmpty && !s.active, "Verwerfen: erledigt, nichts angelegt")
      },

      CheckCase("Neustart: Vorschläge werden bei jeder Änderung gesichert und kommen geparkt zurück (nichts angelegt); Verwerfen und Chat-Reset räumen den Stand weg") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.saved = nil
        var st = start()
        st.threadId = "t1"
        MeetingChatFakeData.start = .ok(st)
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        try expectEqual(MeetingChatFakeData.saved?.rows.count, 3, "nach dem Lesen gesichert")
        s.toggle("c")
        try expectEqual(MeetingChatFakeData.saved?.rows.first { $0.candidate.id == "c" }?.selected, true, "Haken gesichert")
        s.drop("b")
        try expectEqual(MeetingChatFakeData.saved?.rows.map(\.candidate.id), ["a", "c"], "entfernte Zeile gesichert")
        let before = s.rows.map(\.candidate)
        let writtenBefore = MeetingChatFakeData.written.count
        // Neustart: neue Sitzung, derselbe gesicherte Stand.
        let fresh = MeetingChatSession()
        fresh.restore(model: model)
        try await Task.sleep(for: .milliseconds(100))
        try expect(fresh.isParked("m1") && fresh.phase == .asking && fresh.threadId == "t1", "geparkt, Chat bekannt")
        try expectEqual(fresh.rows.map(\.candidate), before, "gleiche Vorschläge samt Zitat")
        try expect(fresh.rows.first { $0.id == "c" }?.selected == true && fresh.undecided == 2, "Haken bleibt, zwei offen")
        try expect(fake.current.tasks.isEmpty && MeetingChatFakeData.written.count == writtenBefore, "nichts angelegt oder geschrieben")
        fresh.discard(meeting: "m1", model: model)
        try expectEqual(MeetingChatFakeData.saved == nil, true, "Verwerfen räumt den Stand weg")
        let again = MeetingChatSession()
        again.restore(model: model)
        try await Task.sleep(for: .milliseconds(50))
        try expect(!again.active, "ohne Stand keine Sitzung")
      },

      CheckCase("Bestätigungskarte erscheint nur im Chat ihres Ursprungs (nil = Hauptchat)") {
        let main = PendingConfirmation(id: "1", tool: "delete_task", summary: "a", createdAt: "2026-10-11T08:00")
        let x = PendingConfirmation(id: "2", tool: "delete_task", summary: "b", createdAt: "2026-10-11T08:00", threadId: "x")
        try expectEqual(ConfirmationCards.visible([main, x], in: "main").map(\.id), ["1"])
        try expectEqual(ConfirmationCards.visible([main, x], in: "x").map(\.id), ["2"])
        try expectEqual(ConfirmationCards.visible([main, x], in: "y").count, 0)
      },

      CheckCase("Karte bleibt: dasselbe Meeting erneut öffnen kehrt zur laufenden Sitzung zurück, ohne sie zu verwerfen") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        s.toggle("c")
        let before = s.rows
        var opened: TabyTab?
        model.onOpenTab = { opened = $0 }
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:05", model: model)
        try expectEqual(opened, .chat)
        try expect(s.rows == before && s.phase == .asking, "Auswahl bleibt")
      },

      CheckCase("Freitext in der Sitzung: Liste ändert sich (Zeile, entfernt, hinzugefügt, andere Person), nichts angelegt; Frage geht in den Chat; ohne Modell bleibt der Text") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        MeetingChatFakeData.start = .ok(start())
        let s = MeetingChatSession()
        s.begin(meetingId: "m1", title: title, now: "2026-10-11T09:00", model: model)
        await s.settled()
        try expect(s.listOpen, "Liste offen")
        var edited = own2; edited.text = "Angebot an Frau Meier schicken"; edited.due = "2026-10-16"
        var gone = unclear; gone.owner = "Anna"
        let added = ActionCandidate(id: "rev-1", text: "Raum buchen", owner: "ich", confidence: .marked, evidence: "")
        MeetingChatFakeData.revise = .ok(MeetingChatRevision(proposals: [own1, edited, added], movedToOthers: [gone],
                                                            changes: ["Aufgabe 3 geändert: Titel, Datum"], notices: []))
        var outcome: MeetingChatSession.Outcome?
        s.revise("Aufgabe 3 heißt eigentlich …", model: model) { outcome = $0 }
        await s.settled()
        try expect(outcome == .handled, "behandelt")
        try expectEqual(s.rows.map(\.candidate.text), ["Angebot an Müller schicken", "Angebot an Frau Meier schicken", "Raum buchen"])
        try expectEqual(s.rows.map(\.selected), [true, true, true], "geänderte und neue Zeilen sind angehakt")
        try expect(s.start?.others.contains { $0.id == "c" } == true, "andere Person: nur Hinweis")
        try expect(s.steps.contains { $0.text == "Aufgabe 3 geändert: Titel, Datum" }, "Schritt sichtbar")
        try expectEqual(s.phase, .asking)
        try expectEqual(fake.current.tasks.count, 0, "nichts angelegt vor „Aufgaben anlegen“")
        MeetingChatFakeData.revise = .ok(MeetingChatRevision(proposals: s.rows.map(\.candidate)))
        s.revise("Wann ist das Meeting?", model: model) { outcome = $0 }
        await s.settled()
        try expect(outcome == .passThrough, "Frage = normaler Chat")
        MeetingChatFakeData.revise = .failure(code: "NO_MODEL", error: "Ohne Modell kann ich das nicht umschreiben – ändere die Zeile mit „Ändern“.")
        s.revise("Aufgabe 1 heißt B", model: model) { outcome = $0 }
        await s.settled()
        try expect(outcome == .restore && s.reviseNote?.hasPrefix("Ohne Modell") == true && s.phase == .asking, "ehrlicher Hinweis, Text bleibt")
        s.createTasks(model: model)
        await s.settled()
        try expect(s.listOpen == false, "nach dem Anlegen kein Freitext-Eingang mehr")
      },

      CheckCase("Freitext: Zeilen-Logik behält Haken unveränderter Zeilen, wählt „unklar“ ab und prüft Urlaub am neuen Datum") {
        var rows = MeetingChatLogic.rows(start(), settings: settings())
        rows[0].selected = false
        var unclearNow = own2; unclearNow.owner = nil
        var onVacation = own1; onVacation.due = "2026-10-20"
        let rev = MeetingChatRevision(proposals: [onVacation, unclear, unclearNow])
        let out = MeetingChatLogic.revised(rows, rev, settings: settings())
        try expectEqual(out[0].warning, "Urlaub")
        try expect(out[0].changed && !out[1].changed, "nur geänderte Zeilen tragen den Strich")
        try expect(MeetingChatLogic.meta(out[0], fromCode: false, today: "2026-10-11").hasSuffix("geändert"), "Meta-Zeile nennt „geändert“")
        try expect(out[0].selected, "geänderte Zeile ist deine Entscheidung (angehakt)")
        try expectEqual(out[1].selected, false, "unveränderte Zeile bleibt wie sie war")
        try expectEqual(out[2].selected, false, "Zuständigkeit abgewählt")
      },
    ]
  }

  // MARK: Snapshots

  @MainActor private static func wrap<V: View>(_ v: V, _ model: AppModel) -> AnyView {
    AnyView(v.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
  }

  @MainActor private static func card(_ phase: MeetingChatSession.Phase, start s: MeetingChatStart? = start(),
                                      rows: [MeetingChatLogic.Row]? = nil, steps: [MeetingChatLogic.Step]? = nil,
                                      summary: MeetingSummaryDraft? = nil, written: Bool = false, error: String? = nil,
                                      editing: String? = nil, height: CGFloat = 520, reviseNote: String? = nil) -> AnyView {
    let fake = FakeServices(sample: false)
    let model = AppModel(services: fake, preloaded: fake.current)
    let session = MeetingChatSession()
    let r = rows ?? s.map { MeetingChatLogic.rows($0, settings: settings()) } ?? []
    session.preview(title: title, phase: phase, start: s, rows: r, steps: steps ?? s.map { MeetingChatLogic.startSteps($0, rows: r) } ?? [],
                    summary: summary, noteWritten: written, noteWrittenAt: "2026-10-11T14:41", summaryError: error,
                    reviseNote: reviseNote)
    session.editing = editing
    return wrap(MeetingChatCard(session: session).padding(14).frame(width: TabLayout.contentWidth, alignment: .topLeading)
      .background(Theme.palette.island), model)
  }

  /// Die Karte nach dem Meeting (Mockup 1a ohne, 1b mit Vorlage und „ohne Rückfrage“).
  /// Termin-Notiz mit 146 Mitschrift-Zeilen (wie im Mockup: „146 Zeilen“).
  static func transcriptNote() -> Note {
    let lines = (0..<146).map { String(format: "- [%02d:%02d] %@: Satz %d", $0 / 60, $0 % 60, $0 % 2 == 0 ? "Ich" : "Andere", $0) }
    return Note(id: "n-9", title: "Notizen: \(title)", content: MeetingPrep.appendingMitschrift(lines, to: "## Agenda\n- Preis\n"),
                createdAt: "", updatedAt: "", meetingKey: "preview")
  }

  @MainActor private static func endedCard(template: Bool) -> AnyView {
    let meeting = MeetingBrief(id: "m1", phase: .ended, title: title, start: "2026-10-11T14:00", end: "2026-10-11T14:38", prepNoteId: "n-9")
    let fake = FakeServices(sample: false)
    fake.current.meeting = meeting
    fake.current.notes = [transcriptNote()]
    if template {
      fake.current.settings.meetingTemplate = "Kurz\nEntscheidungen\nOffene Fragen\nAufgaben"
      fake.current.settings.meetingTemplateAuto = true
    }
    let model = AppModel(services: fake, preloaded: fake.current)
    return wrap(MeetingCardView(meeting: meeting, saved: nil, onSaved: { _ in }, onDone: {}).padding(14)
      .background(Theme.palette.island), model)
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 520)
    return [
      SnapshotSpec("meeting-chat-ask", size: size) { card(.asking) },
      SnapshotSpec("meeting-chat-ask-edit", size: size) { card(.asking, editing: "c") },
      SnapshotSpec("meeting-chat-ask-revised", size: size) {
        var edited = own2; edited.text = "Abnahme-Termin vorschlagen"; edited.due = "2026-10-13"
        var q2 = unclear; q2.owner = "ich"; q2.due = "2026-11-27"; q2.text = "Q2-Budget klären"
        let rev = MeetingChatRevision(proposals: [own1, edited, q2], changes: ["Aufgabe 3 geändert: Datum", "Aufgabe 2 geändert: Titel, Zuständigkeit, Datum"])
        let base = MeetingChatLogic.rows(start(), settings: settings())
        let rows = MeetingChatLogic.revised([base[0], base[2], base[1]], rev, settings: settings())
        var steps = MeetingChatLogic.startSteps(start(), rows: rows)
        steps += rev.changes.enumerated().map { MeetingChatLogic.Step(id: "rev\($0.offset)", kind: .ok, text: $0.element) }
        return card(.asking, rows: rows, steps: steps)
      },
      SnapshotSpec("meeting-chat-ask-freitext-nomodel", size: size) {
        let r = MeetingChatLogic.rows(start(), settings: settings())
        return card(.asking, rows: r, steps: MeetingChatLogic.startSteps(start(), rows: r),
                    reviseNote: "Ohne Modell kann ich das nicht umschreiben – ändere die Zeile mit „Ändern“. Angelegt ist nichts.")
      },
      SnapshotSpec("meeting-chat-ask-nomodel", size: size) {
        let s = start(own: [own1, unclear], others: [], fromCode: true, hasModel: false)
        return card(.asking, start: s)
      },
      SnapshotSpec("meeting-chat-summary", size: CGSize(width: TabLayout.contentWidth, height: 560)) {
        var steps = MeetingChatLogic.startSteps(start(), rows: [])
        steps.append(.init(id: "made", kind: .ok, text: "2 Aufgaben angelegt", undoCount: 2, undoLabel: MeetingChatLogic.tasksUndoLabel))
        return card(.summary, rows: [], steps: steps, summary: draft)
      },
      SnapshotSpec("meeting-chat-summary-written", size: CGSize(width: TabLayout.contentWidth, height: 560)) {
        var steps = [MeetingChatLogic.linesStep(start())]
        steps.append(.init(id: "sum", kind: .ok, text: "Zusammengefasst"))
        steps.append(.init(id: "note", kind: .ok, text: "In die Termin-Notiz geschrieben", undoCount: 1))
        return card(.summary, rows: [], steps: steps, summary: draft, written: true)
      },
      SnapshotSpec("meeting-chat-auto", size: CGSize(width: TabLayout.contentWidth, height: 600)) {
        var s = start()
        s.templateSections = ["Kurz", "Entscheidungen", "Offene Fragen", "Aufgaben"]
        let rows = MeetingChatLogic.rows(s, settings: settings())
        let steps = [MeetingChatLogic.linesStep(s),
                     MeetingChatLogic.Step(id: "tpl", kind: .ok, text: "Nach deiner Vorlage zusammengefasst: 4 Abschnitte"),
                     MeetingChatLogic.Step(id: "note", kind: .ok, text: "In die Termin-Notiz geschrieben", undoCount: 1)]
        return card(.summary, start: s, rows: rows, steps: steps, summary: draft, written: true)
      },
      SnapshotSpec("meeting-chat-empty", size: CGSize(width: TabLayout.contentWidth, height: 200)) {
        card(.empty("In der Termin-Notiz steht noch nichts."), start: nil,
             steps: [.init(id: "empty", kind: .warn, text: "Mitschrift leer: 0 Zeilen")])
      },
      SnapshotSpec("meeting-chat-nomodel-summary", size: CGSize(width: TabLayout.contentWidth, height: 260)) {
        let s = start(own: [], others: [], hasModel: false)
        return card(.summary, start: s, rows: [], steps: [MeetingChatLogic.linesStep(s), .init(id: "nomodel", kind: .err, text: "Kein Modell erreichbar")],
                    error: "Ohne Modell kann ich nicht zusammenfassen.")
      },
      SnapshotSpec("meeting-card-open", size: CGSize(width: TabLayout.contentWidth, height: 210)) {
        let meeting = MeetingBrief(id: "preview", phase: .ended, title: title, start: "2026-10-11T14:00", end: "2026-10-11T14:38", prepNoteId: "n-9")
        let fake = FakeServices(sample: false)
        fake.current.meeting = meeting
        fake.current.notes = [transcriptNote()]
        let model = AppModel(services: fake, preloaded: fake.current)
        let session = MeetingChatSession()
        let s = start()
        session.preview(title: title, phase: .asking, start: s, rows: MeetingChatLogic.rows(s, settings: settings()), steps: [], parked: true)
        session.preview(title: title, phase: .asking, start: s, rows: Array(MeetingChatLogic.rows(s, settings: settings()).prefix(2)), steps: [], parked: true)
        return wrap(MeetingCardView(meeting: meeting, saved: nil, onSaved: { _ in }, onDone: {}, session: session).padding(14)
          .background(Theme.palette.island), model)
      },
      SnapshotSpec("meeting-chat-created-list", size: CGSize(width: TabLayout.contentWidth, height: 420)) {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        let session = MeetingChatSession()
        var steps = [MeetingChatLogic.linesStep(start())]
        steps.append(.init(id: "made-1", kind: .ok, text: "3 Aufgaben angelegt", undoCount: 3, undoLabel: MeetingChatLogic.tasksUndoLabel))
        session.preview(title: title, phase: .summary, start: start(), rows: [], steps: steps, summary: draft,
                        created: [MeetingChatCreated(id: "t1", title: "Angebot an Müller schicken", stepId: "made-1"),
                                  MeetingChatCreated(id: "t2", title: "Abnahme-Termin vorschlagen", stepId: "made-1"),
                                  MeetingChatCreated(id: "t3", title: "Q2-Budget klären", stepId: "made-1")],
                        undoneCreated: ["t2"])
        return wrap(MeetingChatCard(session: session).padding(14).frame(width: TabLayout.contentWidth, alignment: .topLeading)
          .background(Theme.palette.island), model)
      },
      SnapshotSpec("meeting-chat-summary-toast", size: CGSize(width: TabLayout.contentWidth, height: 560)) {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        let session = MeetingChatSession()
        var steps = [MeetingChatLogic.linesStep(start())]
        steps.append(.init(id: "note", kind: .ok, text: "In die Termin-Notiz geschrieben", undoCount: 1))
        session.preview(title: title, phase: .summary, start: start(), rows: [], steps: steps, summary: draft, noteWritten: true,
                        noteWrittenAt: "2026-10-11T14:41")
        session.showToast("In die Notiz übernommen", undoStepId: "note")
        return wrap(MeetingChatCard(session: session).padding(14).frame(width: TabLayout.contentWidth, alignment: .topLeading)
          .background(Theme.palette.island), model)
      },
      SnapshotSpec("meeting-card-ended", size: CGSize(width: TabLayout.contentWidth, height: 190)) { endedCard(template: false) },
      SnapshotSpec("meeting-card-ended-template", size: CGSize(width: TabLayout.contentWidth, height: 190)) { endedCard(template: true) },
      SnapshotSpec("meeting-template-editor", size: CGSize(width: TabLayout.contentWidth, height: 520)) {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake, preloaded: fake.current)
        let note = Note(id: "n", title: "Angebot Müller GmbH – Agenda", content: "## Zusammenfassung\n" + draft.text, createdAt: "", updatedAt: "2026-10-10T10:00", meetingKey: "k")
        return wrap(MeetingTemplateEditor(template: .constant("Kurz | 2 Sätze\nEntscheidungen | Beschlossenes\nRisiken"), auto: .constant(true), notes: [note])
          .padding(14).frame(width: TabLayout.contentWidth).background(Theme.palette.island), model)
      },
    ]
  }
}
