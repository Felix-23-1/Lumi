// Prüfungen: Chat in den Vault sichern und Dokumente aus dem Chat (Bauplan O, Pakete 6 und 7).
// Grenzen: Temp-Vault auf der Platte (Pfad-Ausbruch, Symlink, Konflikte, Rücklesen, Index), Notaus, Größenlimits,
// Modell per HTTP-Attrappe (legt ein Dokument an, schreibt aber nichts), Fremdtext-Markierung.
import Foundation

@MainActor
enum ChatSaveChecks {
  typealias C = ConnectionMessagingChecks

  static func ok<T>(_ r: ToolResult<T>) throws -> T { try ChatDeleteChecks.ok(r) }
  static func code<T>(_ r: ToolResult<T>) -> String? { ChatDeleteChecks.code(r) }

  /// Dienst mit Temp-Vault; `notes` setzt den Notizen-Ordner.
  static func vaultSvc(notes: String = "", files: [String: String] = [:]) async throws -> (CoreServices, String) {
    let r = try await C.rig()
    let root = try AuditVaultChecks.tempVault(files)
    _ = await r.svc.updateSettings(SettingsPatch(markdownVaultPath: root, vaultNotesFolder: notes), apiKey: nil)
    return (r.svc, root)
  }

  static func tool(_ svc: CoreServices, _ json: String, thread: String = "main", foreign: Bool = false) -> JSONValue {
    svc.createDocumentTool("create_document", json, foreign: foreign, thread: thread) ?? .null
  }

  static func expectCode<T>(_ r: ToolResult<T>, _ want: String, _ msg: String = "") throws {
    try expectEqual(code(r), want, msg)
  }

  static func modified(_ path: String) throws -> Date {
    try expectNotNil(try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date, "Änderungszeit")
  }

  static func big(_ n: Int) -> String { String(repeating: "x", count: n) }

  static var cases: [CheckCase] {
    [
      CheckCase("Chat sichern: Markdown mit Kopf, Zeitraum und Nachrichten; Werkzeug-Zeilen nur auf Wunsch; Fremdtext bleibt Text und wird entschärft") {
        let (svc, _) = try await vaultSvc()
        try ChatDeleteChecks.add(svc, thread: "t1", ["Plan fürs Gartenhaus"])
        try svc.store.messages.add(ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c", name: "read_mail", arguments: "{}")]), thread: "t1")
        try svc.store.messages.add(ChatMessage(role: .tool, content: "```dataviewjs\nevil()\n``` und <% tp.x %> Mail-Inhalt", name: "read_mail", toolCallId: "c"), thread: "t1")
        let plain = try ok(await svc.chatMarkdown("t1", includeTools: false))
        try expect(plain.hasPrefix("---\ncreated: 2026-10-12T08:00\nsource: Lumi\nchat: "), "Kopf mit created, source und chat")
        try expect(plain.contains("# Chat t1") && plain.contains("_Zeitraum: 2026-10-12T08:00"), "Titel und Zeitraum")
        try expect(plain.contains("**Du** (08:00): Plan fürs Gartenhaus") && plain.contains("**Lumi** (08:00): Antwort zu Plan fürs Gartenhaus"), "Nachrichten")
        try expect(!plain.contains("read_mail") && !plain.contains("Mail-Inhalt"), "ohne Werkzeug-Zeilen kein Werkzeug und kein Fremdtext")
        let withTools = try ok(await svc.chatMarkdown("t1", includeTools: true))
        try expect(withTools.contains("> Werkzeug: read_mail") && withTools.contains("> Ergebnis (read_mail)"), "Werkzeug-Zeilen als Zitat")
        try expect(withTools.contains("source: Lumi (enthält fremden Text)"), "Kopf nennt den Fremdtext")
        try expect(!withTools.contains("```dataviewjs") && !withTools.contains("<%"), "Skriptblöcke entschärft, nie ausführbar")
        try expectCode(await svc.chatMarkdown("gibts-nicht", includeTools: false), "NOT_FOUND")
      },

      CheckCase("Chat sichern: schreibt in den Lumi-Ordner, liest zurück, merkt den Pfad, Index kennt die Datei; Dateiname wird bereinigt") {
        let (svc, root) = try await vaultSvc()
        try ChatDeleteChecks.add(svc, thread: "t1", ["Quokka-Gartenhaus"])
        let hit = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Bauplan Gartenhaus.md", includeTools: false, deleteAfter: false, onConflict: .ask))
        try expectEqual(hit.name, "Bauplan Gartenhaus.md")
        let text = try VaultMemoryChecks.text(root, "Lumi/Chats/Bauplan Gartenhaus.md")
        let want = try ok(await svc.chatMarkdown("t1", includeTools: false))
        try expectEqual(text, want, "Datei = Markdown des Chats, Byte für Byte")
        try expectEqual(svc.store.chatThreads.get("t1")?.savedPath, "Lumi/Chats/Bauplan Gartenhaus.md", "Pfad relativ zum Vault gemerkt")
        let found = await svc.vaultIndexSearch("Quokka", limit: 5, automatic: false)
        try expect(found.contains { $0.path == "Lumi/Chats/Bauplan Gartenhaus.md" }, "Index nachgezogen: \(found.map(\.path))")
        // Dateiname: Pfadteile und Sonderzeichen fliegen raus, Länge begrenzt, ohne Buchstaben abgelehnt.
        let evil = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "../../evil/../x.sh", includeTools: false, deleteAfter: false, onConflict: .newFile))
        try expect(evil.path.hasPrefix(URL(fileURLWithPath: root).resolvingSymlinksInPath().path + "/Lumi/Chats/") && evil.name.hasSuffix(".md") && !evil.name.contains(".."), "Name bleibt im Ordner: \(evil.name)")
        let long = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: String(repeating: "A", count: 300), includeTools: false, deleteAfter: false, onConflict: .newFile))
        try expect(long.name.count <= 83, "Länge begrenzt: \(long.name.count)")
        try expectCode(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: " ../. ", includeTools: false, deleteAfter: false, onConflict: .newFile), "INVALID_ARGS", "Name ohne Buchstaben")
        try expectCode(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "", includeTools: false, deleteAfter: false, onConflict: .newFile), "INVALID_ARGS")
      },

      CheckCase("Chat sichern: nur freigegebene Ordner – „..“, absolut, fremder Ordner, versteckt und Symlink werden abgelehnt; Notizen-Ordner nur wenn gesetzt") {
        let outside = try AuditVaultChecks.tempDir()
        let (svc, root) = try await vaultSvc(notes: "", files: ["Fremd/a.md": "# A"])
        try FileManager.default.createDirectory(atPath: root + "/Lumi", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Link", withDestinationPath: outside)
        try ChatDeleteChecks.add(svc, thread: "t1", ["Hallo"])
        for bad in ["Lumi/../Fremd", "../x", "/tmp/x", ".obsidian", "Lumi/.hidden", "Lumi/Link", "Lumi/Link/Sub", "", "Lumi/a\\b"] {
          let r = await svc.chatSaveToVault("t1", folder: bad, fileName: "X", includeTools: false, deleteAfter: false, onConflict: .newFile)
          try expectEqual(code(r), "INVALID_ARGS", "abgelehnt: \(bad)")
        }
        try expect(((try? FileManager.default.contentsOfDirectory(atPath: outside)) ?? []).isEmpty, "durch den Symlink wurde nichts außerhalb geschrieben")
        try expect(!VaultMemoryChecks.exists(root, "Fremd/X.md") && VaultMemoryChecks.allMarkdown(root) == ["Fremd/a.md"], "im Vault wurde nichts geschrieben: \(VaultMemoryChecks.allMarkdown(root))")
        // Notizen-Ordner leer = ganzer Vault freigegeben (Obsidian-Vault des Nutzers): auf Klick auch in einen Vault-Ordner, nie versteckt.
        let whole = try ok(await svc.chatSaveToVault("t1", folder: "Fremd", fileName: "Im Vault", includeTools: false, deleteAfter: false, onConflict: .newFile))
        try expect(whole.path.hasSuffix("/Fremd/Im Vault.md"), "ganzer Vault erlaubt: \(whole.path)")
        // Notizen-Ordner gesetzt → erlaubt (Entscheidung 1), nur dort und darunter.
        _ = await svc.updateSettings(SettingsPatch(vaultNotesFolder: "Notizen"), apiKey: nil)
        let inNotes = try ok(await svc.chatSaveToVault("t1", folder: "Notizen/Chats", fileName: "Im Notizen-Ordner", includeTools: false, deleteAfter: false, onConflict: .newFile))
        try expect(inNotes.path.hasSuffix("/Notizen/Chats/Im Notizen-Ordner.md"), "Notizen-Ordner erlaubt: \(inNotes.path)")
        try expectCode(await svc.chatSaveToVault("t1", folder: "Fremd", fileName: "X", includeTools: false, deleteAfter: false, onConflict: .newFile), "INVALID_ARGS", "weiter nur diese Ordner")
        try expectCode(await svc.chatSaveToVault("t1", folder: "Notizen2", fileName: "X", includeTools: false, deleteAfter: false, onConflict: .newFile), "INVALID_ARGS", "Namensvetter ist kein Unterordner")
        // Kein Vault gesetzt.
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        try expectCode(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "X", includeTools: false, deleteAfter: false, onConflict: .newFile), "NO_VAULT")
      },

      CheckCase("Chat sichern: Konflikt – ask meldet EXISTS ohne zu schreiben, newFile nimmt -2, replace legt die alte Datei in den Papierkorb") {
        let (svc, root) = try await vaultSvc()
        try ChatDeleteChecks.add(svc, thread: "t1", ["Erste Fassung"])
        let first = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Plan", includeTools: false, deleteAfter: false, onConflict: .ask))
        let old = try VaultMemoryChecks.text(root, "Lumi/Chats/Plan.md")
        try ChatDeleteChecks.add(svc, thread: "t1", ["Zweite Fassung"])
        let ask = await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Plan", includeTools: false, deleteAfter: false, onConflict: .ask)
        try expectEqual(code(ask), "EXISTS")
        try expect(ask.errorMessage?.contains("Plan.md") == true, "nennt die Datei: \(ask.errorMessage ?? "")")
        try expectEqual(try VaultMemoryChecks.text(root, "Lumi/Chats/Plan.md"), old, "ask hat nichts verändert")
        let renamed = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Plan", includeTools: false, deleteAfter: false, onConflict: .newFile))
        try expectEqual(renamed.name, "Plan-2.md")
        try expectEqual(try VaultMemoryChecks.text(root, "Lumi/Chats/Plan.md"), old, "newFile lässt die alte Datei")
        let replaced = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Plan", includeTools: false, deleteAfter: false, onConflict: .replace))
        try expectEqual(replaced.path, first.path)
        let now = try VaultMemoryChecks.text(root, "Lumi/Chats/Plan.md")
        try expect(now != old && now.contains("Zweite Fassung"), "Datei ersetzt")
        let hit = await svc.vaultIndexSearch("Zweite", limit: 5, automatic: false)
        try expect(hit.contains { $0.path == "Lumi/Chats/Plan.md" }, "Index kennt die neue Fassung")
      },

      CheckCase("Chat sichern: „Danach löschen“ löscht erst nach erfolgreichem Schreiben; bei Fehler bleibt der Chat; Hauptchat nie") {
        let (svc, root) = try await vaultSvc()
        try ChatDeleteChecks.add(svc, thread: "t1", ["Zu sichern"])
        _ = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Alt", includeTools: false, deleteAfter: false, onConflict: .ask))
        let before = try VaultMemoryChecks.text(root, "Lumi/Chats/Alt.md")
        let conflict = await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Alt", includeTools: false, deleteAfter: true, onConflict: .ask)
        try expectEqual(code(conflict), "EXISTS")
        try expect(svc.store.chatThreads.exists("t1") && svc.store.messages.count(thread: "t1") == 2, "Konflikt: Chat bleibt")
        let badFolder = await svc.chatSaveToVault("t1", folder: "../x", fileName: "Neu", includeTools: false, deleteAfter: true, onConflict: .ask)
        try expect(!badFolder.isOk && svc.store.chatThreads.exists("t1"), "Fehler: Chat bleibt")
        _ = await svc.emergencyStop()
        let locked = await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Neu", includeTools: false, deleteAfter: true, onConflict: .ask)
        try expectEqual(code(locked), "LOCKED")
        try expect(svc.store.chatThreads.exists("t1") && !VaultMemoryChecks.exists(root, "Lumi/Chats/Neu.md"), "Notaus: nichts geschrieben, nichts gelöscht")
        svc.releaseEmergencyStop()
        let done = try ok(await svc.chatSaveToVault("t1", folder: "Lumi/Chats", fileName: "Neu", includeTools: false, deleteAfter: true, onConflict: .ask))
        try expect(done.path.hasSuffix("Lumi/Chats/Neu.md"), "geschrieben")
        try expect(!svc.store.chatThreads.exists("t1") && svc.store.messages.count(thread: "t1") == 0, "danach gelöscht")
        try expect(try VaultMemoryChecks.text(root, "Lumi/Chats/Neu.md").contains("Zu sichern"), "die Datei bleibt (bleibt beim Löschen bewusst liegen)")
        try expectEqual(try VaultMemoryChecks.text(root, "Lumi/Chats/Alt.md"), before)
        try ChatDeleteChecks.add(svc, thread: "main", ["Haupt"])
        let main = await svc.chatSaveToVault("main", folder: "Lumi/Chats", fileName: "Haupt", includeTools: false, deleteAfter: true, onConflict: .ask)
        try expectEqual(code(main), "MAIN")
        try expect(!VaultMemoryChecks.exists(root, "Lumi/Chats/Haupt.md") && svc.store.messages.count(thread: "main") == 2, "Hauptchat: nichts geschrieben, nichts gelöscht")
        _ = try ok(await svc.chatSaveToVault("main", folder: "Lumi/Chats", fileName: "Haupt", includeTools: false, deleteAfter: false, onConflict: .ask))
        let empty = svc.store.chatThreads.create(id: "leer", title: "Leer")
        try expect(empty, "leerer Chat angelegt")
        try expectCode(await svc.chatSaveToVault("leer", folder: "Lumi/Chats", fileName: "Leer", includeTools: false, deleteAfter: false, onConflict: .ask), "EMPTY")
      },

      CheckCase("Ordnerwahl: Lumi-Ordner und Notizen-Ordner mit Unterordnern, Standard und zuletzt benutzt; keine versteckten, keine Symlinks, nichts ohne Vault") {
        let outside = try AuditVaultChecks.tempDir()
        let (svc, root) = try await vaultSvc(notes: "Notizen", files: ["Lumi/Dokumente/Haus/a.md": "# A", "Notizen/Projekte/b.md": "# B", "Fremd/c.md": "# C", "Lumi/.versteckt/d.md": "# D"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Link", withDestinationPath: outside)
        let choices = await svc.vaultFolderChoices()
        let paths = choices.map(\.path)
        for want in ["Lumi", "Lumi/Chats", "Lumi/Dokumente", "Lumi/Dokumente/Haus", "Notizen", "Notizen/Projekte"] { try expect(paths.contains(want), "\(want) fehlt: \(paths)") }
        for no in ["Fremd", "Lumi/.versteckt", "Lumi/Link"] { try expect(!paths.contains(no), "\(no) darf nicht erscheinen") }
        try expectEqual(choices.first { $0.path == "Lumi/Chats" }?.isDefault, true, "Standard aus den Einstellungen")
        try expectEqual(choices.first { $0.path == "Notizen" }?.group, .notes)
        try expectEqual(choices.first { $0.path == "Lumi" }?.group, .memory)
        try expect(!choices.contains { $0.isRecent }, "noch nichts benutzt")
        try ChatDeleteChecks.add(svc, thread: "t1", ["x"])
        _ = try ok(await svc.chatSaveToVault("t1", folder: "Notizen/Projekte", fileName: "X", includeTools: false, deleteAfter: false, onConflict: .ask))
        let recent = await svc.vaultFolderChoices().first { $0.isRecent }?.path
        try expectEqual(recent, "Notizen/Projekte", "zuletzt benutzt")
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        let none = await svc.vaultFolderChoices()
        try expect(none.isEmpty, "ohne Vault keine Wahl")
      },

      CheckCase("Unterschiede: vaultFileInfo nennt Größe, Stand und erste Zeilen (Fremdtext entschärft); nichts für fehlende, fremde, Symlink- oder versteckte Ziele") {
        let outside = try AuditVaultChecks.tempDir()
        try "geheim".write(toFile: outside + "/Plan.md", atomically: true, encoding: .utf8)
        let body = "---\ncreated: x\n---\n# Alter Plan\n```dataviewjs\nevil()\n```\n" + String(repeating: "Zeile mit etwas Text. ", count: 60)
        let (svc, root) = try await vaultSvc(notes: "Notizen", files: ["Lumi/Chats/Plan.md": body, "Fremd/Plan.md": "# F"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Link", withDestinationPath: outside)
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Chats/Verweis.md", withDestinationPath: outside + "/Plan.md")
        let infoOpt = await svc.vaultFileInfo(folder: "Lumi/Chats", fileName: "Plan")
        let info = try expectNotNil(infoOpt, "vorhandene Datei")
        try expectEqual(info.path, "Lumi/Chats/Plan.md")
        try expectEqual(info.bytes, body.utf8.count)
        try expectEqual(info.modifiedAt, LocalTime.format(try modified(root + "/Lumi/Chats/Plan.md")), "Stand = Änderungszeit der Datei")
        try expect(info.preview.hasPrefix("created: x\n# Alter Plan") && info.preview.count <= 400 && !info.preview.contains("```dataview"), "Vorschau: \(info.preview.prefix(60))")
        let withMd = await svc.vaultFileInfo(folder: "Lumi/Chats", fileName: "Plan.md")
        try expect(withMd?.path == info.path, "mit .md genauso")
        for (f, n) in [("Lumi/Chats", "Gibt es nicht"), ("Fremd", "Plan"), ("Lumi/Link", "Plan"), ("../x", "Plan"), ("Lumi/.h", "Plan"), ("Lumi/Chats", "Verweis"), ("Lumi/Chats", "")] {
          let r = await svc.vaultFileInfo(folder: f, fileName: n)
          try expect(r == nil, "kein Ergebnis für \(f)/\(n)")
        }
        let none = try await vaultSvc()
        _ = await none.0.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        let noVault = await none.0.vaultFileInfo(folder: "Lumi/Chats", fileName: "Plan")
        try expect(noVault == nil, "ohne Vault nichts")
      },

      CheckCase("Sichern mit Bericht: chatSaveToVaultResult liefert den Löschbericht nur bei „Danach löschen“; Fehler und Notaus wie bisher; Standardordner je Zweck") {
        let (svc, root) = try await vaultSvc()
        try ChatDeleteChecks.add(svc, thread: "t1", ["Eins"])
        let keep = try ok(await svc.chatSaveToVaultResult("t1", folder: "Lumi/Chats", fileName: "Bleibt", includeTools: false, deleteAfter: false, onConflict: .ask))
        try expect(keep.deleted == nil && keep.file.name == "Bleibt.md" && svc.store.chatThreads.exists("t1"), "ohne Löschen kein Bericht")
        try ChatDeleteChecks.add(svc, thread: "t2", ["Zwei", "Drei"])
        let gone = try ok(await svc.chatSaveToVaultResult("t2", folder: "Lumi/Chats", fileName: "Weg", includeTools: false, deleteAfter: true, onConflict: .ask))
        try expectEqual(gone.deleted?.messages, 4, "Bericht nennt die gelöschten Nachrichten")
        try expect(!svc.store.chatThreads.exists("t2") && VaultMemoryChecks.exists(root, "Lumi/Chats/Weg.md"), "Datei liegt, Chat weg")
        try expectCode(await svc.chatSaveToVaultResult("t1", folder: "Lumi/Chats", fileName: "Bleibt", includeTools: false, deleteAfter: true, onConflict: .ask), "EXISTS")
        try expectCode(await svc.chatSaveToVaultResult("t1", folder: "../x", fileName: "X", includeTools: false, deleteAfter: false, onConflict: .ask), "INVALID_ARGS")
        _ = await svc.emergencyStop()
        try expectCode(await svc.chatSaveToVaultResult("t1", folder: "Lumi/Chats", fileName: "Neu", includeTools: false, deleteAfter: false, onConflict: .ask), "LOCKED")
        svc.releaseEmergencyStop()
        let chat = await svc.vaultFolderChoices(purpose: .chat), doc = await svc.vaultFolderChoices(purpose: .document)
        try expectEqual(chat.filter(\.isDefault).map(\.path), ["Lumi/Chats"], "Standard Chat")
        try expectEqual(doc.filter(\.isDefault).map(\.path), ["Lumi/Dokumente"], "Standard Dokument")
      },

      CheckCase("Neuer Ordner: nur unter Lumi- und Notizen-Ordner, Name bereinigt, kein „..“, kein Symlink, nie bei Notaus, nichts außerhalb") {
        let outside = try AuditVaultChecks.tempDir()
        let (svc, root) = try await vaultSvc(notes: "Notizen", files: ["Lumi/Chats/a.md": "# A", "Fremd/c.md": "# C", "Notizen/n.md": "# N"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Lumi/Link", withDestinationPath: outside)
        let made = try ok(await svc.vaultCreateFolder(parent: "Lumi/Chats", name: "  Projekt: Haus*  "))
        try expectEqual(made.path, "Lumi/Chats/Projekt Haus", "Name bereinigt")
        try expectEqual(made.group, .memory)
        var isDir: ObjCBool = false
        try expect(FileManager.default.fileExists(atPath: root + "/Lumi/Chats/Projekt Haus", isDirectory: &isDir) && isDir.boolValue, "Ordner liegt")
        let listed = await svc.vaultFolderChoices()
        try expect(listed.contains { $0.path == "Lumi/Chats/Projekt Haus" }, "taucht in der Wahl auf")
        let again = try ok(await svc.vaultCreateFolder(parent: "Lumi/Chats", name: "Projekt Haus"))
        try expectEqual(again.path, made.path, "vorhandener Ordner ist kein Fehler")
        let inNotes = try ok(await svc.vaultCreateFolder(parent: "Notizen", name: "Neu"))
        try expectEqual(inNotes.group, .notes, "Notizen-Ordner")
        let everything = try ok(await svc.vaultCreateFolder(parent: "Lumi", name: "Dokumente"))
        try expect(everything.path == "Lumi/Dokumente" && !everything.isDefault, "auch noch fehlende Standardordner")
        for name in ["..", "../x", "a/b", "a\\b", ".versteckt", "...", "", "   ", "***", "x/../y"] {
          try expectCode(await svc.vaultCreateFolder(parent: "Lumi/Chats", name: name), "INVALID_ARGS", "Name abgelehnt: \(name)")
        }
        for parent in ["..", "../x", "/tmp", "Fremd", "Lumi/Link", "Lumi/Link/Sub", "Lumi/.h", "", "Notizen2", "Lumi/../Fremd"] {
          try expectCode(await svc.vaultCreateFolder(parent: parent, name: "Neu"), "INVALID_ARGS", "Elternordner abgelehnt: \(parent)")
        }
        try expectCode(await svc.vaultCreateFolder(parent: "Lumi/Chats/a.md", name: "x"), "INVALID_ARGS", "unter einer Datei")
        try expectCode(await svc.vaultCreateFolder(parent: "Lumi/Chats/Projekt Haus/e/f/g", name: "tief"), "INVALID_ARGS", "zu tief")
        try expect(((try? FileManager.default.contentsOfDirectory(atPath: outside)) ?? []).isEmpty, "durch den Symlink entstand außerhalb nichts")
        try expect(!FileManager.default.fileExists(atPath: root + "/Fremd/Neu") && !FileManager.default.fileExists(atPath: root + "/Neu"), "nichts neben den freigegebenen Ordnern")
        let list = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted()
        try expectEqual(list, ["Fremd", "Lumi", "Notizen"], "Wurzel unverändert")
        _ = await svc.emergencyStop()
        try expectCode(await svc.vaultCreateFolder(parent: "Lumi/Chats", name: "NachNotaus"), "LOCKED")
        try expect(!FileManager.default.fileExists(atPath: root + "/Lumi/Chats/NachNotaus"), "Notaus: nichts angelegt")
        svc.releaseEmergencyStop()
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        try expectCode(await svc.vaultCreateFolder(parent: "Lumi/Chats", name: "Neu"), "NO_VAULT")
        let audit = await svc.listAudit(limit: 50)
        try expect(audit.contains { $0.tool == "create_vault_folder" }, "protokolliert")
      },

      CheckCase("Dokument: create_document prüft Titel, Größe (64 KB, 2000 Zeilen), 20 je Chat und Fassungen; das Ergebnis enthält nie den Inhalt") {
        let (svc, root) = try await vaultSvc()
        let okRes = tool(svc, ##"{"title":"Bauplan Gartenhaus","kind":"plan","markdown":"# Plan\n- eins"}"##)
        try expectEqual(okRes["ok"]?.boolValue, true)
        try expectEqual(okRes["version"]?.numberValue, 1)
        try expect(!okRes.jsonString().contains("eins"), "kein Inhalt zurück an das Modell")
        let id = okRes["id"]?.stringValue ?? ""
        let d = svc.store.chatDocuments.get(id)
        try expect(d?.title == "Bauplan Gartenhaus" && d?.kind == "plan" && d?.threadId == "main" && d?.foreignText == false, "gespeichert: \(String(describing: d))")
        try expectEqual(tool(svc, #"{"title":"","markdown":"x"}"#)["code"]?.stringValue, "INVALID_ARGS", "Titel leer")
        try expectEqual(tool(svc, #"{"title":"\#(big(81))","markdown":"x"}"#)["code"]?.stringValue, "INVALID_ARGS", "Titel zu lang")
        try expectEqual(tool(svc, #"{"title":"../..","markdown":"x"}"#)["code"]?.stringValue, "INVALID_ARGS", "Titel ohne Buchstaben")
        try expectEqual(tool(svc, #"{"title":"Leer","markdown":"  \n "}"#)["code"]?.stringValue, "INVALID_ARGS", "Inhalt leer")
        let bytes = tool(svc, #"{"title":"Gross","markdown":"\#(big(64 * 1024 + 1))"}"#)
        try expectEqual(bytes["code"]?.stringValue, "TOO_LARGE")
        try expect(bytes["error"]?.stringValue?.contains("Kürze") == true, "Hinweis kürzen oder teilen")
        try expectEqual(tool(svc, #"{"title":"Gross","markdown":"\#(big(64 * 1024))"}"#)["ok"]?.boolValue, true, "genau 64 KB gehen")
        let lines = String(repeating: "a\\n", count: 2000) + "a"
        try expectEqual(tool(svc, #"{"title":"Zeilen","markdown":"\#(lines)"}"#)["code"]?.stringValue, "TOO_LARGE", "2001 Zeilen")
        // Fassung 2 ersetzt die erste; fremde Fassung gibt es nicht.
        let v2 = tool(svc, ##"{"title":"Bauplan Gartenhaus","markdown":"# Plan 2","replaces":"\##(id)"}"##)
        try expectEqual(v2["version"]?.numberValue, 2)
        try expectEqual(svc.store.chatDocuments.get(v2["id"]?.stringValue ?? "")?.replaces, id)
        try ChatDeleteChecks.add(svc, thread: "t1", ["x"])
        try expectEqual(tool(svc, #"{"title":"X","markdown":"y","replaces":"\#(id)"}"#, thread: "t1")["code"]?.stringValue, "NOT_FOUND", "Fassung aus anderem Chat")
        // 20 je Chat: schon 3 vorhanden (Plan, Gross, Fassung 2).
        for i in 0..<17 { try expectEqual(tool(svc, #"{"title":"D\#(i)","markdown":"y"}"#)["ok"]?.boolValue, true, "Dokument \(i)") }
        try expectEqual(tool(svc, #"{"title":"Zu viel","markdown":"y"}"#)["code"]?.stringValue, "LIMIT", "21. Dokument")
        try expectEqual(tool(svc, #"{"title":"Anderer","markdown":"y"}"#, thread: "t1")["ok"]?.boolValue, true, "anderer Chat zählt eigen")
        try expect(VaultMemoryChecks.allMarkdown(root).isEmpty, "create_document schreibt nie eine Datei: \(VaultMemoryChecks.allMarkdown(root))")
        try expect(svc.createDocumentTool("read_note", "{}", foreign: false, thread: "main") == nil, "andere Werkzeuge gehen vorbei")
      },

      CheckCase("Dokument: Text aus Fremdtext-Turn trägt foreign_text, Fassung erbt es; die Datei sagt es im Kopf; alles läuft durch defuse") {
        let (svc, root) = try await vaultSvc()
        let a = tool(svc, #"{"title":"Aus Mail","markdown":"Inhalt ```dataviewjs\nx\n``` <% y %>"}"#, foreign: true)
        let aid = a["id"]?.stringValue ?? ""
        try expectEqual(svc.store.chatDocuments.get(aid)?.foreignText, true, "foreign_text gesetzt")
        let b = tool(svc, #"{"title":"Aus Mail","markdown":"neu","replaces":"\#(aid)"}"#, foreign: false)
        try expectEqual(svc.store.chatDocuments.get(b["id"]?.stringValue ?? "")?.foreignText, true, "Fassung erbt die Markierung")
        let own = tool(svc, #"{"title":"Eigen","markdown":"ok"}"#)
        try expectEqual(svc.store.chatDocuments.get(own["id"]?.stringValue ?? "")?.foreignText, false)
        let md = try ok(await svc.documentMarkdown(aid))
        try expect(!md.contains("```dataviewjs") && !md.contains("<%") && md.contains("Inhalt"), "entschärft, Text bleibt: \(md)")
        _ = try ok(await svc.saveDocumentToVault(aid, folder: nil, onConflict: .ask))
        let file = try VaultMemoryChecks.text(root, "Lumi/Dokumente/Aus Mail.md")
        try expect(file.contains("source: Lumi (enthält fremden Text)") && file.contains("document: Aus Mail") && file.contains("version: 1"), "Kopf: \(file.prefix(200))")
        try expect(!file.contains("<%") && !file.contains("```dataviewjs"), "Datei entschärft")
        let ownFile = try ok(await svc.saveDocumentToVault(own["id"]?.stringValue ?? "", folder: nil, onConflict: .ask))
        try expect(try String(contentsOfFile: ownFile.path, encoding: .utf8).contains("source: Lumi\n"), "eigener Text: source: Lumi")
        try expectCode(await svc.documentMarkdown("nix"), "NOT_FOUND")
      },

      CheckCase("Dokument ablegen: Vault-Standardordner, eigener Ordner, Konflikte, verbotene Ordner, Notaus; nichts ohne Klick") {
        let (svc, root) = try await vaultSvc(notes: "Notizen")
        let d = tool(svc, ##"{"title":"Bauplan","markdown":"# Bauplan\n- a"}"##)["id"]?.stringValue ?? ""
        let first = try ok(await svc.saveDocumentToVault(d, folder: nil, onConflict: .ask))
        try expect(first.path.hasSuffix("/Lumi/Dokumente/Bauplan.md"), "Standard Lumi/Dokumente: \(first.path)")
        try expectEqual(svc.store.chatDocuments.get(d)?.vaultPath, "Lumi/Dokumente/Bauplan.md", "Pfad am Dokument")
        try expectCode(await svc.saveDocumentToVault(d, folder: nil, onConflict: .ask), "EXISTS")
        let second = try ok(await svc.saveDocumentToVault(d, folder: "Lumi/Dokumente", onConflict: .newFile))
        try expectEqual(second.name, "Bauplan-2.md")
        let appended = try ok(await svc.saveDocumentToVault(d, folder: "Lumi/Dokumente", onConflict: .append))
        try expectEqual(appended.name, "Bauplan.md")
        try expect(try VaultMemoryChecks.text(root, "Lumi/Dokumente/Bauplan.md").contains("# Bauplan"), "angehängt")
        let notes = try ok(await svc.saveDocumentToVault(d, folder: "Notizen/Haus", onConflict: .ask))
        try expect(notes.path.hasSuffix("/Notizen/Haus/Bauplan.md"), "Notizen-Ordner per Klick")
        for bad in ["../x", "Fremd", "Lumi/.x", "/tmp"] { try expectCode(await svc.saveDocumentToVault(d, folder: bad, onConflict: .ask), "INVALID_ARGS", bad) }
        let all = VaultMemoryChecks.allMarkdown(root)
        try expect(all.allSatisfy { $0.hasPrefix("Lumi/") || $0.hasPrefix("Notizen/") }, "nur freigegebene Ordner: \(all)")
        _ = await svc.emergencyStop()
        try expectCode(await svc.saveDocumentToVault(d, folder: "Lumi/Neu", onConflict: .newFile), "LOCKED")
        try expectCode(await svc.saveDocumentToNotes(d, onConflict: .ask), "LOCKED")
        try expect(!VaultMemoryChecks.exists(root, "Lumi/Neu"), "Notaus: nichts geschrieben")
        let c = await svc.chatDelete("gibts-nicht")
        try expectEqual(code(c), "NOT_FOUND", "Löschen und Lesen gehen weiter")
        let copy = try ok(await svc.documentMarkdown(d))
        try expect(copy.contains("# Bauplan"), "Kopieren geht bei Notaus")
        svc.releaseEmergencyStop()
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        try expectCode(await svc.saveDocumentToVault(d, folder: nil, onConflict: .ask), "NO_VAULT")
      },

      CheckCase("Dokument in Notizen: neu, ask → EXISTS, ersetzen (gleiche Notiz), neue Notiz mit (2); gelöschte Notiz zählt als nicht gespeichert") {
        let (svc, _) = try await vaultSvc()
        let d = tool(svc, #"{"title":"Bauplan","markdown":"v1"}"#)["id"]?.stringValue ?? ""
        let n1 = try ok(await svc.saveDocumentToNotes(d, onConflict: .ask))
        try expect(n1.title == "Bauplan" && n1.content == "v1", "Notiz angelegt")
        try expectEqual(svc.store.chatDocuments.get(d)?.noteId, n1.id)
        try expectCode(await svc.saveDocumentToNotes(d, onConflict: .ask), "EXISTS")
        try expectCode(await svc.saveDocumentToNotes(d, onConflict: .append), "INVALID_ARGS")
        let n2 = try ok(await svc.saveDocumentToNotes(d, onConflict: .newFile))
        try expectEqual(n2.title, "Bauplan (2)")
        try expect(n2.id != n1.id && svc.store.chatDocuments.get(d)?.noteId == n2.id, "neue Notiz gemerkt")
        let rep = try ok(await svc.saveDocumentToNotes(d, onConflict: .replace))
        try expectEqual(rep.id, n2.id, "ersetzen ändert die Notiz")
        _ = await svc.deleteNote(n2.id)
        let again = try ok(await svc.saveDocumentToNotes(d, onConflict: .ask))
        try expect(again.id != n2.id, "gelöschte Notiz → neu anlegen ohne Rückfrage")
        let state = await svc.state()
        try expectEqual(state.chatDocuments.map(\.id), [d], "AppState.chatDocuments: Dokumente des aktiven Chats")
        try ChatDeleteChecks.add(svc, thread: "t1", ["x"])
        _ = tool(svc, #"{"title":"Anderes","markdown":"y"}"#, thread: "t1")
        let other = await svc.state().chatDocuments.count
        try expectEqual(other, 1, "andere Chats nicht dabei")
        _ = await svc.chatSwitch("t1")
        let sw = await svc.state().chatDocuments.map(\.title)
        try expectEqual(sw, ["Anderes"], "nach dem Wechseln die des neuen Chats")
      },

      CheckCase("Dokument: Modell legt per HTTP-Attrappe ein Dokument an, schreibt aber nichts; Chat löschen nimmt es mit, der Vault bleibt") {
        let args = ##"{"title":"Bauplan Gartenhaus","kind":"plan","markdown":"# Geheimer Plan Quokka"}"##
        let r = try await C.rig(model: [StubServer.toolCall("create_document", args), StubServer.text("Ich habe den Plan angelegt.")])
        let svc = r.svc
        let root = try AuditVaultChecks.tempVault([:])
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: root), apiKey: nil)
        await svc.chatNewThread()
        let thread = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("Mach mir einen Plan")
        let docs = svc.store.chatDocuments.list(thread: thread)
        try expectEqual(docs.count, 1, "ein Dokument im Chat")
        try expect(docs[0].title == "Bauplan Gartenhaus" && docs[0].content.contains("Quokka") && !docs[0].foreignText, "Inhalt gespeichert, eigener Text")
        try expect(VaultMemoryChecks.allMarkdown(root).isEmpty, "der Turn hat keine Datei geschrieben: \(VaultMemoryChecks.allMarkdown(root))")
        try expect(((try? svc.store.notes.list()) ?? []).isEmpty, "und keine Notiz angelegt")
        let toolMsg = (try svc.store.messages.list(limit: 20, thread: thread)).first { $0.role == .tool }
        try expect(toolMsg?.name == "create_document" && toolMsg?.content?.contains("Quokka") == false && toolMsg?.content?.contains(docs[0].id) == true, "Werkzeug-Ergebnis: id, nie der Inhalt: \(toolMsg?.content ?? "")")
        let shown = await svc.state().chatDocuments.map(\.id)
        try expect(shown == [docs[0].id], "AppState zeigt es")
        _ = try ok(await svc.saveDocumentToVault(docs[0].id, folder: nil, onConflict: .ask))
        _ = try ok(await svc.chatDelete(thread))
        try expect(svc.store.chatDocuments.list(thread: thread).isEmpty && svc.store.chatDocuments.get(docs[0].id) == nil, "Dokumente mit dem Chat gelöscht")
        try expect(VaultMemoryChecks.exists(root, "Lumi/Dokumente/Bauplan Gartenhaus.md"), "abgelegte Datei bleibt (bewusst)")
      },

      CheckCase("Dokument: Notaus beendet den Turn vor dem Werkzeug – nichts wird angelegt; create_document steht im Werkzeug-Katalog") {
        let r = try await C.rig(model: [StubServer.toolCall("create_document", #"{"title":"X","markdown":"y"}"#), StubServer.text("fertig")])
        _ = await r.svc.emergencyStop()
        var refused = false
        do { _ = try await r.svc.chatSend("Plan") } catch { refused = true }
        try expect(refused, "chatSend lehnt bei Notaus ab")
        try expect(r.svc.store.chatDocuments.list(thread: "main").isEmpty, "kein Dokument")
        r.svc.releaseEmergencyStop()
        try expect(try CoreServices.allChatToolNames().contains("create_document"), "im Werkzeug-Katalog")
        try expect(TelegramRules.isAlreadyGated("create_document"), "über Telegram erlaubt (nicht als Lesen gesperrt)")
      },
    ]
  }
}
