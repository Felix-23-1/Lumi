// Prüfungen „Meeting zusammenfassen“ im Chat gegen den echten Kern (SQLite im Speicher): nichts wird ohne Klick
// angelegt, Aufgaben anderer nie, jede Mitschrift wird zusammengefasst, die Vorlage fließt in den Prompt,
// „ohne Rückfrage“ schreibt nur die Notiz, Notaus sperrt. Grenzen: Modell-HTTP per StubServer.
import Foundation

enum MeetingChatChecks {
  static let noItems = StubServer.text("{\"items\":[]}")
  static let summaryReply = StubServer.text("## Kurz\n- Preis geklärt\n## Entscheidungen\n- Start im Januar\n## Offene Fragen\n- keine\n## Aufgaben\n- Anna passt Folie 3 an\n")

  static func long() -> String {
    let filler = (0..<146).map { i in
      String(format: "- [%02d:%02d] %@: Satz Nummer %d", i / 60, i % 60, i % 2 == 0 ? "Ich" : "Andere", i)
    }
    let asks = (0..<14).map { i in
      String(format: "- [%02d:%02d] Ich: Ich schicke w%da w%db w%dc w%dd bis Freitag.", 3 + i / 60, i % 60, i, i, i, i)
    }
    return (filler + asks).joined(separator: "\n")
  }

  @MainActor static var integration: [CheckCase] {
    [
      CheckCase("Vorlage: Abschnitte lesen, bereinigen, Standard bei leer, Standard wird nicht als Vorlage gespeichert") {
        try expectEqual(MeetingSummary.sections(template: "").map(\.name), ["Kurz", "Entscheidungen", "Offene Fragen", "Aufgaben"])
        let s = MeetingSummary.sections(template: "# Kurz | 2 Sätze\n**Risiken**\nrisiken\n\n")
        try expectEqual(s, [.init(name: "Kurz", hint: "2 Sätze"), .init(name: "Risiken")])
        try expectEqual(MeetingSummary.template(from: MeetingSummary.defaultSections), "")
        try expectEqual(MeetingSummary.template(from: s), "Kurz | 2 Sätze\nRisiken")
        try expect(!MeetingSummary.hasTemplate("Kurz | 2 Sätze\nEntscheidungen | Beschlossenes\nOffene Fragen\nAufgaben | mit Zuständigem und Datum"), "Standard ist keine Vorlage")
        try expect(MeetingSummary.isAuto(template: "Risiken", auto: true) && !MeetingSummary.isAuto(template: "Risiken", auto: false) && MeetingSummary.isAuto(template: "", auto: true), "der Schalter entscheidet allein")
        let prompt = MeetingSummary.summaryPrompt(title: "T", minutes: "x", sections: s, maxChars: 100)
        try expect(prompt.contains("## Kurz\n- (2 Sätze;") && prompt.contains("## Risiken"), prompt)
      },

      CheckCase("146 Zeilen Mitschrift: Vorschläge höchstens 10, nichts angelegt ohne Bestätigung, ohne Modell ehrlich Code") {
        let rig = try IntegrationRig()
        let id = try await ActionItemChecks.meeting(rig, minutes: long())
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expectEqual(start.lineCount, 160)
        try expectEqual(start.own.count, MeetingPrep.maxSummaryTasks)
        try expect(start.fromCode && !start.hasModel, "ohne Modell aus dem Code")
        try expectEqual(try rig.svc.store.tasks.list().count, 0)
        try expect(start.own.allSatisfy { ActionItems.ownership($0) == .own && $0.due != nil }, "eigene mit Datum")
      },

      CheckCase("Fremde Aufgaben werden nie angelegt, auch wenn sie mitgeschickt werden; unklare nur auf Klick") {
        let rig = try IntegrationRig()
        let id = try await ActionItemChecks.meeting(rig)
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expect(start.others.contains { $0.owner == "Anna" }, "Anna steht bei den anderen")
        try expect(start.own.contains { $0.owner == "ich" && $0.text.contains("Angebot") }, "eigene Zusage")
        try expect(!start.own.contains { $0.owner == "Anna" }, "Anna nicht in deiner Liste")
        guard case .ok(let made) = await rig.svc.acceptMeetingActions(id, start.own + start.others) else {
          throw CheckFailure(message: "Anlegen fehlgeschlagen", location: "")
        }
        try expect(!made.isEmpty && made.allSatisfy { !$0.title.contains("Preisliste") && !$0.title.contains("Anna") }, made.map(\.title).joined(separator: ","))
        try expect(!(try rig.svc.store.tasks.list()).contains { $0.title.contains("Preisliste") }, "Aufgabe von Anna angelegt")
      },

      CheckCase("Mitschrift mit einer Zeile wird zusammengefasst; ganz leere hat einen Hinweis") {
        let rig = try IntegrationRig(modelReplies: [noItems, summaryReply])
        await rig.configureModel()
        let id = try await ActionItemChecks.meeting(rig, minutes: "- Angebot besprochen")
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "1 Zeile muss gehen", location: "") }
        try expectEqual(start.lineCount, 1)
        try expect(start.hasModel && !start.fromCode && start.summary == nil, "Rückfrage statt Auto")
        guard case .ok(let draft) = await rig.svc.meetingChatSummarize(id, template: nil) else { throw CheckFailure(message: "Zusammenfassung fehlt", location: "") }
        try expect(draft.text.contains("### Kurz\n- Preis geklärt") && draft.text.contains("### Aufgaben\n- Anna passt Folie 3 an"), draft.text)
        try expect(!draft.text.contains("keine"), "„keine“ fällt weg")
        let rig2 = try IntegrationRig()
        let id2 = try await ActionItemChecks.meeting(rig2, minutes: "- Einwilligung erteilt")
        let r = await rig2.svc.meetingChatStart(id2)
        try expect(!r.isOk && r.errorMessage == "In der Termin-Notiz steht noch nichts.", r.errorMessage ?? "")
      },

      CheckCase("Ohne Modell: keine Zusammenfassung, ehrlicher Hinweis; Notiz bleibt") {
        let rig = try IntegrationRig()
        let id = try await ActionItemChecks.meeting(rig)
        let before = try rig.svc.store.notes.get(meetingKey: id)?.content
        let r = await rig.svc.meetingChatSummarize(id, template: nil)
        guard case .failure(let code, let msg) = r else { throw CheckFailure(message: "Fehler erwartet", location: "") }
        try expectEqual(code, "NO_MODEL")
        try expect(msg.contains("Ohne Modell"), msg)
        try expectEqual(try rig.svc.store.notes.get(meetingKey: id)?.content, before)
      },

      CheckCase("Vorlage fließt in den Prompt ans Modell") {
        let rig = try IntegrationRig(modelReplies: [summaryReply])
        await rig.configureModel()
        _ = await rig.svc.updateSettings(SettingsPatch(meetingTemplate: "Kurz | 2 Sätze\nRisiken | nur echte"), apiKey: nil)
        let id = try await ActionItemChecks.meeting(rig, minutes: "- Angebot besprochen")
        _ = await rig.svc.meetingChatSummarize(id, template: nil)
        let body = rig.stub?.requests.last?.body?.jsonString() ?? ""
        try expect(body.contains("## Risiken") && body.contains("nur echte"), body)
        // Eine Vorschau mit anderer Vorlage nimmt diese, nicht die gespeicherte.
        _ = await rig.svc.meetingChatSummarize(id, template: "Zahlen")
        try expect((rig.stub?.requests.last?.body?.jsonString() ?? "").contains("## Zahlen"), "Vorlage der Vorschau")
      },

      CheckCase("Vorlage + „ohne Rückfrage“: Notiz geschrieben (rückgängig), aber keine Aufgabe angelegt") {
        let rig = try IntegrationRig(modelReplies: [noItems, summaryReply])
        await rig.configureModel()
        _ = await rig.svc.updateSettings(SettingsPatch(meetingTemplate: "Kurz\nEntscheidungen", meetingTemplateAuto: true), apiKey: nil)
        let id = try await ActionItemChecks.meeting(rig)
        let before = try rig.svc.store.notes.get(meetingKey: id)?.content ?? ""
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expect(start.summaryWritten && start.summary != nil, "geschrieben")
        try expectEqual(start.templateSections, ["Kurz", "Entscheidungen"])
        let after = try rig.svc.store.notes.get(meetingKey: id)?.content ?? ""
        try expect(after.contains("## Zusammenfassung\n### Kurz\n- Preis geklärt"), after)
        try expectEqual(try rig.svc.store.tasks.list().count, 0)
        _ = await rig.svc.undoLast()
        try expectEqual(try rig.svc.store.notes.get(meetingKey: id)?.content ?? "", before)
      },

      CheckCase("Schalter an ohne eigene Vorlage: Standard-Aufbau, Notiz geschrieben, Abschnitte benannt, keine Aufgabe") {
        let rig = try IntegrationRig(modelReplies: [noItems, summaryReply])
        await rig.configureModel()
        _ = await rig.svc.updateSettings(SettingsPatch(meetingTemplateAuto: true), apiKey: nil)
        let id = try await ActionItemChecks.meeting(rig)
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expect(start.summaryWritten, "geschrieben")
        try expectEqual(start.templateSections, ["Kurz", "Entscheidungen", "Offene Fragen", "Aufgaben"])
        try expectEqual(try rig.svc.store.tasks.list().count, 0)
      },

      CheckCase("Ohne Modell: getippte Stichpunkte ohne Auslöser werden als Vermutung angeboten (nicht vorgewählt, unklar)") {
        let rig = try IntegrationRig()
        let id = try await ActionItemChecks.meeting(rig, minutes: "- Angebot schicken\n- Folie 3 prüfen")
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expectEqual(start.own.map(\.text).sorted(), ["Angebot schicken", "Folie 3 prüfen"])
        try expect(start.own.allSatisfy { $0.confidence == .guess && ActionItems.ownership($0) == .unclear }, "unklar und nicht sicher")
        try expectEqual(try rig.svc.store.tasks.list().count, 0)
      },

      CheckCase("„Kannst du …?“ von „Andere“ bleibt unklar (bei mehreren Teilnehmern weiß Lumi nicht, wer „du“ ist)") {
        let line = ActionItems.Line(seconds: 5, speaker: .other, text: "Kannst du die Preisliste prüfen bis Freitag?")
        let c = ActionItems.build(text: "Preisliste prüfen", line: line, duePhrase: "bis Freitag", modelOwner: nil,
                                  today: ActionItemChecks.today, evidence: line.text)
        try expectEqual(ActionItems.ownership(c), .unclear)
      },

      CheckCase("Schalter aus: auch mit Vorlage fragt Lumi (nichts in die Notiz)") {
        let rig = try IntegrationRig(modelReplies: [noItems, summaryReply])
        await rig.configureModel()
        _ = await rig.svc.updateSettings(SettingsPatch(meetingTemplate: "Kurz"), apiKey: nil)
        let id = try await ActionItemChecks.meeting(rig)
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        try expect(!start.summaryWritten && start.summary == nil, "nicht geschrieben")
        try expect(!(try rig.svc.store.notes.get(meetingKey: id)?.content ?? "").contains("## Zusammenfassung"), "Notiz unverändert")
      },

      CheckCase("Notaus sperrt Schreiben und Anlegen") {
        let rig = try IntegrationRig()
        let id = try await ActionItemChecks.meeting(rig)
        guard case .ok(let start) = await rig.svc.meetingChatStart(id) else { throw CheckFailure(message: "Start fehlgeschlagen", location: "") }
        _ = await rig.svc.emergencyStop()
        let sv = await rig.svc.meetingChatStart(id)
        let sm = await rig.svc.meetingChatSummarize(id, template: nil)
        guard case .failure(let c0, _) = sv, case .failure(let c00, _) = sm else { throw CheckFailure(message: "LOCKED erwartet", location: "") }
        try expectEqual(c0, "LOCKED")
        try expectEqual(c00, "LOCKED")
        let w = await rig.svc.meetingChatWriteSummary(id, text: "### Kurz\n- x")
        guard case .failure(let c1, _) = w else { throw CheckFailure(message: "LOCKED erwartet", location: "") }
        let a = await rig.svc.acceptMeetingActions(id, start.own)
        guard case .failure(let c2, _) = a else { throw CheckFailure(message: "LOCKED erwartet", location: "") }
        try expectEqual(c1, "LOCKED")
        try expectEqual(c2, "LOCKED")
        try expectEqual(try rig.svc.store.tasks.list().count, 0)
        try expect(!(try rig.svc.store.notes.get(meetingKey: id)?.content ?? "").contains("## Zusammenfassung"), "Notiz unverändert")
      },

      CheckCase("Datum und Urlaub rechnet der Code: Hinweis am Urlaubstag, sonst keiner") {
        var s = TabySettings.defaults
        s.freeDays.vacations = ["2026-12-21..2026-12-23"]
        try expectEqual(MeetingSummary.dueWarning(settings: s, due: "2026-12-21"), "Urlaub")
        try expectEqual(MeetingSummary.dueWarning(settings: s, due: "2026-12-18"), nil)
        try expectEqual(MeetingSummary.dueWarning(settings: s, due: nil), nil)
      },
    ]
  }
}
