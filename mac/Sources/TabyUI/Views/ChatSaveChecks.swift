// Prüfungen und Snapshots zu „In den Vault sichern“ und Dokumenten aus dem Chat (Bauplan O, Pakete 6 und 7):
// Logik, Zustand der Oberfläche an der Kern-Grenze (Stub-Kern) und alle Zustände des Mockups (Abschnitte 7 bis 10 und 12) als Bilder.
import SwiftUI
import TabyCore

private final class SaveFixedClock: TabyCore.Clock {
  let iso: String
  init(_ iso: String) { self.iso = iso }
  func now() -> Date { LocalTime.parse(iso) ?? Date(timeIntervalSince1970: 0) }
}

enum ChatSaveUIChecks {
  static let now = ChatHistoryChecks.now
  static let vault = "/Users/test/Vault"

  static func settings(_ patch: (inout TabySettings) -> Void = { _ in }) -> TabySettings {
    var s = TabySettings.defaults
    s.markdownVaultPath = vault
    patch(&s)
    return s
  }

  static let gartenContent: String = {
    var l = ["# Bauplan Gartenhaus (3 × 4 m)", "## Fundament", "- Punktfundament, 9 Pfeiler, frostfrei 80 cm", "## Material",
             "- KVH 9 × 9, Rhombusleisten Lärche, Dachpappe …"]
    l += (0..<33).map { "- Schritt \($0 + 1)" }
    return l.joined(separator: "\n")
  }()

  static func doc(_ id: String = "d1", version: Int = 1, foreign: Bool = false, noteId: String? = nil, vaultPath: String? = nil) -> ChatDocument {
    ChatDocument(id: id, threadId: "garten", title: "Bauplan Gartenhaus", kind: "plan", content: gartenContent, version: version,
                 foreignText: foreign, noteId: noteId, vaultPath: vaultPath, createdAt: "2026-12-16T14:52")
  }

  /// Die Nachrichten des Gartenhaus-Chats mit der Werkzeugzeile zu `create_document`.
  static func log(_ docId: String = "d1", version: Int = 1) -> [ChatMessage] {
    [ChatMessage(role: .user, content: "Mach mir einen Bauplan fürs Gartenhaus: 3 × 4 m, Fundament, Material, Reihenfolge."),
     ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c\(docId)", name: "create_document", arguments: "{}")]),
     ChatMessage(role: .tool, content: #"{"ok":true,"id":"\#(docId)","version":\#(version),"chars":2100}"#, name: "create_document", toolCallId: "c\(docId)"),
     ChatMessage(role: .assistant, content: "Hier ist der Plan. Ich habe ihn als Dokument angelegt, damit du ihn ablegen kannst.")]
  }

  @MainActor static func appModel(_ st: AppState, _ svc: StubServices) -> AppModel { AppModel(services: svc, preloaded: st) }

  static func state(_ s: TabySettings, docs: [ChatDocument] = []) -> AppState {
    var st = AppState()
    st.settings = s
    st.chatThreads = ChatHistoryChecks.threads()
    st.activeChatThreadId = "garten"
    st.chatDocuments = docs
    return st
  }

  static func hit(_ rel: String) -> FileHit { FileHit(path: rel, name: (rel as NSString).lastPathComponent, modifiedAt: now, kind: "Obsidian-Notiz") }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Chat sichern: Standardordner aus den Einstellungen, eigener Lumi-Ordner, unsichere Eingaben fallen auf den Standard zurück") {
        try expectEqual(ChatSaveLogic.chatFolder(settings()), "Lumi/Chats")
        try expectEqual(ChatSaveLogic.documentFolder(settings()), "Lumi/Dokumente")
        let own = settings { $0.vaultWriteFolder = "Assistent"; $0.chatSaveFolder = "Verläufe/2026"; $0.documentFolder = "Texte" }
        try expectEqual(ChatSaveLogic.chatFolder(own), "Assistent/Verläufe/2026")
        try expectEqual(ChatSaveLogic.documentFolder(own), "Assistent/Texte")
        let bad = settings { $0.chatSaveFolder = "../draußen"; $0.documentFolder = "/abs" }
        try expectEqual(ChatSaveLogic.chatFolder(bad), "Lumi/Chats")
        try expectEqual(ChatSaveLogic.documentFolder(bad), "Lumi/Dokumente")
        try expectEqual(ChatSaveLogic.defaultFileName("Bauplan: Gartenhaus / 3×4?"), "Bauplan Gartenhaus 34")
        try expectEqual(ChatSaveLogic.defaultFileName("???"), "Chat")
        try expectEqual(ChatSaveLogic.withMd("Plan"), "Plan.md")
        try expectEqual(ChatSaveLogic.withMd("Plan.MD"), "Plan.MD")
        try expectEqual(ChatSaveLogic.nextName("Plan.md"), "Plan-2.md")
        try expectEqual(ChatSaveLogic.absolute(vault: "/V/", relative: "Lumi/Chats/A.md"), "/V/Lumi/Chats/A.md")
        try expectEqual(ChatSaveLogic.shortFolder("Lumi/Dokumente/Haus/Sehr/Tief", limit: 20), "Lumi/…/Tief")
      },
      CheckCase("Chat sichern: Zustände – kein Vault und Notaus dimmen, Notaus gewinnt; Menü nennt den Grund") {
        try expectEqual(ChatSaveLogic.state(vaultPath: vault, locked: false), .ready)
        try expectEqual(ChatSaveLogic.state(vaultPath: "  ", locked: false), .noVault)
        try expectEqual(ChatSaveLogic.state(vaultPath: vault, locked: true), .halted)
        try expectEqual(ChatSaveLogic.state(vaultPath: "", locked: true), .halted)
        let g = ChatHistoryChecks.threads()[1], m = ChatHistoryChecks.threads()[0]
        try expectEqual(ChatMenuPalette.items(for: m).map(\.title), ["In den Vault sichern …", "Als Datei sichern …", "Als Markdown kopieren", "Verlauf leeren"])
        try expectEqual(ChatMenuPalette.items(for: g).map(\.title),
                        ["Umbenennen", "In den Vault sichern …", "Als Datei sichern …", "Als Markdown kopieren", "Löschen …"])
        try expectEqual(ChatMenuPalette.items(for: g, saveState: .noVault).first { $0.kind == .saveVault }?.note, "kein Vault")
        try expectEqual(ChatMenuPalette.items(for: g, saveState: .halted).first { $0.kind == .saveVault }?.dimmed, true)
        try expectEqual(ChatMenuPalette.items(for: g, saveState: .halted).first { $0.kind == .saveFile }?.dimmed, false, "Als Datei bleibt (der Nutzer wählt)")
      },
      CheckCase("Chat sichern: Konfliktfrage – sicherer Weg vorn, Ersetzen nennt den Papierkorb, Anhängen nur bei Dateien") {
        let f = ChatSaveLogic.conflictChoices(note: false, fileName: "Plan.md", allowAppend: true)
        try expectEqual(f.map(\.mode), [.newFile, .replace, .append])
        try expectEqual(f[0].detail, "Plan-2.md")
        try expect(f[1].detail.contains("Papierkorb"))
        try expectEqual(ChatSaveLogic.conflictChoices(note: false, fileName: "Plan.md", allowAppend: false).map(\.mode), [.newFile, .replace])
        try expectEqual(ChatSaveLogic.conflictChoices(note: true, fileName: "Plan", allowAppend: true).map(\.mode), [.newFile, .replace], "Notizen: nie anhängen")
        try expectEqual(ChatSaveLogic.conflictTitle(name: "Plan.md", folder: "Lumi/Dokumente", note: false), "„Plan.md“ gibt es schon in Lumi/Dokumente")
        try expectEqual(ChatSaveLogic.conflictTitle(name: "Plan", folder: nil, note: true), "Die Notiz „Plan“ gibt es schon")
      },
      CheckCase("Dokument-Karte: Vorschau mit Rest, Größe, Fassung, Knöpfe; „In Notizen“ nie doppelt; Ergebnis des Werkzeugs nur bei Erfolg") {
        let p = ChatSaveLogic.documentPreview(ChatSaveUIChecks.gartenContent)
        try expectEqual(p.lines.count, 6)
        try expectEqual(p.rest, 32, "38 Zeilen, 6 gezeigt")
        try expectEqual(ChatSaveLogic.documentCaption(doc()), "Dokument · Markdown")
        try expectEqual(ChatSaveLogic.documentCaption(doc(version: 2)), "Dokument · Markdown · Fassung 2")
        try expectEqual(ChatSaveLogic.sizeText("abc"), "3 Bytes")
        try expectEqual(ChatSaveLogic.sizeText(String(repeating: "a", count: 2150)), "2,1 KB")
        try expect(ChatSaveLogic.buttons(noteSaved: false, vaultSaved: false).notes)
        try expect(!ChatSaveLogic.buttons(noteSaved: true, vaultSaved: false).notes, "In Notizen kommt nicht doppelt")
        try expect(ChatSaveLogic.buttons(noteSaved: true, vaultSaved: true).vault, "im Vault darf man noch einmal ablegen (Rückfrage schützt)")
        let ok = ChatMessage(role: .tool, content: #"{"ok":true,"id":"d9","version":1,"chars":5}"#, name: "create_document", toolCallId: "c")
        try expectEqual(ChatSaveLogic.createdDocumentId(ok), "d9")
        let fail = ChatMessage(role: .tool, content: #"{"ok":false,"code":"TOO_LARGE","error":"zu groß"}"#, name: "create_document", toolCallId: "c")
        try expectEqual(ChatSaveLogic.createdDocumentId(fail), nil)
        try expectEqual(ChatSaveLogic.createdDocumentId(ChatMessage(role: .tool, content: #"{"ok":true,"id":"x"}"#, name: "add_note", toolCallId: "c")), nil)
        let shown = ChatLogic.display(log(), rows: true).first { $0.document != nil }
        try expectEqual(shown?.document, "d1", "der Chat zeigt an dieser Stelle die Karte")
        try expect(ChatLogic.display([ChatMessage(role: .tool, content: fail.content, name: "create_document", toolCallId: "c")], rows: true).allSatisfy { $0.document == nil },
                   "Fehler: keine Karte")
      },
      CheckCase("Einstellungen: Hinweis zum Notizen-Ordner sagt ehrlich, wann Lumi dort schreibt") {
        try expect(ChatSaveLogic.notesFolderDetail("").contains("nur auf deinen Klick") && ChatSaveLogic.notesFolderDetail("").hasPrefix("Ganzer Vault"))
        let set = ChatSaveLogic.notesFolderDetail("Notizen")
        try expect(set.hasPrefix("Notizen") && set.contains("nur auf deinen Klick") && set.contains("nie von allein"))
        try expect(ChatSaveLogic.writeNote.contains("nie von selbst"))
      },

      CheckCase("Q4 Wortlaut: Pfad kürzt den Ordner, nie den Dateinamen; Standardordner relativ zum Lumi-Ordner; Unterschiede nennen Größe und Stand") {
        let long = "Lumi/Dokumente/Projekte/Haus/Bauplan Gartenhaus Fassung 2.md"
        let shown = ChatSaveLogic.displayPath(long, limit: 44)
        try expect(shown.count <= 44 && shown.hasSuffix("/Bauplan Gartenhaus Fassung 2.md") && shown.hasPrefix("Lumi/"), "Dateiname bleibt: \(shown)")
        try expectEqual(ChatSaveLogic.displayPath("Lumi/Chats/Plan.md"), "Lumi/Chats/Plan.md", "kurz bleibt kurz")
        let huge = ChatSaveLogic.displayPath("Lumi/Chats/" + String(repeating: "A", count: 80) + ".md", limit: 30)
        try expect(huge.count <= 30 && huge.hasSuffix(".md") && huge.contains("…"), "sehr langer Name: Endung bleibt: \(huge)")
        try expectEqual(ChatSaveLogic.vaultSavedLine("Lumi/Dokumente/Plan.md"), "Im Vault abgelegt · Lumi/Dokumente/Plan.md")
        try expect(ChatSaveLogic.vaultSavedLine(long).hasSuffix("Fassung 2.md"), "Zeile unter der Karte endet mit dem Dateinamen")
        try expectEqual(ChatSaveLogic.relativeToLumi("Lumi/Chats/Haus", lumi: "Lumi"), "Chats/Haus")
        try expectEqual(ChatSaveLogic.relativeToLumi("Lumi", lumi: "Lumi"), nil, "der Lumi-Ordner selbst ist kein Standardordner")
        try expectEqual(ChatSaveLogic.relativeToLumi("Notizen/X", lumi: "Lumi"), nil, "nur unterhalb des Lumi-Ordners")
        try expectEqual(ChatSaveLogic.relativeToLumi("Lumi2/X", lumi: "Lumi"), nil, "Namensvetter")
        let info = ExistingFileInfo(path: "Lumi/Dokumente/Plan.md", bytes: 2150, modifiedAt: "2026-12-16T14:53", preview: "---\n# Alt\nZeile")
        try expectEqual(ChatSaveLogic.conflictDetail(existing: info, newBytes: 2650, fallback: "x", now: now),
                        "Zuletzt geändert heute, 14:53 · 2,1 KB. Die neue Fassung hat 2,6 KB.", "Wortlaut wie im Mockup")
        try expectEqual(ChatSaveLogic.conflictDetail(existing: nil, newBytes: 5, fallback: "Kern-Meldung", now: now), "Kern-Meldung")
        try expectEqual(ChatSaveLogic.sizeDelta(old: 2150, new: 2650), "+500 Bytes")
        try expectEqual(ChatSaveLogic.sizeDelta(old: 1000, new: 3100), "+2,1 KB")
        try expectEqual(ChatSaveLogic.sizeDelta(old: 100, new: 40), "−60 Bytes")
        try expectEqual(ChatSaveLogic.sizeDelta(old: 100, new: 100), nil)
        try expectEqual(ChatSaveLogic.differenceLines(existing: info), ["# Alt", "Zeile"], "Trennlinie des Kopfes fällt weg")
        try expectEqual(ChatSaveLogic.differenceLines(["", "a", "b", "c", "d", "e"]).count, 4, "höchstens vier Zeilen")
      },
      CheckCase("Q4 Rückgängig an der Dateigrenze: neue Datei geht in den Papierkorb; geänderte, fehlende und Verknüpfungen bleiben unberührt") {
        let fm = FileManager.default
        let root = NSTemporaryDirectory() + "undo-\(UUID().uuidString)"
        let outside = NSTemporaryDirectory() + "undo-out-\(UUID().uuidString)"
        try fm.createDirectory(atPath: root + "/Lumi/Chats", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root); try? fm.removeItem(atPath: outside) }
        let f = root + "/Lumi/Chats/Plan.md"
        try "# Plan\n".write(toFile: f, atomically: true, encoding: .utf8)
        let stamp = try expectNotNil(ChatSaveLogic.undoStamp(path: f), "Stempel der frisch geschriebenen Datei")
        // Geändert seit dem Sichern: bleibt liegen.
        try "# Plan\nvom Nutzer ergänzt\n".write(toFile: f, atomically: true, encoding: .utf8)
        try expectEqual(ChatSaveLogic.undoSave(stamp, vault: root), .changed)
        try expect(fm.fileExists(atPath: f), "geänderte Datei bleibt")
        // Unverändert: Papierkorb, nicht gelöscht.
        let again = try expectNotNil(ChatSaveLogic.undoStamp(path: f), "neuer Stempel")
        try expectEqual(ChatSaveLogic.undoSave(again, vault: root), .trashed)
        try expect(!fm.fileExists(atPath: f), "Datei weg aus dem Vault")
        try expectEqual(ChatSaveLogic.undoSave(again, vault: root), .missing, "zweites Mal: gibt es nicht mehr")
        // Ausbruch: Datei außerhalb des Vaults und Verknüpfung auf eine Datei außerhalb.
        let foreign = outside + "/Fremd.md"
        try "fremd".write(toFile: foreign, atomically: true, encoding: .utf8)
        let fs = try expectNotNil(ChatSaveLogic.undoStamp(path: foreign), "Stempel")
        try expectEqual(ChatSaveLogic.undoSave(fs, vault: root), .outside)
        try fm.createSymbolicLink(atPath: root + "/Lumi/Chats/Link.md", withDestinationPath: foreign)
        try expect(ChatSaveLogic.undoStamp(path: root + "/Lumi/Chats/Link.md") == nil, "Verknüpfung bekommt keinen Stempel")
        let forged = ChatSaveLogic.UndoStamp(path: root + "/Lumi/Chats/Link.md", bytes: 5, modified: fs.modified)
        try expect(ChatSaveLogic.undoSave(forged, vault: root) != .trashed && fm.fileExists(atPath: foreign), "Ziel der Verknüpfung bleibt")
        try expectEqual(ChatSaveLogic.undoSave(fs, vault: ""), .outside, "ohne Vault nichts")
        try expect(ChatSaveLogic.undoText(.changed).contains("geändert"), "ehrlicher Satz")
      },
      CheckCase("Q4 Stop-Leiste und „kein Modell“: Leiste nennt den gestoppten Chat; Hilfesatz sagt, was ohne Modell geht") {
        var t = ChatHistoryChecks.threads()
        try expectEqual(StopLogic.stoppedChatNote(t), nil, "kein Chat gestoppt: keine Zeile")
        t[1].activity = .stopped
        let one = try expectNotNil(StopLogic.stoppedChatNote(t), "ein Chat")
        try expect(one.contains("„\(ChatHistoryLogic.shortTitle(t[1].title, limit: 32))“") && one.contains("Lesen, Suchen und Löschen gehen weiter"), one)
        t[0].activity = .stopped
        try expect(StopLogic.stoppedChatNote(t)?.hasPrefix("In den Chats") == true, "mehrere")
        try expect(ChatLogic.noModelHelp.contains("Aufgaben, Notizen und Termine") && ChatLogic.noModelHelp.contains("sichern und löschen"))
      },

      // MARK: Zustand an der Kern-Grenze (Stub)
      CheckCase("Q4 Konflikt: „Unterschiede“ holt die vorhandene Datei vom Kern (Fremdtext), nennt neue Größe und erste Zeilen; Dokument genauso") {
        let svc = StubServices()
        svc.saveResults = [.failure(code: "EXISTS", error: "„Plan.md“ gibt es schon.")]
        svc.fileInfo = ExistingFileInfo(path: "Lumi/Chats/Plan.md", bytes: 2150, modifiedAt: "2026-12-16T14:53", preview: "# Alter Plan\nErste Zeile")
        let model = appModel(state(settings()), svc)
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        ui.fileName = "Plan"
        await ui.save(model: model, chat: ChatController())
        try expectEqual(svc.fileInfoCalls.last?.folder, "Lumi/Chats")
        try expectEqual(svc.fileInfoCalls.last?.fileName, "Plan")
        let c = try expectNotNil(ui.conflict, "Konflikt")
        try expectEqual(c.existing?.bytes, 2150)
        try expectEqual(c.newBytes, svc.markdownText.utf8.count, "neue Größe = Markdown des Chats")
        try expect(c.newLines.contains("# Bauplan Gartenhaus"), "erste Zeilen der neuen Fassung: \(c.newLines)")
        try expect(!c.showDiff, "Unterschiede erst auf Klick")
        // Ohne Angaben des Kerns bleibt es bei dessen Meldung (kein Absturz, keine Erfindung).
        let svc2 = StubServices()
        svc2.saveResults = [.failure(code: "EXISTS", error: "„Plan.md“ gibt es schon.")]
        let model2 = appModel(state(settings()), svc2)
        let ui2 = ChatSaveUI()
        ui2.open(ChatHistoryChecks.threads()[1], model: model2)
        await ui2.save(model: model2, chat: ChatController())
        try expect(ui2.conflict?.existing == nil && ui2.conflict?.detail == "„Plan.md“ gibt es schon.", "Rückfall auf die Kern-Meldung")
        // Dokument: Ordner = Standard aus den Einstellungen.
        let svc3 = StubServices()
        svc3.docVaultResults = [.failure(code: "EXISTS", error: "x")]
        svc3.fileInfo = svc.fileInfo
        let model3 = appModel(state(settings(), docs: [doc()]), svc3)
        let ui3 = ChatSaveUI()
        await ui3.saveDocumentToVault("d1", folder: nil, mode: .ask, model: model3)
        try expectEqual(svc3.fileInfoCalls.last?.folder, "Lumi/Dokumente")
        try expectEqual(ui3.conflict?.newBytes, ChatSaveUIChecks.gartenContent.utf8.count)
      },
      CheckCase("Q4 Neuer Ordner: legt unter dem gewählten Ordner an und wählt ihn; Fehler des Kerns bleiben sichtbar; Einstellungen zeigen nur den Lumi-Ordner") {
        let svc = StubServices()
        svc.folderChoices = folderChoices
        svc.createFolderResults = [.failure(code: "INVALID_ARGS", error: "Der Ordnername braucht Buchstaben."),
                                   .ok(VaultFolderChoice(path: "Lumi/Dokumente/Garten", group: .memory))]
        let model = appModel(state(settings(), docs: [doc()]), svc)
        let ui = ChatSaveUI()
        await ui.chooseFolder(.document("d1"), current: "Lumi/Dokumente", model: model)
        ui.openNewFolder()
        ui.newFolderName = "../x"
        await ui.createFolder(model: model)
        try expectEqual(svc.createFolderCalls.last?.parent, "Lumi/Dokumente")
        try expectEqual(svc.createFolderCalls.last?.name, "../x", "der Kern entscheidet über den Namen")
        try expectEqual(ui.folderError, "Der Ordnername braucht Buchstaben.")
        try expect(ui.newFolderOpen && ui.picked == "Lumi/Dokumente", "bei Fehler bleibt alles, wie es war")
        ui.newFolderName = "Garten"
        await ui.createFolder(model: model)
        try expect(!ui.newFolderOpen && ui.folderError == nil, "Feld zu")
        try expectEqual(ui.picked, "Lumi/Dokumente/Garten", "neuer Ordner ist gewählt")
        try expect(ui.choices.contains { $0.path == "Lumi/Dokumente/Garten" }, "und in der Liste")
        ui.newFolderName = "   "
        ui.openNewFolder()
        ui.newFolderName = "  "
        let calls = svc.createFolderCalls.count
        await ui.createFolder(model: model)
        try expectEqual(svc.createFolderCalls.count, calls, "leerer Name geht nie an den Kern")
        // Einstellungen: nur Ordner unter dem Lumi-Ordner, nicht der Lumi-Ordner selbst, keine Notizen-Ordner.
        await ui.chooseFolder(.settingChat, current: "Lumi/Chats", model: model)
        try expect(ui.choices.allSatisfy { $0.group == .memory && $0.path.hasPrefix("Lumi/") }, "nur Lumi: \(ui.choices.map(\.path))")
        try expect(ui.choosing?.isSetting == true && !ui.choices.contains { $0.path == "Lumi" })
        try expectEqual(ui.picked, "Lumi/Chats")
        await ui.applyFolder(model: model)
        try expect(svc.docVaultCalls.isEmpty, "Einstellungen legen nichts ab")
      },
      CheckCase("Q4 Sichern und löschen: Löschbericht kommt im Dialog, der Toast sagt „Rückgängig geht nicht mehr“; Sichern allein bietet Rückgängig an") {
        let dir = NSTemporaryDirectory() + "q4-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir + "/Lumi/Chats", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try "# Plan\n".write(toFile: dir + "/Lumi/Chats/Plan.md", atomically: true, encoding: .utf8)
        let svc = StubServices()
        svc.saveResults = [.ok(hit("Lumi/Chats/Plan.md")), .ok(hit("Lumi/Chats/Plan.md")), .ok(hit("Lumi/Chats/Plan.md"))]
        svc.saveDeleted = ChatDeleteReport(messages: 4, vaultSections: 1, backupsExpireAt: "2026-12-23", cancelledTurn: false)
        // „model.refresh()“ lädt den Zustand der Attrappe neu (ohne Vault); darum je Speichern ein frisches Modell.
        @MainActor func fresh() -> AppModel { appModel(state(settings { $0.markdownVaultPath = dir }), svc) }
        var model = fresh()
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        ui.deleteAfter = true
        await ui.save(model: model, chat: ChatController())
        try expectEqual(ui.toast?.text, ChatSaveLogic.deletedNoUndo)
        try expect(ui.toast?.undo == nil)
        let r = try expectNotNil(ui.deleteResult, "Bericht")
        try expect(r.title.contains("gesichert und gelöscht") && r.lines.contains { $0.contains("läuft am 23.12. ab") }, "\(r)")
        // Ohne Löschen: Rückgängig, nur beim Anlegen einer neuen Datei.
        ui.deleteResult = nil
        model = fresh()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        await ui.save(model: model, chat: ChatController(), mode: .newFile)
        try expectEqual(ui.toast?.text, "In den Vault gesichert")
        try expect(ui.toast?.undo != nil && ui.deleteResult == nil, "neue Datei: Rückgängig da, kein Bericht")
        model = fresh()
        ui.undoSave(model: model)
        try expectEqual(ui.toast?.text, "Datei in den Papierkorb gelegt")
        try expect(!FileManager.default.fileExists(atPath: dir + "/Lumi/Chats/Plan.md"), "Datei liegt im Papierkorb, nicht mehr im Vault")
        try "# Plan\n".write(toFile: dir + "/Lumi/Chats/Plan.md", atomically: true, encoding: .utf8)
        model = fresh()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        await ui.save(model: model, chat: ChatController(), mode: .replace)
        try expect(ui.toast?.undo == nil, "Ersetzen: kein Rückgängig (die alte Datei liegt schon im Papierkorb)")
      },
      CheckCase("Chat sichern: Dialog öffnet mit Standardwerten und Vorschau; Werkzeug-Zeilen schalten die Vorschau um") {
        let svc = StubServices()
        let model = appModel(state(settings()), svc)
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        try expectEqual(ui.folder, "Lumi/Chats")
        try expectEqual(ui.fileName, "Bauplan Gartenhaus")
        try expect(!ui.includeTools && !ui.deleteAfter, "Standard: ohne Werkzeug-Zeilen, Chat bleibt")
        await ui.refreshPreview(model: model)
        try expect(ui.preview.lines.contains("# Bauplan Gartenhaus"), "Vorschau: \(ui.preview.lines)")
        try expect(svc.markdownTools.allSatisfy { $0 == false })
        ui.includeTools = true
        await ui.refreshPreview(model: model)
        try expectEqual(svc.markdownTools.last, true)
      },
      CheckCase("Chat sichern: Erfolg schließt den Dialog und zeigt Toast mit absolutem Pfad; nichts wird gelöscht ohne Wahl") {
        let svc = StubServices()
        svc.saveResults = [.ok(hit("Lumi/Chats/Bauplan Gartenhaus.md"))]
        let model = appModel(state(settings()), svc)
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        await ui.save(model: model, chat: ChatController())
        try expectEqual(svc.saveCalls.count, 1)
        try expectEqual(svc.saveCalls[0].folder, "Lumi/Chats")
        try expectEqual(svc.saveCalls[0].fileName, "Bauplan Gartenhaus")
        try expectEqual(svc.saveCalls[0].deleteAfter, false)
        try expectEqual(svc.saveCalls[0].conflict, .ask, "erst fragen, nie still überschreiben")
        try expect(ui.request == nil && ui.error == nil)
        try expectEqual(ui.toast?.text, "In den Vault gesichert")
        try expectEqual(ui.toast?.path, vault + "/Lumi/Chats/Bauplan Gartenhaus.md")
      },
      CheckCase("Chat sichern: gibt es die Datei schon, fragt der Dialog; die Wahl geht mit; Fehler bleiben im Dialog; Hauptchat löscht nie danach") {
        let svc = StubServices()
        svc.saveResults = [.failure(code: "EXISTS", error: "„Plan.md“ gibt es schon · zuletzt geändert 2026-12-16T14:53 · 2100 Bytes."),
                           .ok(hit("Lumi/Chats/Plan.md")),
                           .failure(code: "ERROR", error: "Notiz konnte nicht geschrieben werden.")]
        let model = appModel(state(settings()), svc)
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        ui.fileName = "Plan"
        await ui.save(model: model, chat: ChatController())
        try expect(ui.request != nil, "Dialog bleibt")
        try expectEqual(ui.conflict?.selected, .newFile, "vorgewählt: neue Datei")
        try expectEqual(ui.conflict?.title, "„Plan.md“ gibt es schon in Lumi/Chats")
        ui.conflict?.selected = .replace
        await ui.resolveConflict(model: model, chat: ChatController())
        try expectEqual(svc.saveCalls.last?.conflict, .replace)
        try expect(ui.request == nil && ui.conflict == nil)
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        await ui.save(model: model, chat: ChatController())
        try expectEqual(ui.error, "Notiz konnte nicht geschrieben werden.")
        try expect(ui.request != nil, "bei Fehler bleibt der Dialog offen")
        ui.open(ChatHistoryChecks.threads()[0], model: model)
        ui.deleteAfter = true
        svc.saveResults = [.ok(hit("Lumi/Chats/Hauptchat.md"))]
        await ui.save(model: model, chat: ChatController())
        try expectEqual(svc.saveCalls.last?.deleteAfter, false, "der Hauptchat wird nie gelöscht")
      },
      CheckCase("Chat sichern: „Danach löschen“ geht mit und räumt den Entwurf des Chats weg") {
        let svc = StubServices()
        svc.saveResults = [.ok(hit("Lumi/Chats/Bauplan Gartenhaus.md"))]
        let model = appModel(state(settings()), svc)
        let chat = ChatController()
        let ui = ChatSaveUI()
        ui.open(ChatHistoryChecks.threads()[1], model: model)
        ui.deleteAfter = true
        await ui.save(model: model, chat: chat)
        try expectEqual(svc.saveCalls.last?.deleteAfter, true)
        try expectEqual(ui.toast?.text, ChatSaveLogic.deletedNoUndo, "ehrlich: kein Rückgängig")
        try expect(ui.toast?.undo == nil, "bei „Danach löschen“ kein Rückgängig")
      },
      CheckCase("Dokument: Ablegen fragt bei Konflikt, die Wahl geht an den Kern; Notizen ohne „anhängen\"; Ordnerwahl legt im gewählten Ordner ab") {
        let svc = StubServices()
        svc.docVaultResults = [.failure(code: "EXISTS", error: "„Bauplan Gartenhaus.md“ gibt es schon."), .ok(hit("Lumi/Dokumente/Bauplan Gartenhaus-2.md")),
                               .ok(hit("Lumi/Dokumente/Haus/Bauplan Gartenhaus.md"))]
        svc.docNoteResults = [.failure(code: "EXISTS", error: "Die Notiz „Bauplan Gartenhaus“ gibt es schon.")]
        svc.folderChoices = [VaultFolderChoice(path: "Lumi", group: .memory), VaultFolderChoice(path: "Lumi/Dokumente", group: .memory, isDefault: true),
                             VaultFolderChoice(path: "Lumi/Dokumente/Haus", group: .memory)]
        let model = appModel(state(settings(), docs: [doc()]), svc)
        let ui = ChatSaveUI()
        await ui.saveDocumentToVault("d1", folder: nil, mode: .ask, model: model)
        try expectEqual(svc.docVaultCalls.last?.conflict, .ask)
        try expectEqual(ui.conflict?.allowAppend, true)
        try expectEqual(ui.conflict?.title, "„Bauplan Gartenhaus.md“ gibt es schon in Lumi/Dokumente")
        await ui.resolveConflict(model: model)
        try expectEqual(svc.docVaultCalls.last?.conflict, .newFile, "vorgewählt: neue Datei")
        try expectEqual(ui.toast?.path, vault + "/Lumi/Dokumente/Bauplan Gartenhaus-2.md")
        await ui.saveDocumentToNotes("d1", mode: .ask, model: model)
        try expectEqual(ui.conflict?.allowAppend, false)
        try expectEqual(ui.conflict?.kind, .documentNote("d1"), "Konflikt-Art Notiz")
        ui.conflict = nil
        await ui.chooseFolder(.document("d1"), current: "Lumi/Dokumente", model: model)
        try expectEqual(ui.picked, "Lumi/Dokumente", "der aktuelle Ordner ist vorgewählt")
        ui.picked = "Lumi/Dokumente/Haus"
        await ui.applyFolder(model: model)
        try expectEqual(svc.docVaultCalls.last?.folder, "Lumi/Dokumente/Haus")
        try expect(ui.choosing == nil)
      },
    ]
  }

  // MARK: Snapshots

  @MainActor private static func fake(_ s: TabySettings, docs: [ChatDocument], messages: [ChatMessage], threads: [ChatThread]? = nil,
                                      active: String = "garten") -> FakeServices {
    let f = FakeServices(sample: false)
    f.current.settings = s
    f.current.chatThreads = threads ?? ChatHistoryChecks.threads()
    f.current.activeChatThreadId = active
    f.current.chatDocuments = docs
    f.current.messages = messages
    return f
  }

  @MainActor private static func page(_ f: FakeServices, ui: ChatSaveUI? = nil, history: ChatHistoryUI? = nil, halted: Bool = false,
                                      size: CGSize, hover: String? = nil, controller: ChatController? = nil) -> AnyView {
    MeetingChatSession.shared.reset()
    let model = AppModel(services: f, preloaded: f.current)
    if halted {
      let c = StopCenter(services: model.services, clock: SaveFixedClock(now))
      c.preview(locked: true, summary: .init(runs: 1, cards: 0, at: now), toast: nil)
      StopCenters.install(c, for: model)
    }
    let view = ChatView(state: f.current, controller: controller ?? ChatController(), history: history ?? ChatHistoryUI(), previewHover: hover, save: ui ?? ChatSaveUI())
      .tabyPage().environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
      .environment(\.tabyPageWidth, size.width).tabyContentCap(size.height)
    if halted {
      return AnyView(VStack(spacing: 0) { StopBar(center: model.stop, chats: f.current.chatThreads); view })
    }
    return AnyView(view)
  }

  static let previewLines: (lines: [String], more: Int) = (
    ["---", "created: 2026-12-16T14:55", "source: Lumi", "chat: Bauplan Gartenhaus", "---", "# Bauplan Gartenhaus",
     "**Du** (14:50): Mach mir einen Bauplan fürs Gartenhaus …", "**Lumi** (14:52): Hier ist der Plan …"], 38)

  @MainActor private static func saveUI(deleteAfter: Bool = false, folder: String = "Lumi/Chats") -> ChatSaveUI {
    ChatSaveUI(request: .init(threadId: "garten", title: "Bauplan Gartenhaus", isMain: false), folder: folder, fileName: "Bauplan Gartenhaus",
               deleteAfter: deleteAfter, preview: previewLines)
  }

  private static let folderChoices: [VaultFolderChoice] = [
    VaultFolderChoice(path: "Lumi", group: .memory),
    VaultFolderChoice(path: "Lumi/Chats", group: .memory, isDefault: true),
    VaultFolderChoice(path: "Lumi/Dokumente", group: .memory, isRecent: true),
    VaultFolderChoice(path: "Lumi/Dokumente/Haus", group: .memory),
    VaultFolderChoice(path: "Lumi/Gespräche", group: .memory),
    VaultFolderChoice(path: "Notizen", group: .notes),
    VaultFolderChoice(path: "Notizen/Projekte", group: .notes),
  ]

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: 680, height: 560)
    let s = settings()
    let garten = ChatHistoryChecks.gartenLog
    return [
      SnapshotSpec("chat-save-7a-dialog", size: size) {
        page(fake(s, docs: [doc()], messages: log()), ui: saveUI(), size: size)
      },
      SnapshotSpec("chat-save-7b-dialog-delete", size: size) {
        page(fake(s, docs: [doc()], messages: log()), ui: saveUI(deleteAfter: true), size: size)
      },
      SnapshotSpec("chat-save-7c-saved", size: size) {
        var t = ChatHistoryChecks.threads(); t[1].savedPath = "Lumi/Chats/Bauplan Gartenhaus.md"
        return page(fake(s, docs: [], messages: garten, threads: t),
                    ui: ChatSaveUI(toast: .init(text: "In den Vault gesichert", path: vault + "/Lumi/Chats/Bauplan Gartenhaus.md")), size: size)
      },
      SnapshotSpec("chat-save-7d-dialog-no-vault", size: size) {
        page(fake(settings { $0.markdownVaultPath = "" }, docs: [], messages: garten), ui: saveUI(), size: size)
      },
      SnapshotSpec("chat-save-7e-dialog-halted", size: size) {
        page(fake(s, docs: [], messages: garten), ui: saveUI(), halted: true, size: size)
      },
      SnapshotSpec("chat-save-7f-menu", size: size) {
        page(fake(s, docs: [], messages: garten), history: ChatHistoryUI(menu: .init(id: "garten", anchor: CGPoint(x: 0, y: 190))), size: size, hover: "garten")
      },
      SnapshotSpec("chat-save-8a-card", size: size) {
        page(fake(s, docs: [doc()], messages: log()), size: size)
      },
      SnapshotSpec("chat-save-8b-card-saved-note", size: size) {
        var st = s; st.markdownVaultPath = vault
        let f = fake(st, docs: [doc(noteId: "n1", vaultPath: nil)], messages: log())
        f.current.notes = [Note(id: "n1", title: "Bauplan Gartenhaus", content: gartenContent, createdAt: now, updatedAt: now)]
        return page(f, size: size)
      },
      SnapshotSpec("chat-save-8c-card-version2", size: size) {
        var msgs = log() + [ChatMessage(role: .user, content: "Nimm statt Lärche Douglasie und rechne die Kosten dazu")]
        msgs += Array(log("d2", version: 2).dropFirst())
        return page(fake(s, docs: [doc(noteId: "n1"), doc("d2", version: 2)], messages: msgs), size: size)
      },
      SnapshotSpec("chat-save-8d-card-vault-saved", size: size) {
        page(fake(s, docs: [doc(vaultPath: "Lumi/Dokumente/Bauplan Gartenhaus.md")], messages: log()), size: size)
      },
      SnapshotSpec("chat-save-8e-card-foreign", size: size) {
        page(fake(s, docs: [doc(foreign: true)], messages: log()), size: size)
      },
      SnapshotSpec("chat-save-9-folder", size: size) {
        page(fake(s, docs: [doc()], messages: log()),
             ui: ChatSaveUI(choosing: .document("d1"), choices: folderChoices, picked: "Lumi/Dokumente"), size: size)
      },
      SnapshotSpec("chat-save-10a-conflict-vault", size: size) {
        let c = ChatSaveUI.Conflict(kind: .documentVault(id: "d1", folder: nil), title: "„Bauplan Gartenhaus.md“ gibt es schon in Lumi/Dokumente",
                                    detail: "„Bauplan Gartenhaus.md“ gibt es schon · zuletzt geändert 2026-12-16T14:53 · 2150 Bytes.",
                                    fileName: "Bauplan Gartenhaus.md", allowAppend: true)
        return page(fake(s, docs: [doc()], messages: log()), ui: ChatSaveUI(conflict: c), size: size)
      },
      SnapshotSpec("chat-save-10b-conflict-note", size: size) {
        let c = ChatSaveUI.Conflict(kind: .documentNote("d1"), title: "Die Notiz „Bauplan Gartenhaus“ gibt es schon",
                                    detail: "Die Notiz „Bauplan Gartenhaus“ gibt es schon (Stand 2026-12-16T14:53).", fileName: "Bauplan Gartenhaus", allowAppend: false)
        return page(fake(s, docs: [doc(noteId: "n1")], messages: log()), ui: ChatSaveUI(conflict: c), size: size)
      },
      SnapshotSpec("chat-save-12a-card-no-vault", size: size) {
        page(fake(settings { $0.markdownVaultPath = "" }, docs: [doc()], messages: log()), size: size)
      },
      // Bauplan Q4
      SnapshotSpec("chat-save-q4-10c-conflict-diff", size: size) {
        var c = ChatSaveUI.Conflict(kind: .documentVault(id: "d1", folder: nil), title: "„Bauplan Gartenhaus.md“ gibt es schon in Lumi/Dokumente",
                                    detail: "„Bauplan Gartenhaus.md“ gibt es schon.", fileName: "Bauplan Gartenhaus.md", allowAppend: true,
                                    existing: ExistingFileInfo(path: "Lumi/Dokumente/Bauplan Gartenhaus.md", bytes: 2150, modifiedAt: "2026-12-16T14:53",
                                                               preview: "---\ncreated: 2026-12-16T14:53\n# Bauplan Gartenhaus (3 × 4 m)\n## Fundament\n- Punktfundament, 9 Pfeiler"),
                                    newBytes: 2650,
                                    newLines: ["# Bauplan Gartenhaus (3 × 4 m)", "## Fundament", "- Punktfundament, 9 Pfeiler, frostfrei 80 cm", "## Material"])
        c.showDiff = true
        return page(fake(s, docs: [doc()], messages: log()), ui: ChatSaveUI(conflict: c), size: CGSize(width: 680, height: 640))
      },
      SnapshotSpec("chat-save-q4-9b-folder-new", size: size) {
        page(fake(s, docs: [doc()], messages: log()),
             ui: ChatSaveUI(choosing: .document("d1"), choices: folderChoices, picked: "Lumi/Dokumente", newFolderOpen: true, newFolderName: "Garten"), size: size)
      },
      SnapshotSpec("chat-save-q4-9c-folder-new-error", size: size) {
        page(fake(s, docs: [doc()], messages: log()),
             ui: ChatSaveUI(choosing: .document("d1"), choices: folderChoices, picked: "Lumi/Dokumente", newFolderOpen: true, newFolderName: "***",
                            folderError: "Der Ordnername braucht Buchstaben oder Ziffern, ohne „/“ und „..“."), size: size)
      },
      SnapshotSpec("chat-save-q4-9d-folder-row", size: size) {
        page(fake(s, docs: [doc()], messages: log()), ui: ChatSaveUI(choosing: .document("d1"), choices: folderChoices, picked: "Lumi/Dokumente/Haus"), size: size)
      },
      SnapshotSpec("chat-save-q4-7g-toast-undo", size: size) {
        var t = ChatHistoryChecks.threads(); t[1].savedPath = "Lumi/Chats/Bauplan Gartenhaus.md"
        let u = ChatSaveLogic.UndoStamp(path: vault + "/Lumi/Chats/Bauplan Gartenhaus.md", bytes: 2150, modified: Date(timeIntervalSince1970: 0))
        return page(fake(s, docs: [], messages: garten, threads: t),
                    ui: ChatSaveUI(toast: .init(text: "In den Vault gesichert", path: vault + "/Lumi/Chats/Bauplan Gartenhaus.md", undo: u)), size: size)
      },
      SnapshotSpec("chat-save-q4-7h-toast-deleted", size: size) {
        page(fake(s, docs: [], messages: garten, active: "main"),
             ui: ChatSaveUI(toast: .init(text: ChatSaveLogic.deletedNoUndo, path: vault + "/Lumi/Chats/Bauplan Gartenhaus.md")), size: size)
      },
      SnapshotSpec("chat-save-q4-7i-delete-report", size: size) {
        let lines = ChatHistoryLogic.resultLines(ChatDeleteReport(messages: 4, vaultSections: 1, backupsExpireAt: "2026-12-23", unmarkedSummaryFiles: 2))
        return page(fake(s, docs: [], messages: [], active: "main"),
                    ui: ChatSaveUI(toast: .init(text: ChatSaveLogic.deletedNoUndo, path: vault + "/Lumi/Chats/Bauplan Gartenhaus.md"),
                                   deleteResult: ChatDeleteResult(title: ChatSaveLogic.deletedResultTitle("Bauplan Gartenhaus"), lines: lines)), size: size)
      },
      SnapshotSpec("chat-save-q4-12c-no-model", size: size) {
        let f = fake(settings { $0.llmModel = "" }, docs: [], messages: [ChatMessage(role: .user, content: "Schreib mir einen Plan für die Steuererklärung")],
                     threads: ChatHistoryChecks.threads(), active: "garten")
        f.current.appleIntelligenceAvailable = true
        return page(f, size: size, controller: ChatController(error: "Kein Modell erreichbar: keins gewählt"))
      },
      SnapshotSpec("chat-save-q4-12d-no-model-new-chat", size: size) {
        let f = fake(settings { $0.llmModel = "" }, docs: [], messages: [], threads: ChatHistoryChecks.threads(), active: "neu")
        f.current.appleIntelligenceAvailable = true
        return page(f, size: size)
      },
      SnapshotSpec("chat-save-q4-12e-menu-no-vault", size: size) {
        page(fake(settings { $0.markdownVaultPath = "" }, docs: [], messages: garten),
             history: ChatHistoryUI(menu: .init(id: "garten", anchor: CGPoint(x: 0, y: 190))), size: size, hover: "garten")
      },
      SnapshotSpec("chat-save-q4-12f-halted-names-chat", size: size) {
        page(fake(s, docs: [], messages: garten, threads: ChatHistoryChecks.threads(urlaub: .stopped), active: "urlaub"), halted: true, size: size)
      },
      SnapshotSpec("chat-save-q4-11b-settings-rows", size: CGSize(width: 680, height: 260)) {
        let f = fake(s, docs: [], messages: [])
        let model = AppModel(services: f, preloaded: f.current)
        return AnyView(VStack(alignment: .leading, spacing: 8) {
          RuhigCap(text: "Ablegen im Vault")
          ChatFolderSettingRow(label: "Gesicherte Chats", info: ChatSaveLogic.chatFolderInfo(lumi: "Lumi"), target: .settingChat, value: ChatSaveLogic.chatFolder(s))
          ChatFolderSettingRow(label: "Dokumente aus dem Chat", info: ChatSaveLogic.documentFolderInfo(lumi: "Lumi"), target: .settingDocument,
                               value: ChatSaveLogic.documentFolder(settings { $0.documentFolder = "Projekte/Haus/Gartenhaus/Fassungen" }))
        }.tabyCard().tabyPage().environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true))
      },
      SnapshotSpec("chat-save-q4-11c-settings-folder", size: CGSize(width: 680, height: 560)) {
        let f = fake(s, docs: [], messages: [])
        let model = AppModel(services: f, preloaded: f.current)
        let ui = ChatSaveUI(choosing: .settingDocument, choices: folderChoices.filter { $0.group == .memory && $0.path != "Lumi" }, picked: "Lumi/Dokumente")
        return AnyView(ChatSettingsDialogs(ui: ChatHistoryUI(), state: f.current, save: ui, onFolder: { _, _ in })
          .environmentObject(model).tabyPage().tabyNow(now).environment(\.tabySnapshot, true))
      },
      SnapshotSpec("chat-save-12b-card-halted", size: size) {
        page(fake(s, docs: [doc()], messages: log()), halted: true, size: size)
      },
    ]
  }
}
