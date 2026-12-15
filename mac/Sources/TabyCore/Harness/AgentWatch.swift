// Wächter für Agentenläufe: Stillstand (keine Ausgabezeile seit N Minuten) und Plattenverbrauch (Wachstum des Arbeitsordners).
// Reine Regeln mit übergebener Zeit; das Messen und Anhalten übernimmt `CoreServices+Harness`.
import Foundation

public struct AgentWatch: Sendable, Equatable {
  /// Keine Zeile seit so vielen Minuten = hängt (Wartezeit auf eine Freigabekarte zählt nicht, das prüft der Aufrufer).
  public var stallMinutes: Int
  /// Höchstens so viel darf der Arbeitsordner während eines Laufs wachsen.
  public var maxGrowthBytes: Int64
  /// Abstand der Plattenmessung (nach der Uhr).
  public var diskCheckSeconds: Double
  /// Takt der Wächter-Schleife in Nanosekunden (echtes Warten; Prüfungen verkürzen es).
  public var tickNanos: UInt64

  public static let standard = AgentWatch(stallMinutes: 15, maxGrowthBytes: 2 << 30, diskCheckSeconds: 30, tickNanos: 10_000_000_000)

  public init(stallMinutes: Int, maxGrowthBytes: Int64, diskCheckSeconds: Double, tickNanos: UInt64) {
    self.stallMinutes = stallMinutes; self.maxGrowthBytes = maxGrowthBytes
    self.diskCheckSeconds = diskCheckSeconds; self.tickNanos = tickNanos
  }

  /// Text für den Lauf, wenn der Stillstand zu lang ist; sonst nil.
  public func stallReason(lastActivity: Date, now: Date) -> String? {
    guard stallMinutes > 0, now.timeIntervalSince(lastActivity) >= Double(stallMinutes) * 60 else { return nil }
    return "Keine Ausgabe seit \(stallMinutes) Min. Lumi hat den Agenten angehalten."
  }

  public func diskReason(growth: Int64) -> String? {
    guard maxGrowthBytes > 0, growth > maxGrowthBytes else { return nil }
    let gb = Double(growth) / Double(1 << 30)
    return "Der Arbeitsordner ist um \(String(format: "%.1f", gb).replacingOccurrences(of: ".", with: ",")) GB gewachsen. Lumi hat den Agenten angehalten."
  }

  /// Belegter Platz unter `path` in Byte (ohne Verknüpfungen zu folgen). Bricht nach `maxEntries` Einträgen ab, damit riesige Bäume den Takt nicht sprengen.
  public static func folderBytes(_ path: String, maxEntries: Int = 300_000) -> Int64 {
    let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
    guard let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys) else { return 0 }
    var total: Int64 = 0, seen = 0
    for case let url as URL in walker {
      seen += 1
      if seen > maxEntries { break }
      guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
      total += Int64(v.totalFileAllocatedSize ?? 0)
    }
    return total
  }
}
