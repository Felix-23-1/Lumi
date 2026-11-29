// Dateinamen-Suche auf eingehängten Netzlaufwerken (Spotlight indiziert SMB meist nicht).
// Nur die erlaubten Suchordner, nur Namen, nur lokal; nie einhängen, nie Symlinks folgen.
import Foundation

public enum ShareFileSearch {
  public static let maxDepth = 6
  public static let maxVisited = 20_000
  public static let seconds: TimeInterval = 2

  /// Durchsucht die Ordner `roots` (Name, Einhängepunkt, relativer Ordner). Begrenzt in Tiefe, Einträgen, Zeit (je Freigabe) und Treffern.
  public static func search(_ text: String, roots: [SecretRoot], clock: Clock,
                            maxDepth: Int = maxDepth, maxVisited: Int = maxVisited,
                            seconds: TimeInterval = seconds, maxHits: Int = FileSearch.maxHits) -> [FileHit] {
    let terms = text.split(whereSeparator: \.isWhitespace).prefix(FileSearch.maxTerms)
      .map { String($0.prefix(FileSearch.maxTermLength)) }
    guard !terms.isEmpty else { return [] }
    let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
                                  .contentModificationDateKey, .localizedTypeDescriptionKey]
    func real(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().path }

    var rows: [(hit: FileHit, date: Date)] = []
    var seen = Set<String>()
    var deadlines: [String: Date] = [:]
    var visited: [String: Int] = [:]
    for root in roots {
      let parts = root.folder.split(separator: "/")
      guard !root.folder.isEmpty, !root.folder.hasPrefix("/"), !parts.contains(where: { $0 == ".." || $0 == "." }) else { continue }
      let base = real(root.mountPath)
      let start = real(base + "/" + root.folder)
      guard start.hasPrefix(base + "/") else { continue }  // Symlink nach außen
      let key = root.shareName
      if deadlines[key] == nil { deadlines[key] = clock.now().addingTimeInterval(seconds) }
      var stack: [(path: String, depth: Int)] = [(start, 0)]
      walk: while let (dir, depth) = stack.popLast() {
        guard let items = try? FileManager.default.contentsOfDirectory(
          at: URL(fileURLWithPath: dir), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { continue }
        for url in items {
          visited[key, default: 0] += 1
          if visited[key]! > maxVisited || clock.now() > deadlines[key]! { break walk }
          guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
          let name = url.lastPathComponent
          if v.isDirectory == true {
            if v.isPackage != true, !name.hasSuffix(".app"), depth < maxDepth { stack.append((url.path, depth + 1)) }
            continue
          }
          guard terms.allSatisfy({ name.range(of: $0, options: opts) != nil }), seen.insert(url.path).inserted,
                let date = v.contentModificationDate else { continue }
          rows.append((FileHit(path: url.path, name: name, modifiedAt: LocalTime.format(date),
                               kind: v.localizedTypeDescription, share: root.shareName), date))
          if rows.filter({ $0.hit.share == root.shareName }).count >= maxHits { break walk }
        }
      }
    }
    return rows.sorted { $0.date > $1.date }.prefix(maxHits).map(\.hit)
  }

  /// Spotlight- und Freigabe-Treffer zusammen: ohne doppelte Pfade (der Freigabe-Treffer gewinnt), neueste zuerst.
  public static func merge(_ spotlight: [FileHit], _ shares: [FileHit]) -> [FileHit] {
    var seen = Set<String>()
    return (shares + spotlight).filter { seen.insert($0.path).inserted }
      .sorted { ($0.modifiedAt ?? "") > ($1.modifiedAt ?? "") }.prefix(FileSearch.maxHits).map { $0 }
  }
}
