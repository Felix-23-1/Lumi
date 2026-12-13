// Prüfungen für `show_item`: Treffer, nicht vorhanden, Pfad-Ausbruch, Titel nur aus Daten, Ereignis nur bei open.
// Grenzen: Dateisystem (Temp-Vault, Symlinks), Spotlight (Attrappe), Speicher und Kalender des Kerns.
import Foundation

final class ShownBox: @unchecked Sendable { var targets: [ShowTarget] = [] }

@MainActor
enum ShowItemChecks {
  static func call(_ svc: CoreServices, _ args: String) async -> JSONValue {
    await svc.showItemTool("show_item", args) ?? .null
  }

  static func listen(_ svc: CoreServices) -> ShownBox {
    let box = ShownBox()
    svc.handlers.append { if case .showItem(let t) = $0 { box.targets.append(t) } }
    return box
  }

  static var cases: [CheckCase] {
    [
      CheckCase("show_item: Aufgabe, Notiz und Termin mit Titel aus den Daten; open sendet das Ereignis, sonst nicht") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let box = listen(svc)
        let taskRes = await svc.addTask(title: "Steuer abgeben", notes: nil, due: nil)
        let task = try expectNotNil(taskRes.value)
        let noteRes = await svc.addNote(title: "Ideen", content: "x")
        let note = try expectNotNil(noteRes.value)
        guard case .ok(let event, _, _) = await svc.addEvent(AddEventRequest(event: NewEvent(
          title: "Zahnarzt", start: "2026-10-20T10:00", end: "2026-10-20T11:00"))) else { throw fail("Termin nicht angelegt") }
        let t = await call(svc, #"{"kind":"task","id":"\#(task.id)","title":"Vom Modell erfunden"}"#)
        try expectEqual(t["ok"]?.boolValue, true)
        try expectEqual(t["target"]?["title"]?.stringValue, "Steuer abgeben", "Titel aus dem Speicher, nicht aus dem Modell")
        try expectEqual(t["target"]?["kind"]?.stringValue, "task")
        let n = await call(svc, #"{"kind":"note","id":"\#(note.id)"}"#)
        try expectEqual(n["target"]?["title"]?.stringValue, "Ideen")
        let e = await call(svc, #"{"kind":"event","id":"\#(event.id)"}"#)
        try expectEqual(e["target"]?["title"]?.stringValue, "Zahnarzt")
        try expect(box.targets.isEmpty, "ohne open kein Ereignis")
        _ = await call(svc, #"{"kind":"note","id":"\#(note.id)","open":false}"#)
        try expect(box.targets.isEmpty, "open=false kein Ereignis")
        _ = await call(svc, #"{"kind":"note","id":"\#(note.id)","open":true}"#)
        try expectEqual(box.targets, [ShowTarget(kind: .note, id: note.id, title: "Ideen")], "open=true sendet showItem")
      },
      CheckCase("show_item: unbekannte Kennung, Art und fehlende Angaben geben klare deutsche Fehler, kein Ereignis") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let box = listen(svc)
        let gone = await call(svc, #"{"kind":"note","id":"gibt-es-nicht","open":true}"#)
        try expectEqual(gone["ok"]?.boolValue, false)
        try expectEqual(gone["error"]?.stringValue, "Die Notiz gibt es nicht mehr.")
        let task = await call(svc, #"{"kind":"task","id":"x","open":true}"#)
        try expectEqual(task["error"]?.stringValue, "Die Aufgabe gibt es nicht mehr.")
        let ev = await call(svc, #"{"kind":"event","id":"x"}"#)
        try expectEqual(ev["error"]?.stringValue, "Den Termin gibt es nicht mehr.")
        let kind = await call(svc, #"{"kind":"unsinn","id":"x"}"#)
        try expectEqual(kind["code"]?.stringValue, "INVALID_ARGS")
        let noId = await call(svc, #"{"kind":"task"}"#)
        try expectEqual(noId["code"]?.stringValue, "INVALID_ARGS")
        let none = await call(svc, #"{"kind":"vaultNote","id":"a.md"}"#)
        try expectEqual(none["ok"]?.boolValue, false, "ohne Vault")
        try expect(box.targets.isEmpty, "bei Fehlern kein Ereignis")
        let other = await svc.showItemTool("andere", "{}")
        try expect(other == nil, "fremder Name bleibt unberührt")
      },
      CheckCase("show_item: Vault-Datei nur innerhalb des Vaults und nur .md, Titel aus der Überschrift, kein Ausbruch") {
        let outside = try AuditVaultChecks.tempVault(["geheim.md": "# Geheim"])
        let (svc, root) = try await VaultMemoryChecks.rig(["Notes/Plan.md": "# Wochenplan\nText", "Notes/ohne.md": "nur Text", "Notes/x.txt": "x"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Notes/link.md", withDestinationPath: outside + "/geheim.md")
        let box = listen(svc)
        let ok = await call(svc, #"{"kind":"vaultNote","id":"Notes/Plan.md","open":true}"#)
        try expectEqual(ok["target"]?["id"]?.stringValue, "Notes/Plan.md")
        try expectEqual(ok["target"]?["title"]?.stringValue, "Wochenplan")
        try expectEqual(box.targets.count, 1)
        let plain = await call(svc, #"{"kind":"vaultNote","id":"Notes/ohne.md"}"#)
        try expectEqual(plain["target"]?["title"]?.stringValue, "ohne", "Dateiname ohne Überschrift")
        for bad in ["../" + URL(fileURLWithPath: outside).lastPathComponent + "/geheim.md", outside + "/geheim.md", "Notes/x.txt",
                    "Notes/link.md", "Notes/fehlt.md", "Notes/../../etc/passwd"] {
          let r = await call(svc, #"{"kind":"vaultNote","id":"\#(bad)","open":true}"#)
          try expectEqual(r["ok"]?.boolValue, false, "abgelehnt: \(bad)")
          try expectEqual(r["error"]?.stringValue, "Die Notiz gibt es nicht mehr.")
        }
        try expectEqual(box.targets.count, 1, "abgelehnte Pfade öffnen nichts")
      },
      CheckCase("show_item: Datei nur nach Suche dieser Sitzung oder im Vault, nie beliebige Pfade") {
        let home = try FilesChecks.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let found = try FilesChecks.put("Angebot.pdf", in: home, modified: "2026-10-14T16:20")
        let other = try FilesChecks.put("Privat/Tagebuch.pdf", in: home, modified: "2026-10-14T16:20")
        var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
        opts.fileSearchHome = home.path
        opts.fileSearchRunner = { _, _ in ProcessOutput(status: 0, stdout: found) }
        let svc = try CoreServices(options: opts)
        let box = listen(svc)
        let before = await call(svc, #"{"kind":"file","id":"\#(found)"}"#)
        try expectEqual(before["ok"]?.boolValue, false, "vor der Suche nicht zeigbar")
        _ = await svc.findFiles("Angebot")
        let after = await call(svc, #"{"kind":"file","id":"\#(found)","open":true}"#)
        try expectEqual(after["target"]?["title"]?.stringValue, "Angebot.pdf", "Titel = Dateiname")
        try expectEqual(box.targets.map(\.id), [found])
        let notFound = await call(svc, #"{"kind":"file","id":"\#(other)","open":true}"#)
        try expectEqual(notFound["ok"]?.boolValue, false, "nicht von der Suche geliefert")
        let dots = await call(svc, #"{"kind":"file","id":"\#(home.path)/Privat/../Privat/Tagebuch.pdf"}"#)
        try expectEqual(dots["ok"]?.boolValue, false, "kein ..")
        let rel = await call(svc, #"{"kind":"file","id":"Angebot.pdf"}"#)
        try expectEqual(rel["ok"]?.boolValue, false, "kein relativer Pfad")
        try FileManager.default.removeItem(atPath: found)
        let removed = await call(svc, #"{"kind":"file","id":"\#(found)"}"#)
        try expectEqual(removed["ok"]?.boolValue, false, "gelöschte Datei")
        try expectEqual(removed["error"]?.stringValue, "Die Datei gibt es nicht mehr oder Lumi darf sie nicht zeigen.")
        try expectEqual(box.targets.count, 1)
      },
      CheckCase("show_item: Vault-Datei als Datei zeigbar, Symlink aus dem Vault heraus nicht") {
        let outside = try AuditVaultChecks.tempVault(["bericht.pdf": "x"])
        let (svc, root) = try await VaultMemoryChecks.rig(["Notes/Bild.png": "x"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Notes/raus.pdf", withDestinationPath: outside + "/bericht.pdf")
        let inside = await call(svc, #"{"kind":"file","id":"\#(root)/Notes/Bild.png"}"#)
        try expectEqual(inside["target"]?["title"]?.stringValue, "Bild.png")
        let escaped = await call(svc, #"{"kind":"file","id":"\#(root)/Notes/raus.pdf"}"#)
        try expectEqual(escaped["ok"]?.boolValue, false, "Symlink-Ausbruch")
      },
      CheckCase("show_item: Telegram-Lauf öffnet nie am Mac, liefert aber das Ziel") {
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        let box = listen(svc)
        let noteRes = await svc.addNote(title: "Ideen", content: "x")
        let note = try expectNotNil(noteRes.value)
        let r = await svc.showItemTool("show_item", #"{"kind":"note","id":"\#(note.id)","open":true}"#, allowOpen: false)
        try expectEqual(r?["ok"]?.boolValue, true)
        try expect(box.targets.isEmpty, "kein Ereignis")
      },
      CheckCase("show_item: Werkzeug wird dem Modell angeboten, Systemprompt hat die Regel, Schritt-Satz vorhanden") {
        let def = CoreServices.showItemToolDef
        try expectEqual(def.name, "show_item")
        let prompt = SystemPrompt.build(clock: ControllableClock("2026-10-12T08:00"), personality: .direkt, customInstructions: "",
                                        overview: .empty)
        try expect(prompt.contains("show_item") && prompt.contains("Sage nie, du könntest etwas nicht anzeigen"), "Regel im Prompt")
        try expect(prompt.contains("open=true nur bei ausdrücklichem"), "open nur bei ausdrücklichem Wunsch")
        try expect(ChatStep.sentence(tool: "show_item") != ChatStep.sentence(tool: "unbekannt_x"), "eigener Schritt-Satz")
      },
    ]
  }
}
