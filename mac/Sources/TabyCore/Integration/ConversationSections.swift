// Gesprächs-Zusammenfassungen im Vault (Bauplan O, Paket 3): eine Datei je Tag unter `<Lumi-Ordner>/Gespräche`, ein Abschnitt je Chat
// mit der Marke `## <Titel> <!-- lumi-thread:<id> -->`. Beim Löschen eines Chats schneidet der Code seine Abschnitte wieder aus.
import Foundation

enum ConversationSections {
  static let markerPrefix = "<!-- lumi-thread:"
  static let markerSuffix = " -->"

  static func heading(title: String, id: String) -> String {
    let clean = title.replacingOccurrences(of: "<!--", with: "").replacingOccurrences(of: "-->", with: "")
      .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    return "## \(clean.isEmpty ? "Chat" : clean) \(markerPrefix)\(id)\(markerSuffix)"
  }

  /// Zeilen, die mit `#` beginnen, würden den Abschnitt beenden oder eine Marke fälschen: sie werden zu normalem Text.
  static func body(_ text: String) -> String {
    text.components(separatedBy: "\n").map { line in
      guard line.hasPrefix("#") else { return line }
      return String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
    }.joined(separator: "\n")
  }

  /// Chat-Id einer Überschrift mit Marke, sonst nil.
  static func sectionId(_ line: String) -> String? {
    guard line.hasPrefix("## "), line.hasSuffix(markerSuffix), let r = line.range(of: markerPrefix, options: .backwards) else { return nil }
    let id = line[r.upperBound..<line.index(line.endIndex, offsetBy: -markerSuffix.count)]
    return id.isEmpty || id.contains(" ") ? nil : String(id)
  }

  static func hasMarker(_ text: String) -> Bool { text.components(separatedBy: "\n").contains { sectionId($0) != nil } }

  /// Schneidet die Abschnitte der Chats `ids` (nil = jeder markierte Abschnitt) aus. Alles andere bleibt Byte für Byte erhalten.
  /// `emptied`: außer dem Kopf (Front matter) bleibt nichts übrig.
  static func cut(_ text: String, ids: Set<String>?) -> (text: String, removed: Int, emptied: Bool) {
    var out: [String] = []
    var skipping = false, removed = 0
    for line in text.components(separatedBy: "\n") {
      if line.hasPrefix("## ") {
        if let id = sectionId(line), ids?.contains(id) ?? true { skipping = true; removed += 1; continue }
        skipping = false
      }
      if !skipping { out.append(line) }
    }
    guard removed > 0 else { return (text, 0, false) }
    if skipping { while out.last?.isEmpty == true { out.removeLast() } }  // Abschnitt war der letzte: sein Trenner geht mit
    let result = out.joined(separator: "\n")
    var rest = Substring(result)
    if rest.hasPrefix("---\n"), let end = rest.dropFirst(3).range(of: "\n---") { rest = rest[end.upperBound...] }
    return (result, removed, rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  struct CutReport: Equatable { var sections = 0; var files = 0; var legacyFiles = 0 }

  /// Entfernt die Abschnitte aus allen Tagesdateien in `<root>/<lumiFolder>/Gespräche`. Nur dort, nie über Symlinks oder `..`
  /// hinaus; jede Datei wird atomar ersetzt. Dateien ohne jede Marke (von vor der Migration) bleiben liegen und werden gezählt.
  static func cutFiles(root: String, lumiFolder: String, ids: Set<String>?) throws -> CutReport {
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    let folder = lumiFolder + "/" + ConversationMemory.subfolder
    guard MarkdownVault.isSafeFolder(folder) else { throw MarkdownVault.WriteError.invalidFolder }
    let dir = try MarkdownVault.folderURL(rootURL, folder)
    var report = CutReport()
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return report }  // noch kein Ordner: nichts zu tun
    for name in names.sorted() where name.hasSuffix(".md") {
      let url = dir.appendingPathComponent(name)
      guard (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular,
            url.resolvingSymlinksInPath().path.hasPrefix(rootURL.path + "/"),
            let data = try? Data(contentsOf: url), data.count <= MarkdownVault.maxAppendBytes else { continue }
      let text = String(decoding: data, as: UTF8.self)
      guard hasMarker(text) else { report.legacyFiles += 1; continue }
      let cut = cut(text, ids: ids)
      guard cut.removed > 0 else { continue }
      if cut.emptied { try FileManager.default.removeItem(at: url) } else { try Data(cut.text.utf8).write(to: url, options: .atomic) }
      report.sections += cut.removed; report.files += 1
    }
    return report
  }
}
