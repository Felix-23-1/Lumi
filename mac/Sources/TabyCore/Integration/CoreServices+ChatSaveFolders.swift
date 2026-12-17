// Ordner und vorhandene Dateien beim Sichern (Bauplan Q4): „Unterschiede“ im Konflikt-Dialog und „Neuer Ordner“ in der Ordnerwahl.
// Beides nur auf Klick, nur in freigegebenen Ordnern (Lumi-Ordner, Notizen-Ordner), nie mit Symlink oder „..“, „Neuer Ordner“ nie bei Notaus.
import Foundation

extension CoreServices {
  static let maxFolderDepth = 6
  static let previewChars = 400

  /// Größe, Stand und erste Zeilen einer vorhandenen Datei. nil: es gibt sie nicht, sie ist keine normale Datei oder der Ordner ist nicht freigegeben.
  public func vaultFileInfo(folder: String, fileName: String) async -> ExistingFileInfo? {
    let root = settings.markdownVaultPath
    guard !root.isEmpty, let target = writableVaultFolder(folder), let name = ChatExport.cleanFileName(fileName) else { return nil }
    return await Blocking.run { Self.existingFileInfo(root: root, folder: target, name: name) }
  }

  nonisolated static func existingFileInfo(root: String, folder: String, name: String) -> ExistingFileInfo? {
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    guard let dir = try? MarkdownVault.folderURL(rootURL, folder) else { return nil }
    let file = dir.appendingPathComponent(MarkdownVault.safeFileName(name) + ".md")
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path), attrs[.type] as? FileAttributeType == .typeRegular,
          file.resolvingSymlinksInPath().path.hasPrefix(rootURL.path + "/"),
          let handle = try? FileHandle(forReadingFrom: file) else { return nil }
    defer { try? handle.close() }
    let head = (try? handle.read(upToCount: 4096)) ?? Data()
    // Abgeschnittene UTF-8-Zeichen am Ende stören nicht (Ersatzzeichen werden entfernt); Skriptblöcke sind entschärft, es ist Fremdtext.
    let text = MarkdownVault.defuse(String(decoding: head, as: UTF8.self).replacingOccurrences(of: "\u{FFFD}", with: ""))
    let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && $0 != "---" }
    let preview = String(lines.joined(separator: "\n").prefix(previewChars))
    return ExistingFileInfo(path: folder + "/" + file.lastPathComponent, bytes: attrs[.size] as? Int ?? 0,
                            modifiedAt: (attrs[.modificationDate] as? Date).map(LocalTime.format) ?? "", preview: preview)
  }

  /// Legt einen Unterordner unter einem freigegebenen Ordner an. Der Name wird bereinigt; Pfadtrenner und „..“ gelten als Ausbruch und werden abgelehnt.
  public func vaultCreateFolder(parent: String, name: String) async -> ToolResult<VaultFolderChoice> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let root = settings.markdownVaultPath
    if root.isEmpty { return .failure(code: "NO_VAULT", error: Self.noVaultMessage) }
    guard let parentFolder = writableVaultFolder(parent) else {
      return .failure(code: "INVALID_ARGS", error: "Neue Ordner entstehen nur im Lumi-Ordner „\(lumiFolderName)“ oder im Notizen-Ordner und deren Unterordnern.")
    }
    let raw = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.contains("/"), !raw.contains("\\"), !raw.contains(".."), !raw.contains("\0"), !raw.hasPrefix("."),
          raw.contains(where: { $0.isLetter || $0.isNumber }) else {
      return .failure(code: "INVALID_ARGS", error: "Der Ordnername braucht Buchstaben oder Ziffern, ohne „/“ und „..“.")
    }
    let clean = String(MarkdownVault.safeFileName(raw).prefix(60)).trimmingCharacters(in: .whitespaces)
    let path = parentFolder + "/" + clean
    guard MarkdownVault.isSafeFolder(path), path.split(separator: "/").count <= Self.maxFolderDepth else {
      return .failure(code: "INVALID_ARGS", error: "So tief wird nicht verschachtelt. Wähle einen höheren Ordner.")
    }
    let failed = await Blocking.run { () -> (code: String, msg: String)? in
      let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else { return ("ERROR", MarkdownVault.WriteError.rootMissing.message) }
      guard let dir = try? MarkdownVault.folderURL(rootURL, path) else { return ("INVALID_ARGS", MarkdownVault.WriteError.invalidFolder.message) }
      var exists: ObjCBool = false
      if FileManager.default.fileExists(atPath: dir.path, isDirectory: &exists), !exists.boolValue { return ("ERROR", "Dort liegt schon eine Datei mit diesem Namen.") }
      do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return ("ERROR", "Der Ordner konnte nicht angelegt werden.") }
      // Nach dem Anlegen: liegt der echte Ordner (Symlinks aufgelöst) noch unter der Wurzel?
      guard dir.resolvingSymlinksInPath().path.hasPrefix(rootURL.path + "/") else {
        try? FileManager.default.removeItem(at: dir)
        return ("INVALID_ARGS", MarkdownVault.WriteError.invalidFolder.message)
      }
      return nil
    }
    audit(actor: AuditActor.user, tool: "create_vault_folder", confirmed: true, ok: failed == nil)
    if let failed { return .failure(code: failed.code, error: failed.msg) }
    let scope: VaultScope = (parentFolder == lumiFolderName || parentFolder.hasPrefix(lumiFolderName + "/")) ? .memory : .notes
    return .ok(VaultFolderChoice(path: path, group: scope, isDefault: false, isRecent: false))
  }
}
