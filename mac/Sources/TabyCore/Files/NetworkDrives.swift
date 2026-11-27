// Netzlaufwerke (Reiter „Laufwerke“): verbundene Server finden, Ordner anzeigen, nach Namen suchen.
// Alles läuft lokal auf dem Mac; nichts davon geht an ein Modell. Zusammenfassungen nur über `summarizeFile` (Apple Intelligence).
import Foundation

public struct NetworkDrive: Codable, Equatable, Identifiable, Sendable {
  public var name: String
  public var path: String
  public var id: String { path }
  public init(name: String, path: String) { self.name = name; self.path = path }
}

public struct DriveEntry: Codable, Equatable, Identifiable, Sendable {
  public var path: String
  public var name: String
  public var isFolder: Bool
  /// Lokale Zeit der letzten Änderung.
  public var modifiedAt: String?
  public var size: Int?
  public var id: String { path }
  public init(path: String, name: String, isFolder: Bool, modifiedAt: String? = nil, size: Int? = nil) {
    self.path = path; self.name = name; self.isFolder = isFolder; self.modifiedAt = modifiedAt; self.size = size
  }
}

public enum NetworkDrives {
  /// Höchstens so viele Einträge je Ordner, so viele Treffer, so viele angesehene Einträge und so viele Sekunden je Suche.
  public static let maxEntries = 400
  public static let maxHits = 30
  static let maxVisited = 20_000
  static let searchSeconds: TimeInterval = 10

  /// Ein eingehängtes Volume (für Prüfungen ersetzbar).
  public struct Volume: Sendable { public var name: String; public var path: String; public var isLocal: Bool
    public init(name: String, path: String, isLocal: Bool) { self.name = name; self.path = path; self.isLocal = isLocal }
  }

  public static func mountedVolumes() -> [Volume] {
    let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeNameKey]
    let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
    return urls.map { url in
      let v = try? url.resourceValues(forKeys: Set(keys))
      return Volume(name: v?.volumeName ?? url.lastPathComponent, path: url.path, isLocal: v?.volumeIsLocal ?? true)
    }
  }

  /// Verbundene Netzlaufwerke (nicht lokal, nicht der Startvolume).
  public static func drives(_ volumes: [Volume]) -> [NetworkDrive] {
    volumes.filter { !$0.isLocal && $0.path != "/" }.map { NetworkDrive(name: $0.name, path: $0.path) }
  }

  /// Liegt `path` (nach Auflösen von `..` und Verknüpfungen) in einem der Netzlaufwerke? Nur dort liest und sucht Lumi.
  public static func isInside(_ path: String, drives: [NetworkDrive]) -> Bool {
    let real = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    return drives.contains { d in
      let root = URL(fileURLWithPath: d.path).standardizedFileURL.resolvingSymlinksInPath().path
      return real == root || real.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
  }

  static func entry(_ url: URL, _ values: URLResourceValues) -> DriveEntry {
    DriveEntry(path: url.path, name: url.lastPathComponent, isFolder: values.isDirectory == true,
               modifiedAt: values.contentModificationDate.map(LocalTime.format), size: values.fileSize)
  }

  static let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]

  /// Inhalt eines Ordners: Ordner zuerst, dann nach Name; versteckte Einträge und Programmpakete bleiben weg.
  public static func list(_ path: String) -> [DriveEntry] {
    let url = URL(fileURLWithPath: path)
    let items = (try? FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let entries = items.prefix(maxEntries * 2).compactMap { u -> DriveEntry? in
      guard !u.lastPathComponent.hasSuffix(".app"), let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
      return entry(u, v)
    }
    let sorted = entries.sorted {
      $0.isFolder != $1.isFolder ? $0.isFolder
        : $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    return Array(sorted.prefix(maxEntries))
  }

  /// Suche nach Namen (jedes Wort muss vorkommen, Groß-/Kleinschreibung egal). Begrenzt in Treffern, Einträgen und Zeit,
  /// denn ein Netzlaufwerk kann langsam und riesig sein. Spotlight indiziert Netzlaufwerke nicht, daher kein Inhalt.
  public static func search(_ root: String, query: String, now: @Sendable () -> Date = { Date() }) -> [DriveEntry] {
    let terms = query.lowercased().split(whereSeparator: \.isWhitespace).prefix(5).map(String.init)
    guard !terms.isEmpty,
          let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys,
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else { return [] }
    let deadline = now().addingTimeInterval(searchSeconds)
    var hits: [DriveEntry] = []
    var visited = 0
    while let u = walker.nextObject() as? URL {
      visited += 1
      if visited > maxVisited || now() > deadline || hits.count >= maxHits { break }
      let name = u.lastPathComponent.lowercased()
      guard terms.allSatisfy({ name.contains($0) }), let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
      hits.append(entry(u, v))
    }
    return hits
  }
}
