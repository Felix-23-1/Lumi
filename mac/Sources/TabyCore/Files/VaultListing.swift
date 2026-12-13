// Dateiliste des Obsidian-Vaults für die Notizen-Ansicht und das Gedächtnis: nur lesen, nur .md,
// keine Symlinks, keine versteckten Ordner, neueste zuerst, höchstens `maxEntries`.
import Foundation

public enum VaultListing {
  public static let maxEntries = 200
  /// Vom Anfang einer Datei werden höchstens so viele Bytes für Titel und Vorschau gelesen.
  static let headBytes = 4096

  /// Pfad ohne Ausbruch und ohne versteckte Teile („.obsidian/…“).
  static func isPlainRelative(_ path: String) -> Bool {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    return !path.isEmpty && !path.contains("\0") && !path.contains("\\") && !path.hasPrefix("/")
      && !parts.contains { $0.isEmpty || $0 == ".." || $0.hasPrefix(".") }
  }

  /// Einträge unter `<root>/<folder>` (`folder` leer = ganze Wurzel). Pfade sind relativ zur Wurzel.
  public static func entries(root: String, folder: String, limit: Int = maxEntries) -> [VaultEntry] {
    guard !root.isEmpty else { return [] }
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    var start = rootURL
    let f = folder.trimmingCharacters(in: .whitespacesAndNewlines)
    if !f.isEmpty {
      guard MarkdownVault.isSafeFolder(f) else { return [] }
      // Jeder Teil einzeln: ein Symlink im Weg ist ein Ausbruch.
      for part in f.split(separator: "/") {
        start = start.appendingPathComponent(String(part), isDirectory: true)
        let type = (try? FileManager.default.attributesOfItem(atPath: start.path))?[.type] as? FileAttributeType
        if type == .typeSymbolicLink { return [] }
      }
    }
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: start.path, isDirectory: &isDir), isDir.boolValue else { return [] }
    let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
    guard let en = FileManager.default.enumerator(at: start, includingPropertiesForKeys: keys,
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
    var found: [(url: URL, mtime: Date)] = []
    var visited = 0
    for case let url as URL in en {
      visited += 1
      if visited > MarkdownVault.maxFiles { break }
      guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
      if v.isSymbolicLink == true { continue }  // der Zähler folgt Symlinks nie; kein skipDescendants (es kann Geschwister überspringen)
      guard v.isRegularFile == true, url.pathExtension.lowercased() == "md",
            url.path.hasPrefix(rootURL.path + "/") else { continue }
      found.append((url, v.contentModificationDate ?? .distantPast))
    }
    found.sort { $0.mtime != $1.mtime ? $0.mtime > $1.mtime : $0.url.path < $1.url.path }
    return found.prefix(max(0, limit)).map { item in
      let rel = String(item.url.path.dropFirst(rootURL.path.count + 1))
      let (title, snippet) = headline(item.url)
      return VaultEntry(path: rel, title: title, snippet: snippet,
                        modifiedAt: item.mtime == .distantPast ? nil : LocalTime.format(item.mtime))
    }
  }

  /// Titel (erste „# “-Überschrift, sonst Dateiname) und erste Textzeile, ohne Kopf zwischen „---“.
  static func headline(_ url: URL) -> (title: String, snippet: String) {
    let fallback = url.deletingPathExtension().lastPathComponent
    guard let h = try? FileHandle(forReadingFrom: url), let data = try? h.read(upToCount: headBytes) else { return (fallback, "") }
    try? h.close()
    var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeSubrange(0...end) }
    let title = lines.first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
    let snippet = lines.first { !$0.isEmpty && !$0.hasPrefix("#") } ?? ""
    return (title?.isEmpty == false ? title! : fallback, String(snippet.prefix(140)))
  }
}
