// Chat in den Vault sichern (Bauplan O, Paket 6) und Dokumente aus dem Chat (Paket 7).
// Geschrieben wird NUR auf Klick (diese Funktionen ruft nur die Oberfläche; kein Modell-Werkzeug erreicht sie), nur in freigegebene
// Ordner (Lumi-Ordner, auf Wunsch der Notizen-Ordner), nie bei Notaus, und jede Datei wird zurückgelesen, bevor etwas als „gesichert“ gilt.
import Foundation

extension CoreServices {
  static let createDocumentToolName = "create_document"

  static let createDocumentToolDef = ToolDef(
    name: createDocumentToolName,
    description: "Legt im Chat ein Markdown-Dokument an (Plan, Entwurf, Zusammenfassung). Schreibt NICHTS auf die Platte; der Nutzer legt es per Knopf ab. Höchstens 64 KB und 2000 Zeilen, 20 Dokumente je Chat. Für Änderungen `replaces` mit der id der vorigen Fassung.",
    parameters: ToolSchema.object([
      "title": ToolSchema.string("Titel, höchstens 80 Zeichen; wird zum Dateinamen"),
      "kind": ["type": "string", "enum": .array(ChatDocumentRepository.kinds.map { .string($0) }), "description": "plan, entwurf, zusammenfassung oder sonstiges"],
      "markdown": ToolSchema.string("Inhalt in Markdown"),
      "replaces": ToolSchema.string("id der vorigen Fassung (optional)"),
    ], required: ["title", "markdown"]))

  // MARK: - Ordner

  /// Der Notizen-Ordner als Schreibziel. Leer (= ganzer Vault beim Lesen) heißt hier: kein Notizen-Ordner, geschrieben wird nur im Lumi-Ordner.
  var vaultNotesWriteFolder: String? {
    let n = settings.vaultNotesFolder.trimmingCharacters(in: .whitespacesAndNewlines)
    return n.isEmpty || !MarkdownVault.isSafeFolder(n) ? nil : n
  }

  /// Notizen-Ordner leer heißt: der ganze Obsidian-Vault ist freigegeben. Dann darf Lumi auf Klick in jeden sichtbaren Ordner
  /// des Vaults schreiben (nie in versteckte wie `.obsidian`, nie über Symlinks).
  var vaultWholeVaultWritable: Bool {
    !settings.markdownVaultPath.isEmpty && settings.vaultNotesFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// Ordner, in den Lumi auf Klick schreiben darf: der Lumi-Ordner, der Notizen-Ordner oder ein Unterordner davon. Sonst nil.
  func writableVaultFolder(_ folder: String) -> String? {
    let f = folder.trimmingCharacters(in: .whitespacesAndNewlines)
    guard MarkdownVault.isSafeFolder(f) else { return nil }
    if vaultWholeVaultWritable { return f }
    let roots = [lumiFolderName] + (vaultNotesWriteFolder.map { [$0] } ?? [])
    return roots.contains { f == $0 || f.hasPrefix($0 + "/") } ? f : nil
  }

  var chatSaveDefaultFolder: String { lumiFolderName + "/" + (MarkdownVault.isSafeFolder(settings.chatSaveFolder) ? settings.chatSaveFolder : "Chats") }
  var documentDefaultFolder: String { lumiFolderName + "/" + (MarkdownVault.isSafeFolder(settings.documentFolder) ? settings.documentFolder : "Dokumente") }

  /// Pfad relativ zum Vault-Stamm (Symlinks des Stamms aufgelöst, wie `MarkdownVault.write` ihn meldet).
  static func vaultRelative(_ absolute: String, root: String) -> String {
    let base = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath().path
    return absolute.hasPrefix(base + "/") ? String(absolute.dropFirst(base.count + 1)) : absolute
  }

  public func vaultFolderChoices() async -> [VaultFolderChoice] { await vaultFolderChoices(purpose: .chat) }

  public func vaultFolderChoices(purpose: VaultFolderPurpose) async -> [VaultFolderChoice] {
    let root = settings.markdownVaultPath
    guard !root.isEmpty else { return [] }
    let lumi = lumiFolderName, notes = vaultNotesWriteFolder
    let chatDefault = chatSaveDefaultFolder, docDefault = documentDefaultFolder
    let recent = recentSaveFolder()
    let wholeVault = vaultWholeVaultWritable
    let bases: [(String, VaultScope)] = [(lumi, .memory)] + (notes.map { [($0, VaultScope.notes)] } ?? [])
    let found: [(String, VaultScope)] = await Blocking.run {
      var out: [(String, VaultScope)] = []
      let all = bases + (wholeVault ? Self.topLevelFolders(root: root, limit: 60).map { ($0, VaultScope.notes) } : [])
      for (base, scope) in all {
        out.append((base, scope))
        for sub in Self.subfolders(root: root, base: base, depth: 2, limit: 60) { out.append((sub, scope)) }
      }
      return out
    }
    var seen = Set<String>(), choices: [VaultFolderChoice] = []
    func add(_ p: String, _ scope: VaultScope) {
      guard seen.insert(p).inserted else { return }
      choices.append(VaultFolderChoice(path: p, group: scope, isDefault: p == (purpose == .chat ? chatDefault : docDefault), isRecent: p == recent))
    }
    for (p, s) in found { add(p, s) }
    add(chatDefault, .memory); add(docDefault, .memory)   // die Standardordner gibt es vielleicht noch nicht; sie entstehen beim Schreiben
    return choices.sorted { a, b in a.group != b.group ? a.group == .memory : a.path.localizedStandardCompare(b.path) == .orderedAscending }
  }

  /// Sichtbare Ordner direkt im Vault-Stamm (keine versteckten, keine Symlinks), für die Ordnerwahl bei freigegebenem ganzem Vault.
  nonisolated static func topLevelFolders(root: String, limit: Int) -> [String] {
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    guard let items = try? FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                   options: [.skipsHiddenFiles]) else { return [] }
    return items.filter { u in
      let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      return v?.isDirectory == true && v?.isSymbolicLink != true && MarkdownVault.isSafeFolder(u.lastPathComponent)
    }.map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(limit).map { $0 }
  }

  /// Unterordner unter `<root>/<base>`: keine versteckten, keine Symlinks, höchstens `depth` Ebenen und `limit` Ordner.
  nonisolated static func subfolders(root: String, base: String, depth: Int, limit: Int) -> [String] {
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    guard let start = try? MarkdownVault.folderURL(rootURL, base) else { return [] }
    var out: [String] = []
    func walk(_ url: URL, _ rel: String, _ level: Int) {
      guard level < depth, out.count < limit,
            let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                    options: [.skipsHiddenFiles]) else { return }
      for item in items.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) where out.count < limit {
        let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let name = item.lastPathComponent
        guard v?.isDirectory == true, v?.isSymbolicLink != true, MarkdownVault.isSafeFolder(name) else { continue }
        out.append(rel + "/" + name)
        walk(item, rel + "/" + name, level + 1)
      }
    }
    walk(start, base, 0)
    return out
  }

  /// Der Ordner, in den zuletzt gesichert oder abgelegt wurde (aus den gemerkten Pfaden, kein eigener Speicher).
  private func recentSaveFolder() -> String? {
    let doc = ((try? store.db.query("SELECT vault_path, created_at FROM chat_documents WHERE vault_path IS NOT NULL ORDER BY created_at DESC LIMIT 1")) ?? []).first
    let thread = store.chatThreads.list().first { $0.savedPath != nil }
    let docAt = doc?.string("created_at") ?? "", threadAt = thread?.updatedAt ?? ""
    guard let path = (doc != nil && docAt >= threadAt) ? doc?.string("vault_path") : thread?.savedPath else { return nil }
    return (path as NSString).deletingLastPathComponent
  }

  // MARK: - Chat als Markdown

  private func renderedChat(_ t: ChatThread, includeTools: Bool) -> (header: String, body: String) {
    let r = ChatExport.body(title: t.title, messages: store.chatThreads.timedMessages(t.id),
                            documents: store.chatDocuments.list(thread: t.id), includeTools: includeTools)
    let header = ChatExport.frontMatter(created: StoreDates.now(clock), chat: t.title, foreign: r.hasToolLines || r.hasForeignDocument)
    return (header, r.body)
  }

  public func chatMarkdown(_ id: String, includeTools: Bool) async -> ToolResult<String> {
    guard let t = store.chatThreads.get(id) else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
    let r = renderedChat(t, includeTools: includeTools)
    return .ok(MarkdownVault.defuse(r.header + r.body))
  }

  // MARK: - Schreiben (nur auf Klick)

  private func vaultWriteFailure(_ error: Error) -> ToolResult<FileHit> {
    switch error {
    case let e as MarkdownVault.WriteError:
      if case .exists(let name, let size, let modified) = e {
        return .failure(code: "EXISTS", error: "„\(name)“ gibt es schon · zuletzt geändert \(modified) · \(size) Bytes.")
      }
      return .failure(code: e == .invalidFolder ? "INVALID_ARGS" : "ERROR", error: e.message)
    default:
      return .failure(code: "ERROR", error: MarkdownVault.WriteError.failed.message)
    }
  }

  /// Schreibt, liest zurück und vergleicht Byte für Byte. Nur dann gilt die Datei als gesichert.
  private func writeVerified(root: String, name: String, header: String, body: String, folder: String, conflict: WriteConflict) async -> ToolResult<FileHit> {
    let now = clock.now()
    let vault = self.vault
    do {
      let hit = try await Blocking.run { () throws -> FileHit in
        let hit = try MarkdownVault.write(root: root, title: name, content: body, append: false, folder: folder, now: now,
                                          conflict: conflict, header: header)
        let expected = Data((header + MarkdownVault.defuse(body)).utf8)
        guard let back = try? Data(contentsOf: URL(fileURLWithPath: hit.path)),
              back == expected || (conflict == .append && back.suffix(Data(MarkdownVault.defuse(body).utf8).count) == Data(MarkdownVault.defuse(body).utf8))
        else { throw VerifyFailure() }
        vault.rescan(root: root, now: now)
        return hit
      }
      await syncVaultIndex(force: true)
      return .ok(hit)
    } catch is VerifyFailure {
      return .failure(code: "VERIFY", error: "Die Datei wurde geschrieben, stimmt aber beim Zurücklesen nicht. Es wurde nichts gelöscht; prüfe die Datei im Vault.")
    } catch {
      return vaultWriteFailure(error)
    }
  }

  private struct VerifyFailure: Error {}

  private func preflightWrite() -> ToolResult<FileHit>? {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    if settings.markdownVaultPath.isEmpty { return .failure(code: "NO_VAULT", error: Self.noVaultMessage) }
    return nil
  }

  public func chatSaveToVault(_ id: String, folder: String, fileName: String, includeTools: Bool,
                              deleteAfter: Bool, onConflict: WriteConflict) async -> ToolResult<FileHit> {
    switch await chatSaveToVaultResult(id, folder: folder, fileName: fileName, includeTools: includeTools, deleteAfter: deleteAfter, onConflict: onConflict) {
    case .ok(let r): return .ok(r.file)
    case .failure(let code, let msg): return .failure(code: code, error: msg)
    }
  }

  public func chatSaveToVaultResult(_ id: String, folder: String, fileName: String, includeTools: Bool,
                                    deleteAfter: Bool, onConflict: WriteConflict) async -> ToolResult<ChatSaveResult> {
    if let stop = preflightWrite() { return stop.mapFile() }
    guard let thread = store.chatThreads.get(id) else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
    guard thread.messageCount > 0 else { return .failure(code: "EMPTY", error: "Dieser Chat ist noch leer.") }
    if deleteAfter && thread.kind == .main {
      return .failure(code: "MAIN", error: "Der Hauptchat bleibt bestehen und wird nur geleert. Sichere ihn ohne „Danach löschen“.")
    }
    guard let target = writableVaultFolder(folder) else {
      return .failure(code: "INVALID_ARGS", error: "Gesichert wird nur im Lumi-Ordner „\(lumiFolderName)“ oder im Notizen-Ordner und deren Unterordnern.")
    }
    guard let name = ChatExport.cleanFileName(fileName) else { return .failure(code: "INVALID_ARGS", error: "Der Dateiname fehlt.") }
    let root = settings.markdownVaultPath
    let r = renderedChat(thread, includeTools: includeTools)
    let result = await writeVerified(root: root, name: name, header: r.header, body: r.body, folder: target, conflict: onConflict)
    audit(actor: AuditActor.user, tool: "save_chat_to_vault", confirmed: true, ok: result.isOk)
    guard case .ok(let hit) = result else { return result.mapFile() }
    store.chatThreads.setSavedPath(id, Self.vaultRelative(hit.path, root: root))
    emit(.stateChanged)
    var report: ChatDeleteReport?
    if deleteAfter {
      // Erst jetzt, wo die Datei sicher liegt und zurückgelesen ist.
      switch await chatDelete(id) {
      case .ok(let rep): report = rep
      case .failure(_, let msg):
        return .failure(code: "SAVED_NOT_DELETED", error: "Gesichert nach \(Self.vaultRelative(hit.path, root: root)), aber der Chat konnte nicht gelöscht werden: \(msg)")
      }
    }
    changed()
    return .ok(ChatSaveResult(file: hit, deleted: report))
  }

  // MARK: - Dokumente

  /// `create_document`: legt nur die Zeile in `chat_documents` an, schreibt nie in eine Datei. Das Ergebnis an das Modell enthält nie den Inhalt.
  func createDocumentTool(_ name: String, _ argsJson: String, foreign: Bool, thread: String) -> JSONValue? {
    guard name == Self.createDocumentToolName else { return nil }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    let title = ChatExport.oneLine(args["title"]?.stringValue ?? "")
    guard !title.isEmpty, title.count <= 80, title.contains(where: { $0.isLetter || $0.isNumber }) else {
      return ToolJSON.failure(code: "INVALID_ARGS", error: "Der Titel braucht 1 bis 80 Zeichen mit mindestens einem Buchstaben oder einer Ziffer.")
    }
    let markdown = args["markdown"]?.stringValue ?? ""
    guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ToolJSON.failure(code: "INVALID_ARGS", error: "Der Inhalt fehlt.") }
    let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).count
    guard markdown.utf8.count <= ChatDocumentRepository.maxBytes, lines <= ChatDocumentRepository.maxLines else {
      return ToolJSON.failure(code: "TOO_LARGE", error: "Das Dokument ist zu groß (höchstens 64 KB und 2000 Zeilen, hier \(markdown.utf8.count / 1024) KB und \(lines) Zeilen). Kürze es oder teile es in Teile.")
    }
    guard store.chatDocuments.count(thread: thread) < ChatDocumentRepository.maxPerChat else {
      return ToolJSON.failure(code: "LIMIT", error: "In diesem Chat gibt es schon \(ChatDocumentRepository.maxPerChat) Dokumente. Der Nutzer soll erst welche ablegen.")
    }
    var version = 1
    var replaces: String?
    var inheritedForeign = false
    if let rid = args["replaces"]?.stringValue, !rid.isEmpty {
      guard let old = store.chatDocuments.get(rid), old.threadId == thread else {
        return ToolJSON.failure(code: "NOT_FOUND", error: "Die vorige Fassung gibt es in diesem Chat nicht.")
      }
      version = old.version + 1; replaces = old.id; inheritedForeign = old.foreignText
    }
    let kind = ChatDocumentRepository.kinds.contains(args["kind"]?.stringValue ?? "") ? args["kind"]!.stringValue! : "sonstiges"
    guard let doc = try? store.chatDocuments.add(thread: thread, title: title, kind: kind, content: markdown, version: version,
                                                 replaces: replaces, foreign: foreign || inheritedForeign) else {
      return ToolJSON.failure(code: "ERROR", error: "Das Dokument konnte nicht angelegt werden.")
    }
    emit(.stateChanged)
    return ToolJSON.ok(["id": .string(doc.id), "version": .number(Double(doc.version)), "chars": .number(Double(markdown.count))])
  }

  public func documentMarkdown(_ id: String) async -> ToolResult<String> {
    guard let d = store.chatDocuments.get(id) else { return .failure(code: "NOT_FOUND", error: "Dieses Dokument gibt es nicht mehr.") }
    return .ok(MarkdownVault.defuse(d.content))
  }

  public func saveDocumentToVault(_ id: String, folder: String?, onConflict: WriteConflict) async -> ToolResult<FileHit> {
    if let stop = preflightWrite() { return stop }
    guard let doc = store.chatDocuments.get(id) else { return .failure(code: "NOT_FOUND", error: "Dieses Dokument gibt es nicht mehr.") }
    let want = (folder ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let target = writableVaultFolder(want.isEmpty ? documentDefaultFolder : want) else {
      return .failure(code: "INVALID_ARGS", error: "Dokumente gehen nur in den Lumi-Ordner „\(lumiFolderName)“ oder in den Notizen-Ordner und deren Unterordner.")
    }
    guard let name = ChatExport.cleanFileName(doc.title) else { return .failure(code: "INVALID_ARGS", error: "Der Titel ergibt keinen Dateinamen.") }
    let chatTitle = store.chatThreads.get(doc.threadId)?.title ?? ""
    let header = ChatExport.frontMatter(created: StoreDates.now(clock), chat: chatTitle, foreign: doc.foreignText,
                                        extra: ["document: \(ChatExport.yamlValue(doc.title))", "version: \(doc.version)"])
    let root = settings.markdownVaultPath
    let result = await writeVerified(root: root, name: name, header: header, body: doc.content, folder: target, conflict: onConflict)
    audit(actor: AuditActor.user, tool: "save_document_to_vault", confirmed: true, ok: result.isOk)
    guard case .ok(let hit) = result else { return result }
    store.chatDocuments.setVaultPath(id, path: Self.vaultRelative(hit.path, root: root))
    emit(.stateChanged)
    return result
  }

  public func saveDocumentToNotes(_ id: String, onConflict: WriteConflict) async -> ToolResult<Note> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let doc = store.chatDocuments.get(id) else { return .failure(code: "NOT_FOUND", error: "Dieses Dokument gibt es nicht mehr.") }
    let existing = doc.noteId.flatMap { (try? store.notes.get($0)) ?? nil }
    var result: ToolResult<Note>
    switch (existing, onConflict) {
    case (let note?, .ask):
      return .failure(code: "EXISTS", error: "Die Notiz „\(note.title)“ gibt es schon (Stand \(note.updatedAt)).")
    case (let note?, .replace):
      result = await updateNote(note.id, NotePatch(title: doc.title, content: doc.content))
    case (_?, .append):
      return .failure(code: "INVALID_ARGS", error: "Notizen werden ersetzt oder neu angelegt, nicht angehängt.")
    case (_?, _):
      let taken = Set(((try? store.notes.list()) ?? []).map(\.title))
      var n = 2
      while taken.contains("\(doc.title) (\(n))") { n += 1 }
      result = await addNote(title: "\(doc.title) (\(n))", content: doc.content)
    default:
      result = await addNote(title: doc.title, content: doc.content)
    }
    audit(actor: AuditActor.user, tool: "save_document_to_notes", confirmed: true, ok: result.isOk)
    if case .ok(let note) = result { store.chatDocuments.setNote(id, noteId: note.id); emit(.stateChanged) }
    return result
  }
}

extension ToolResult where Value == FileHit {
  /// Fehler eines Dateiergebnisses als Fehler eines anderen Ergebnistyps weiterreichen.
  fileprivate func mapFile() -> ToolResult<ChatSaveResult> {
    switch self {
    case .ok(let hit): return .ok(ChatSaveResult(file: hit))
    case .failure(let code, let msg): return .failure(code: code, error: msg)
    }
  }
}
