// Prüfungen: Chats „für immer“ löschen (Bauplan O, Paket 3). Grenzen: Datenbank-Datei (Rohbytes), Sicherungs-Ordner, Obsidian-Ordner
// (Temp-Vault, Symlink, „..“), Uhr steuerbar, Modell per HTTP-Attrappe (laufender Turn), Notaus.
import Foundation

@MainActor
enum ChatDeleteChecks {
  typealias C = ConnectionMessagingChecks

  static func ok<T>(_ r: ToolResult<T>) throws -> T {
    guard case .ok(let v) = r else { throw CheckFailure(message: "Fehler: \(r.errorMessage ?? "?")", location: "") }
    return v
  }

  static func code<T>(_ r: ToolResult<T>) -> String? { if case .failure(let c, _) = r { return c }; return nil }

  static func fileBytes(_ path: String) -> Data { (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data() }

  static func add(_ svc: CoreServices, thread: String, _ texts: [String]) throws {
    if thread != "main" { svc.store.chatThreads.create(id: thread, title: "Chat \(thread)") }
    for t in texts {
      try svc.store.messages.add(ChatMessage(role: .user, content: t), thread: thread)
      try svc.store.messages.add(ChatMessage(role: .assistant, content: "Antwort zu \(t)"), thread: thread)
    }
  }

  static func summarize(_ svc: CoreServices, thread: String, _ texts: [String]) async throws {
    try add(svc, thread: thread, texts)
    await svc.archiveConversation((try? svc.store.messages.list(limit: 50, thread: thread)) ?? [], llm: nil, thread: thread)
  }

  static func dayFile(_ root: String) throws -> String { try String(contentsOfFile: root + AssistCoreChecks.day, encoding: .utf8) }

  static var cases: [CheckCase] {
    [
      CheckCase("Chat löschen: Zeilen, Dokumente und Chat-Zeile weg, andere Chats bleiben, Hauptchat → MAIN, Rohbytes der Datei ohne den Text") {
        let dir = try AuditVaultChecks.tempDir()
        let path = dir + "/taby.sqlite"
        let r = try await C.rig(databasePath: path)
        let svc = r.svc
        try add(svc, thread: "main", ["Hauptchat-bleibt"])
        try add(svc, thread: "weg", ["Streng-Geheim-Quokka"])
        try add(svc, thread: "bleibt", ["Anderer-Chat-bleibt"])
        try svc.store.db.run("INSERT INTO chat_documents (id, thread_id, title, kind, content, version, created_at) VALUES ('d1', 'weg', 'T', 'note', 'Dokument-Geheim-Quokka', 1, '2026-10-12T08:00')")
        try svc.store.db.run("INSERT INTO chat_documents (id, thread_id, title, kind, content, version, created_at) VALUES ('d2', 'bleibt', 'T', 'note', 'Dokument-bleibt', 1, '2026-10-12T08:00')")
        _ = await svc.chatSwitch("weg")
        let weg = svc.store.chatThreads.get("weg")?.messageCount
        try expectEqual(weg, 2)
        let secret = Data("Streng-Geheim-Quokka".utf8)
        try expectEqual(try svc.store.db.query("PRAGMA secure_delete").first?.int("secure_delete"), 1, "secure_delete aktiv")
        let main = await svc.chatDelete("main")
        try expectEqual(code(main), "MAIN", "Hauptchat wird nie gelöscht")
        let missing = await svc.chatDelete("gibts-nicht")
        try expectEqual(code(missing), "NOT_FOUND")
        let report = try ok(await svc.chatDelete("weg"))
        try expectEqual(report.messages, 2, "zwei Nachrichten gelöscht")
        try expect(!svc.store.chatThreads.exists("weg"), "Zeile weg")
        try expectEqual(try svc.store.db.query("SELECT COUNT(*) AS n FROM messages WHERE thread_id = 'weg'").first?.int("n"), 0)
        try expectEqual(try svc.store.db.query("SELECT id FROM chat_documents").map { $0.text("id") }, ["d2"], "Dokumente des Chats weg, andere bleiben")
        try expectEqual(svc.store.messages.count(thread: "bleibt"), 2, "anderer Chat unberührt")
        try expectEqual(svc.store.messages.count(thread: "main"), 2, "Hauptchat unberührt")
        try expectEqual(svc.chatRuntime.activeThread, "main", "Ansicht geht zum Hauptchat")
        try expect((fileBytes(path) + fileBytes(path + "-wal")).range(of: secret) == nil, "der Text steht nirgends mehr in Datenbank-Datei oder WAL")
        try expect(fileBytes(path).range(of: Data("Anderer-Chat-bleibt".utf8)) != nil, "gegenprobe: nicht gelöschter Text liegt in der Datei")
      },

      CheckCase("Chat löschen: Rückgängig-Stapel verliert die Zeilen; alles löschen leert Hauptchat ohne Rückgängig und lässt keinen Verlauf-leeren-Eintrag") {
        let r = try await C.rig()
        let svc = r.svc
        try add(svc, thread: "main", ["a", "b"])
        try add(svc, thread: "x", ["c"])
        let idsX = ((try? svc.store.db.query("SELECT id, json, created_at FROM messages WHERE thread_id = 'x'")) ?? [])
          .map { (id: $0.text("id"), json: $0.text("json"), createdAt: $0.text("created_at")) }
        let idsMain = ((try? svc.store.db.query("SELECT id, json, created_at FROM messages WHERE thread_id = 'main'")) ?? [])
          .map { (id: $0.text("id"), json: $0.text("json"), createdAt: $0.text("created_at")) }
        svc.pushUndo(.clearedChat(idsMain), "Verlauf geleert")
        svc.pushUndo(.clearedChat(idsMain + idsX), "Verlauf geleert")
        svc.pushUndo(.createdNote(id: "n"), "Notiz")
        _ = try ok(await svc.chatDelete("x"))
        var rowsLeft: [[String]] = []
        for e in svc.timersUndo.undo { if case .clearedChat(let rows) = e.snapshot { rowsLeft.append(rows.map(\.id)) } }
        try expectEqual(rowsLeft.count, 2, "beide Einträge bleiben, einer ohne die Zeilen des Chats")
        try expect(rowsLeft.allSatisfy { Set($0).isDisjoint(with: idsX.map(\.id)) }, "keine Zeile des gelöschten Chats im Stapel")
        try expect(svc.timersUndo.undo.contains { if case .createdNote = $0.snapshot { return true } else { return false } }, "andere Einträge bleiben")
        _ = try ok(await svc.chatDeleteAll())
        try expect(!svc.timersUndo.undo.contains { if case .clearedChat = $0.snapshot { return true } else { return false } },
                   "alles löschen nimmt jeden „Verlauf geleert“-Eintrag vom Stapel")
        try expectEqual(svc.store.messages.count(thread: "main"), 0, "Hauptchat geleert")
        try expectEqual(svc.store.chatThreads.list().map(\.id), ["main"], "nur der Hauptchat bleibt")
      },

      CheckCase("Chat löschen: App-Sicherungen bleiben Byte für Byte, backupsExpireAt folgt der Uhr und der Aufbewahrung") {
        let dir = try AuditVaultChecks.tempDir()
        let r = try await C.rig(databasePath: dir + "/taby.sqlite")
        let svc = r.svc
        _ = await svc.updateSettings(SettingsPatch(backupRetentionDays: 7), apiKey: nil)
        let backups = dir + "/Backups"
        try FileManager.default.createDirectory(atPath: backups, withIntermediateDirectories: true)
        // Der Chat begann am 9.10. um 10:00: die Sicherung vom 8.10. kennt ihn nicht, die vom 10.10. und 11.10. schon.
        let names = ["taby-2026-10-08-0800.sqlite", "taby-2026-10-10-0800.sqlite", "taby-2026-10-11-0800.sqlite"]
        for n in names { try Data("sicherung \(n)".utf8).write(to: URL(fileURLWithPath: backups + "/" + n)) }
        svc.store.chatThreads.create(id: "t", title: "Alt")
        try svc.store.db.run("INSERT INTO messages (id, json, created_at, thread_id) VALUES ('m1', ?, '2026-10-09T10:00', 't')",
                             [.text(JSONValue.object(["role": "user", "content": "Hallo"]).jsonString())])
        let snapshot = Dictionary(uniqueKeysWithValues: names.map { ($0, fileBytes(backups + "/" + $0)) })
        let report = try ok(await svc.chatDelete("t"))
        for n in names { try expectEqual(fileBytes(backups + "/" + n), snapshot[n], "Sicherung \(n) unverändert") }
        try expectEqual(try FileManager.default.contentsOfDirectory(atPath: backups).sorted(), names, "keine Sicherung gelöscht oder neu")
        try expectEqual(report.backupsExpireAt, "2026-10-18", "letzte Sicherung mit dem Chat (11.10.) + 7 Tage")
        // Ein Chat, der nach der letzten Sicherung entstand, steht in keiner Sicherung.
        try add(svc, thread: "neu", ["jetzt"])
        let aw1 = await svc.chatDelete("neu")
        try expectEqual(try ok(aw1).backupsExpireAt, nil, "keine Sicherung enthält ihn")
        // Ohne Datei-Datenbank gibt es keine Sicherungen.
        let mem = try await C.rig()
        try add(mem.svc, thread: "z", ["x"])
        let aw2 = await mem.svc.chatDelete("z")
        try expectEqual(try ok(aw2).backupsExpireAt, nil)
      },

      CheckCase("Chat löschen: Gesprächs-Abschnitt mit Marke fliegt aus dem Vault, andere Abschnitte Byte-gleich, Index nachgezogen, alte Dateien ohne Marke bleiben") {
        let legacy = "---\ncreated: x\n---\nThemen: Alt\n- Zahnarzt-Legacy"
        let (a, rootA) = try await AssistCoreChecks.vaultRig(["Lumi/Gespräche/2026-10-01.md": legacy, "Notiz.md": "bleibt"])
        let (b, rootB) = try await AssistCoreChecks.vaultRig(["Lumi/Gespräche/2026-10-01.md": legacy, "Notiz.md": "bleibt"])
        // Vergleichslauf B: dieselben Chats ohne den späteren Löschkandidaten.
        try await summarize(b, thread: "eins", ["Zahnarzt-Eins"])
        try await summarize(b, thread: "main", ["Hauptfrage"])
        try await summarize(a, thread: "eins", ["Zahnarzt-Eins"])
        try await summarize(a, thread: "weg", ["Quokka-Reise planen"])
        try await summarize(a, thread: "main", ["Hauptfrage"])
        let full = try dayFile(rootA)
        try expect(full.contains("## Chat weg <!-- lumi-thread:weg -->") && full.contains("Quokka-Reise planen"), "Abschnitt mit Marke: \(full)")
        try expect(full.contains("## Chat eins <!-- lumi-thread:eins -->") && full.contains("## Hauptchat <!-- lumi-thread:main -->"), "ein Abschnitt je Chat")
        await a.syncVaultIndex(force: true)
        let aw3 = await a.vaultIndexSearch("Quokka", limit: 5, automatic: false)
        try expect(!aw3.isEmpty, "vorher im Index")
        let report = try ok(await a.chatDelete("weg"))
        try expectEqual(report.vaultSections, 1)
        let after = try dayFile(rootA)
        try expect(!after.contains("Quokka") && !after.contains("lumi-thread:weg"), "Abschnitt weg")
        try expectEqual(after, try dayFile(rootB), "alles andere Byte für Byte wie ohne den Chat")
        let aw4 = await a.vaultIndexSearch("Quokka", limit: 5, automatic: false)
        try expect(aw4.isEmpty, "Index nachgezogen")
        let aw5 = await a.vaultIndexSearch("Zahnarzt-Eins", limit: 5, automatic: false)
        try expect(!aw5.isEmpty, "andere Abschnitte bleiben im Index")
        try expectEqual(try String(contentsOfFile: rootA + "/Lumi/Gespräche/2026-10-01.md", encoding: .utf8), legacy, "alte Datei ohne Marke bleibt")
        try expectEqual(try String(contentsOfFile: rootA + "/Notiz.md", encoding: .utf8), "bleibt", "außerhalb unberührt")
        let aw6 = await a.unmarkedConversationFiles()
        try expectEqual(aw6, 1, "alte Datei wird gemeldet")
        try expectEqual(report.unmarkedSummaryFiles, 1, "Bericht nennt die Dateien ohne Marke")
        // Hat ein Tag nur diesen Chat, verschwindet die leere Datei ganz.
        let (c, rootC) = try await AssistCoreChecks.vaultRig()
        try await summarize(c, thread: "allein", ["Nur-ich"])
        _ = try ok(await c.chatDelete("allein"))
        try expect(!FileManager.default.fileExists(atPath: rootC + AssistCoreChecks.day), "leere Datei entfernt")
        // Alles löschen entfernt jeden markierten Abschnitt und leert den Hauptchat.
        let r2 = try ok(await a.chatDeleteAll())
        try expectEqual(r2.vaultSections, 2, "eins und main")
        try expect(!FileManager.default.fileExists(atPath: rootA + AssistCoreChecks.day), "keine markierten Abschnitte übrig")
        try expectEqual(a.store.messages.count(thread: "main"), 0)
      },

      CheckCase("Chat löschen: Obsidian-Ordner als Symlink oder mit „..“ wird abgelehnt, nichts außerhalb ändert sich, der Chat ist trotzdem gelöscht") {
        let (svc, root) = try await AssistCoreChecks.vaultRig()
        let outside = try AuditVaultChecks.tempVault(["x.md": "---\ncreated: a\n---\n## Fremd <!-- lumi-thread:weg -->\nbleibt"])
        try FileManager.default.createDirectory(atPath: root + "/Lumi", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Gespräche", withDestinationPath: outside)
        try add(svc, thread: "weg", ["Hallo"])
        let before = try String(contentsOfFile: outside + "/x.md", encoding: .utf8)
        let bad = try ok(await svc.chatDelete("weg"))
        try expect(bad.vaultProblem != nil, "Symlink-Ordner abgelehnt, als vaultProblem gemeldet")
        try expectEqual(try String(contentsOfFile: outside + "/x.md", encoding: .utf8), before, "Datei hinter dem Symlink unberührt")
        try expect(!svc.store.chatThreads.exists("weg"), "Datenbank trotzdem bereinigt")
        _ = await svc.updateSettings(SettingsPatch(vaultWriteFolder: "../draussen"), apiKey: nil)
        try add(svc, thread: "weg2", ["Hallo"])
        let dotdot = try ok(await svc.chatDelete("weg2"))
        try expect(dotdot.vaultProblem != nil, "„..“ abgelehnt, als vaultProblem gemeldet")
      },

      CheckCase("Chat löschen: Notaus – Zeilen gehen weg, der Vault-Schritt meldet LOCKED und schreibt nichts") {
        let (svc, root) = try await AssistCoreChecks.vaultRig()
        try await summarize(svc, thread: "weg", ["Quokka-Notaus"])
        let before = try dayFile(root)
        _ = await svc.emergencyStop()
        let r = try ok(await svc.chatDelete("weg"))
        try expect(r.vaultProblem?.contains("Notaus") == true, "Notaus als vaultProblem gemeldet")
        try expect(!svc.store.chatThreads.exists("weg") && svc.store.messages.count(thread: "weg") == 0, "Löschen reduziert auch bei Notaus")
        try expectEqual(try dayFile(root), before, "im Vault wurde nichts geschrieben")
        svc.releaseEmergencyStop()
      },

      CheckCase("Chat löschen: laufender und wartender Turn werden abgebrochen, nichts schreibt nach dem Löschen zurück") {
        let gate = ChatThreadChecks.Gate()
        let r = try await C.rig(model: [gate.reply("A")])
        let svc = r.svc
        await svc.chatNewThread()
        let a = svc.chatRuntime.activeThread
        let turnA = ChatThreadChecks.send(svc, "erste Frage")
        try await ChatThreadChecks.waitFor("A läuft") { svc.chatRuntime.runningThread == a }
        await svc.chatNewThread()
        let b = svc.chatRuntime.activeThread
        let turnB = ChatThreadChecks.send(svc, "zweite Frage")
        try await ChatThreadChecks.waitFor("B wartet") { svc.chatRuntime.waiters.count == 1 }
        let rb = try ok(await svc.chatDelete(b))   // wartender Turn: B existiert noch nicht als Zeile → nur Ansicht
        _ = rb
        try expect(svc.chatRuntime.waiters.isEmpty, "wartender Turn aus der Schlange")
        if case .success = await turnB.result { throw CheckFailure(message: "B darf nie antworten", location: "") }
        let report = try ok(await svc.chatDelete(a))
        try expect(report.cancelledTurn, "laufender Turn abgebrochen")
        try expect(!svc.chatInFlight, "Platz frei")
        gate.open()
        _ = await turnA.result
        try await Task.sleep(nanoseconds: 100_000_000)
        try expect(!svc.store.chatThreads.exists(a), "Chat bleibt weg")
        try expectEqual(try svc.store.db.query("SELECT COUNT(*) AS n FROM messages WHERE thread_id = ?", [.text(a)]).first?.int("n"), 0, "keine späte Nachricht")
        try expectEqual(svc.chatRuntime.activeThread, "main")
      },
    ]
  }
}
