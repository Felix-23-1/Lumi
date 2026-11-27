// Die stdio-Schleife von lumi-mcp. Gemeinsam genutzt vom eigenen Programm (TabyMCP, für die Entwicklung) und vom
// App-Programm selbst: in der App ist lumi-mcp nur ein Verweis auf Taby, damit die Matrix-Bibliothek nur einmal im
// Bundle liegt.
import Foundation

public enum MCPStdioServer {
  /// Läuft, bis stdin endet, und beendet den Prozess.
  public static func run(arguments: [String]) -> Never {
    let backend = MCPBridgeClient(socketPath: socketPath(arguments))
    while let line = readLine(strippingNewline: true) {
      let message = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !message.isEmpty else { continue }
      if let response = MCPProtocol.handle(message, backend: backend) {
        FileHandle.standardOutput.write(Data((response + "\n").utf8))
      }
    }
    exit(0)
  }

  /// `--socket PFAD` oder `--socket=PFAD`, sonst der Standardpfad.
  public static func socketPath(_ args: [String]) -> String {
    var i = 1
    while i < args.count {
      let arg = args[i]
      if arg == "--socket", i + 1 < args.count { return args[i + 1] }
      if arg.hasPrefix("--socket=") { return String(arg.dropFirst("--socket=".count)) }
      i += 1
    }
    return MCPPaths.defaultSocketPath
  }

  /// Gestartet über den Verweis `lumi-mcp` (Name des aufgerufenen Programms).
  public static func invokedAsMCP(_ args: [String]) -> Bool {
    args.first.map { URL(fileURLWithPath: $0).lastPathComponent == "lumi-mcp" } ?? false
  }
}
