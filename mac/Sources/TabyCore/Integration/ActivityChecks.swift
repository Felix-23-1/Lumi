// Prüfungen der Seite „Was hat Lumi getan?“ am Kern: Zeile je Werkzeug-Art, gezieltes Rückgängig (auch für ältere
// Einträge), abgelaufenes Fenster (injizierte Uhr), Gesendetes ohne Rückgängig, keine Inhalte. Alles ohne Modell.
import Foundation

@MainActor
enum ActivityChecks {
  /// Führt ein Werkzeug wie das Modell im Chat aus (Akteur „Modell“, Vorher-Zustand wird gemerkt).
  @discardableResult
  static func asModel(_ svc: CoreServices, _ tool: String, _ args: [String: JSONValue]) async -> JSONValue {
    await svc.runUndoable(tool, .object(args), ctx: svc.toolContext(actor: .assistant), auditActor: AuditActor.model)
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Aktivität: Zeile je Werkzeug-Art mit Quelle, Kurztext und Rückgängig-Art; Nutzer und Fehlschläge fehlen") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let oldraw = await svc.addTask(title: "Geheimer Titel", notes: nil, due: nil).value
        let old = try expectNotNil(oldraw)
        await asModel(svc, "delete_task", ["id": .string(old.id)])
        await asModel(svc, "add_task", ["title": .string("Neu")])
        svc.audit(actor: AuditActor.model, tool: "send_mail", confirmed: true, ok: true)
        svc.audit(actor: AuditActor.model, tool: "send_message", confirmed: true, ok: true)
        svc.audit(actor: AuditActor.telegram, tool: "relay_add_task", confirmed: true, ok: true, summary: "Unterwegs: Aufgabe angelegt")
        svc.audit(actor: AuditActor.telegram, tool: "telegram_message", confirmed: false, ok: true, summary: "Nachricht erhalten: Inhalt")
        svc.audit(actor: AuditActor.model, tool: "delete_note", confirmed: true, ok: false)
        svc.audit(actor: AuditActor.user, tool: "add_note", confirmed: false, ok: true)
        svc.audit(actor: AuditActor.model, tool: "remember_fact", confirmed: false, ok: true)
        let list = await svc.listActivity(limit: 50)
        try expectEqual(list.map(\.text), ["Fakt gemerkt", "Unterwegs: Aufgabe angelegt", "Nachricht gesendet", "Mail gesendet",
                                           "Aufgabe angelegt", "Aufgabe gelöscht"], "nur Lumi, nur Erfolg, neueste zuerst")
        try expectEqual(list.map(\.source), [.chat, .telegram, .chat, .chat, .chat, .chat])
        try expectEqual(list.map(\.undo), [.notPossible, .notPossible, .sent, .sent, .notPossible, .available])
        try expect(!list.contains { $0.text.contains("Geheim") || $0.text.contains("Inhalt") }, "keine Titel oder Inhalte im Text")
        let capped = await svc.listActivity(limit: 2)
        try expectEqual(capped.count, 2, "Limit")
      },

      CheckCase("Aktivität: Rückgängig nimmt einen älteren Eintrag zurück und lässt den neuesten unberührt") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let araw = await svc.addTask(title: "Alt", notes: nil, due: nil).value
        let a = try expectNotNil(araw)
        let braw = await svc.addTask(title: "Neu", notes: nil, due: nil).value
        let b = try expectNotNil(braw)
        await asModel(svc, "delete_task", ["id": .string(a.id)])
        await asModel(svc, "delete_task", ["id": .string(b.id)])
        let list = await svc.listActivity(limit: 10)
        try expectEqual(list.map(\.undo), [.available, .available])
        let newest = list[0], older = list[1]
        let r = await svc.undoActivity(older.id)
        try expect(r.isOk, r.errorMessage ?? "")
        let st1 = await svc.state()
        let titles = st1.tasks.map(\.title)
        try expectEqual(titles, ["Alt"], "die ältere Aufgabe ist wieder da, die neuere bleibt gelöscht")
        let after = await svc.listActivity(limit: 10)
        try expectEqual(after.map(\.undo), [.available, .reverted], "neuester unberührt, älterer zurückgenommen")
        let again = await svc.undoActivity(older.id)
        try expectEqual(again.errorMessage, "Das ist schon zurückgenommen.", "zweimal geht nicht")
        // Die Leiste nimmt weiter den obersten (neuesten) Schritt zurück und sagt der Seite Bescheid.
        _ = await svc.undoLast()
        let done = await svc.listActivity(limit: 10)
        try expectEqual(done.map(\.undo), [.reverted, .reverted])
        let st2 = await svc.state()
        try expectEqual(Set(st2.tasks.map(\.title)), ["Alt", "Neu"])
        _ = newest
      },

      CheckCase("Aktivität: Fenster vorbei heißt „abgelaufen“, ohne Knopf und ohne Rückgängig") {
        let (svc, clock, _) = try TimersUndoSearchChecks.rig()
        let araw = await svc.addTask(title: "Alt", notes: nil, due: nil).value
        let a = try expectNotNil(araw)
        await asModel(svc, "delete_task", ["id": .string(a.id)])
        let entries = await svc.listActivity(limit: 5)
        let entry = try expectNotNil(entries.first)
        try expectEqual(entry.undo, .available)
        clock.advance(seconds: CoreServices.undoWindow + 1)
        let later = await svc.listActivity(limit: 5)
        try expectEqual(later.first?.undo, .expired)
        let r = await svc.undoActivity(entry.id)
        try expect(!r.isOk, "abgelaufen lässt sich nicht zurücknehmen")
        let st3 = await svc.state()
        try expectEqual(st3.tasks.count, 0, "Zustand unverändert")
        let unknown = await svc.undoActivity("gibt-es-nicht")
        try expect(!unknown.isOk)
      },

      CheckCase("Aktivität: fehlgeschlagenes Zurücknehmen lässt den Eintrag stehen") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        // Mod-Ordner im Papierkorb, der nicht mehr da ist: Wiederherstellen schlägt fehl.
        let undoId = svc.pushUndo(.deletedMod(id: "weg", trash: "/nonexistent/lumi-check"), "Mod gelöscht")
        svc.timersUndo.activityLinks[svc.audit(actor: AuditActor.model, tool: "delete_note", confirmed: true, ok: true)] = undoId
        let entries = await svc.listActivity(limit: 5)
        let entry = try expectNotNil(entries.first)
        let r = await svc.undoActivity(entry.id)
        try expect(!r.isOk, "Fehler")
        let still = await svc.listActivity(limit: 5)
        try expectEqual(still.first?.undo, .available, "Eintrag bleibt zurücknehmbar")
      },

      CheckCase("Aktivität: Agentenlauf mit Dateien steht mit Liste und ohne Rückgängig drin") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let run = AgentRun(id: "r1", prompt: "Geheimer Auftrag", directory: "/tmp/x", startedAt: "2026-10-12T07:30",
                           status: .done, changedFiles: ["README.md", "docs/install.md"])
        svc.agentBook.add(run, ScriptedAgentProcess(lines: []))
        let es = await svc.listActivity(limit: 5)
        let e = try expectNotNil(es.first)
        try expectEqual(e.source, .agent)
        try expectEqual(e.undo, .notPossible)
        try expectEqual(e.files, ["README.md", "docs/install.md"])
        try expect(!e.text.contains("Geheim"), "kein Auftragstext")
      },
    ]
  }
}
