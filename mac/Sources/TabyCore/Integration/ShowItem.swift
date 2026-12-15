// Werkzeug `show_item`: Lumi zeigt etwas Gefundenes (Aufgabe, Notiz, Termin, Obsidian-Notiz, Datei).
// Der Kern prüft, dass es das Ding gibt, und setzt den Titel aus den gespeicherten Daten, nie aus dem Modell.
// Bei open=true sendet er zusätzlich `.showItem`; die Oberfläche öffnet es dann.
import Foundation

extension CoreServices {
  static let showItemToolDef = ToolDef(
    name: "show_item",
    description: "Zeigt dem Nutzer etwas Gefundenes: im Chat erscheint eine Zeile mit „Öffnen“. open=true öffnet es sofort (nur bei „öffne“/„zeig mir“). kind: task, note, event, vaultNote (id = Pfad aus search_vault) oder file (id = Pfad aus find_files).",
    parameters: ToolSchema.object([
      "kind": ["type": "string", "enum": ["task", "note", "event", "vaultNote", "file"], "description": "Art des Fundes"],
      "id": ToolSchema.string("Kennung bzw. Pfad aus dem Fund"),
      "open": ["type": "boolean", "description": "true: sofort öffnen"],
    ], required: ["kind", "id"]))

  static let showItemGone: [ShowTarget.Kind: String] = [
    .task: "Die Aufgabe gibt es nicht mehr.", .note: "Die Notiz gibt es nicht mehr.",
    .event: "Den Termin gibt es nicht mehr.", .vaultNote: "Die Notiz gibt es nicht mehr.",
    .file: "Die Datei gibt es nicht mehr oder Lumi darf sie nicht zeigen.",
    .agentRun: "Den Agenten-Lauf gibt es nicht mehr.",
  ]

  /// `show_item`; nil, wenn der Name nicht passt. `allowOpen` false (z. B. Telegram): nie am Mac öffnen.
  func showItemTool(_ name: String, _ argsJson: String, allowOpen: Bool = true) async -> JSONValue? {
    guard name == Self.showItemToolDef.name else { return nil }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    guard let kind = args["kind"]?.stringValue.flatMap(ShowTarget.Kind.init(rawValue:)) else {
      return ToolJSON.failure(code: "INVALID_ARGS", error: "Art fehlt oder ist unbekannt (task, note, event, vaultNote, file, agentRun).")
    }
    let id = (args["id"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.isEmpty else { return ToolJSON.failure(code: "INVALID_ARGS", error: "Kennung fehlt.") }
    guard let target = await resolveShowTarget(kind, id) else {
      return ToolJSON.failure(code: "NOT_FOUND", error: Self.showItemGone[kind] ?? "Nicht gefunden.")
    }
    if allowOpen, args["open"]?.boolValue == true { emit(.showItem(target)) }
    return ToolJSON.ok(["target": ToolJSON.encode(target)])
  }

  /// Prüft, dass das Ding existiert und zeigbar ist; Titel aus den gespeicherten Daten. nil sonst.
  func resolveShowTarget(_ kind: ShowTarget.Kind, _ id: String) async -> ShowTarget? {
    switch kind {
    case .task:
      return ((try? store.tasks.get(id)) ?? nil).map { ShowTarget(kind: kind, id: $0.id, title: $0.title) }
    case .note:
      return ((try? store.notes.get(id)) ?? nil).map { ShowTarget(kind: kind, id: $0.id, title: $0.title) }
    case .event:
      let events = await searchCalendarEvents(today: StoreDates.today(clock))
      return events.first { $0.id == id }.map { ShowTarget(kind: kind, id: $0.id, title: $0.title) }
    case .vaultNote:
      let root = settings.markdownVaultPath
      guard let url = MarkdownVault.resolve(root: root, path: id) else { return nil }
      let rel = String(url.path.dropFirst(URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true)
        .resolvingSymlinksInPath().path.count + 1))
      return ShowTarget(kind: kind, id: rel, title: VaultListing.headline(url).title)
    case .file:
      return showableFile(id)
    case .agentRun:
      return agentBook.runs.first { $0.id == id }.map { ShowTarget(kind: kind, id: $0.id, title: MeetingPrep.clip($0.prompt, maxChars: 60)) }
    }
  }

  /// Datei: muss existieren und entweder von einer Suche dieser Sitzung stammen oder im Vault bzw. in einem
  /// eingehängten Netzlaufwerk-Suchordner liegen (wie `find_files`/Geheimnis-Suche, ohne Symlink-Ausbruch).
  private func showableFile(_ path: String) -> ShowTarget? {
    guard path.hasPrefix("/"), !path.contains("\0"), !path.split(separator: "/").contains("..") else { return nil }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let real = url.resolvingSymlinksInPath()
    guard let isFile = try? real.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile, isFile else { return nil }
    var allowed = foundFilePaths.contains(url.path)
    func inside(_ folder: String) -> Bool {
      let base = URL(fileURLWithPath: folder, isDirectory: true).resolvingSymlinksInPath().path
      return real.path.hasPrefix(base + "/")
    }
    if !allowed, !settings.markdownVaultPath.isEmpty { allowed = inside(MarkdownVault.normalizedRoot(settings.markdownVaultPath)) }
    if !allowed {
      let roots = Self.secretRoots(shares: settings.networkShares, volumes: options.shares.mountedVolumes())
      allowed = roots.contains { Self.isSafeSecretFolder($0.folder) && inside($0.mountPath + "/" + $0.folder) }
    }
    return allowed ? ShowTarget(kind: .file, id: url.path, title: url.lastPathComponent) : nil
  }
}
