// Ablage für Prüf-Dateien: folgt TMPDIR (auf dieser VM /Volumes/New), weil
// FileManager.temporaryDirectory auf macOS TMPDIR übergeht und die knappe Startplatte füllt.
import Foundation

public enum CheckTemp {
  public static var root: URL {
    if let t = ProcessInfo.processInfo.environment["TMPDIR"], !t.isEmpty {
      return URL(fileURLWithPath: t, isDirectory: true)
    }
    return FileManager.default.temporaryDirectory
  }
}
