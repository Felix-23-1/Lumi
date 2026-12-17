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
        try expect(ChatSaveLogic.notesFolderDetail("").contains("schreibt hier nie"))
        let set = ChatSaveLogic.notesFolderDetail("Notizen")
        try expect(set.hasPrefix("Notizen") && set.contains("nur auf deinen Klick") && set.contains("nie von allein"))
        try expect(ChatSaveLogic.writeNote.contains("nie von selbst"))
      },

      // MARK: Zustand an der Kern-Grenze (Stub)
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
        try expectEqual(ui.toast?.text, "Gesichert und Chat gelöscht")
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
                                      size: CGSize, hover: String? = nil) -> AnyView {
    MeetingChatSession.shared.reset()
    let model = AppModel(services: f, preloaded: f.current)
    if halted {
      let c = StopCenter(services: model.services, clock: SaveFixedClock(now))
      c.preview(locked: true, summary: .init(runs: 1, cards: 0, at: now), toast: nil)
      StopCenters.install(c, for: model)
    }
    let view = ChatView(state: f.current, controller: ChatController(), history: history ?? ChatHistoryUI(), previewHover: hover, save: ui ?? ChatSaveUI())
      .tabyPage().environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
      .environment(\.tabyPageWidth, size.width).tabyContentCap(size.height)
    if halted {
      return AnyView(VStack(spacing: 0) { StopBar(center: model.stop); view })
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
      SnapshotSpec("chat-save-12b-card-halted", size: size) {
        page(fake(s, docs: [doc()], messages: log()), halted: true, size: size)
      },
    ]
  }
}
