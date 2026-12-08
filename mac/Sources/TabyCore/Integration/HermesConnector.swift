// Hermes (Agent von Nous Research) mit Lumi verbinden: der Eintrag `lumi` unter `mcp_servers` in config.yaml.
// Kein YAML-Parser: nur der Block `lumi:` wird zeilenweise ersetzt, eingefügt oder entfernt. Der Rest der Datei bleibt unverändert.
import Foundation

public enum HermesConnector {
  public enum Failure: Error, Equatable, LocalizedError {
    /// `mcp_servers:` steht als Inline-Liste (`{a: 1}`), die wir nicht zeilenweise ändern.
    case inlineMcpServers
    case io(String)
    public var errorDescription: String? {
      switch self {
      case .inlineMcpServers: "„mcp_servers“ steht in config.yaml in einer Zeile. Bitte dort von Hand eintragen."
      case .io(let m): m
      }
    }
  }

  public struct Detection: Equatable, Sendable {
    /// Pfad der config.yaml (auch wenn es sie noch nicht gibt, sobald Hermes erkannt ist); nil = Hermes nicht gefunden.
    public var configPath: String?
    public var configExists: Bool
    public var binaryPath: String?
    public var found: Bool { configPath != nil || binaryPath != nil }
    public init(configPath: String?, configExists: Bool, binaryPath: String?) {
      self.configPath = configPath; self.configExists = configExists; self.binaryPath = binaryPath
    }
  }

  /// Hermes erkennen: `HERMES_HOME` oder `~/.hermes/config.yaml`; Programm in `~/.local/bin` oder im PATH.
  public static func detect(env: [String: String] = ProcessInfo.processInfo.environment,
                            home: String = NSHomeDirectory(),
                            exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Detection {
    var homes: [String] = []
    if let h = env["HERMES_HOME"], !h.isEmpty { homes.append(h) }
    homes.append(home + "/.hermes")
    let configHome = homes.first { exists($0 + "/config.yaml") }
    var binary: String?
    let dirs = [home + "/.local/bin"] + (env["PATH"] ?? "").split(separator: ":").map(String.init)
    for dir in dirs where binary == nil && exists(dir + "/hermes") { binary = dir + "/hermes" }
    if let configHome {
      return Detection(configPath: configHome + "/config.yaml", configExists: true, binaryPath: binary)
    }
    // Programm da, aber noch keine Datei: dort anlegen, wo Hermes sie erwartet.
    return Detection(configPath: binary == nil ? nil : (homes.first ?? home + "/.hermes") + "/config.yaml",
                     configExists: false, binaryPath: binary)
  }

  /// Werkzeuge, die „nur lesen“ erlauben (nur lesende Werkzeuge, die lumi-mcp anbietet).
  public static var readOnlyTools: [String] {
    // Nur nachsehen: der Lesemodus der Aufträge erlaubt auch add_task/add_note, hier nicht.
    TabyMCPHost.allowed.filter { ["get_", "list_", "search_", "find_"].contains(where: $0.hasPrefix) }
  }

  // MARK: Zeilenbearbeitung

  private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
  private static func isBlankOrComment(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    return t.isEmpty || t.hasPrefix("#")
  }

  private static func quoted(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  /// Der Block `lumi:` mit Einrückung `base` (Einrückung der Einträge unter `mcp_servers`).
  public static func lumiBlock(command: String, readOnly: Bool, base: Int = 2) -> [String] {
    let a = String(repeating: " ", count: base), b = String(repeating: " ", count: base * 2)
    var lines = [a + "lumi:", b + "command: " + quoted(command), b + "args: []", b + "enabled: true", b + "timeout: 60"]
    if readOnly {
      lines += [b + "tools:", b + "  include: [" + readOnlyTools.joined(separator: ", ") + "]"]
    }
    return lines
  }

  /// `lumi:`, `"lumi":` oder `'lumi':`.
  private static func isLumiKey(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    return t.hasPrefix("lumi:") || t.hasPrefix("\"lumi\":") || t.hasPrefix("'lumi':")
  }

  /// CRLF-Dateien werden intern mit LF bearbeitet und danach wieder mit CRLF geschrieben.
  private static func lf(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "\n") }
  private static func edit(_ yaml: String, _ f: (String) throws -> String) rethrows -> String {
    guard yaml.contains("\r\n") else { return try f(yaml) }
    return try f(lf(yaml)).replacingOccurrences(of: "\n", with: "\r\n")
  }

  private struct Layout {
    var header: Int
    /// Zeilen des Abschnitts (ohne Kopfzeile), bis zur letzten Inhaltszeile.
    var end: Int
    var childIndent: Int
    var lumi: Range<Int>?
  }

  /// Sucht `mcp_servers:` (Spalte 0) und darin den Block `lumi:`.
  private static func layout(_ lines: [String]) throws -> Layout? {
    guard let header = lines.firstIndex(where: { $0.hasPrefix("mcp_servers:") }) else { return nil }
    var rest = String(lines[header].dropFirst("mcp_servers:".count)).trimmingCharacters(in: .whitespaces)
    if let hash = rest.firstIndex(of: "#"), rest.hasPrefix("#") || rest[rest.index(before: hash)] == " " {
      rest = String(rest[..<hash]).trimmingCharacters(in: .whitespaces)
    }
    if !rest.isEmpty, rest != "{}", rest != "null", rest != "~" { throw Failure.inlineMcpServers }
    var end = header
    var childIndent: Int?
    var i = header + 1
    while i < lines.count {
      let line = lines[i]
      if !isBlankOrComment(line) {
        if indent(line) == 0 { break }
        childIndent = childIndent ?? indent(line)
        end = i
      }
      i += 1
    }
    let ci = childIndent ?? 2
    var lumi: Range<Int>?
    var j = header + 1
    while j <= end {
      let line = lines[j]
      if !isBlankOrComment(line), indent(line) == ci,
         isLumiKey(line) {
        var stop = j + 1
        var last = j
        while stop <= end {
          if !isBlankOrComment(lines[stop]) {
            if indent(lines[stop]) <= ci { break }
            last = stop
          }
          stop += 1
        }
        lumi = j..<(last + 1)
        break
      }
      j += 1
    }
    return Layout(header: header, end: end, childIndent: ci, lumi: lumi)
  }

  public static func isConnected(_ yaml: String) -> Bool {
    ((try? layout(lf(yaml).components(separatedBy: "\n")))?.lumi) != nil
  }

  /// „Nur lesen“ gesetzt? (Der Block enthält `tools:`.)
  public static func isReadOnly(_ yaml: String) -> Bool {
    let lines = lf(yaml).components(separatedBy: "\n")
    guard let l = (try? layout(lines)) ?? nil, let r = l.lumi else { return false }
    return lines[r].contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("include:") }
  }

  /// Setzt den Block `lumi` (ersetzt oder fügt ein; hängt `mcp_servers:` an, wenn es fehlt).
  public static func connect(_ yaml: String, command: String, readOnly: Bool) throws -> String {
    try edit(yaml) { try connectLF($0, command: command, readOnly: readOnly) }
  }

  private static func connectLF(_ yaml: String, command: String, readOnly: Bool) throws -> String {
    var lines = yaml.components(separatedBy: "\n")
    guard let l = try layout(lines) else {
      if lines.last == "" { lines.removeLast() }
      if !lines.isEmpty { lines.append("") }
      lines += ["mcp_servers:"] + lumiBlock(command: command, readOnly: readOnly)
      return lines.joined(separator: "\n") + "\n"
    }
    let block = lumiBlock(command: command, readOnly: readOnly, base: l.childIndent)
    if let r = l.lumi {
      lines.replaceSubrange(r, with: block)
    } else {
      lines.insert(contentsOf: block, at: l.end + 1)
      // `mcp_servers: {}  # Kommentar` wird zu `mcp_servers:  # Kommentar`.
      let h = lines[l.header]
      let rest = h.dropFirst("mcp_servers:".count)
      if let hash = rest.firstIndex(of: "#") {
        lines[l.header] = "mcp_servers:  " + rest[hash...]
      } else { lines[l.header] = "mcp_servers:" }
    }
    return lines.joined(separator: "\n")
  }

  /// Die Zeilen des Blocks `lumi` (zum Anzeigen vor dem Entfernen); leer, wenn es ihn nicht gibt.
  public static func lumiBlockLines(_ yaml: String) -> [String] {
    let lines = lf(yaml).components(separatedBy: "\n")
    guard let l = (try? layout(lines)) ?? nil, let r = l.lumi else { return [] }
    return Array(lines[r])
  }

  /// Hermes auf einem anderen Rechner (VM): Eintrag für dessen config.yaml mit Lumis MCP über HTTP (Tailscale).
  /// Format laut Hermes-Doku (MCP, „url“ + „headers“). `token` nil = als Platzhalter (für die Anzeige).
  public static func remoteBlock(ip: String, port: Int, token: String?, readOnly: Bool, url: String? = nil) -> String {
    var lines = [
      // Nur der Block `lumi:`. Hermes' config.yaml hat `mcp_servers:` meist schon; ein zweites erzeugt
      // einen doppelten Schlüssel, und dann zählt nur einer der beiden Blöcke.
      "  lumi:", "    url: " + quoted(url ?? "http://\(ip):\(port)/mcp"), "    headers:",
      "      Authorization: " + quoted("Bearer " + (token ?? "••••")),
      "    enabled: true", "    timeout: 60",
    ]
    if readOnly { lines += ["    tools:", "      include: [" + readOnlyTools.joined(separator: ", ") + "]"] }
    return lines.joined(separator: "\n") + "\n"
  }

  /// Entfernt nur den Block `lumi`; ohne ihn bleibt der Text gleich.
  public static func disconnect(_ yaml: String) -> String { edit(yaml) { disconnectLF($0) } }

  private static func disconnectLF(_ yaml: String) -> String {
    var lines = yaml.components(separatedBy: "\n")
    guard let l = (try? layout(lines)) ?? nil, let r = l.lumi else { return yaml }
    lines.removeSubrange(r)
    return lines.joined(separator: "\n")
  }

  // MARK: Dateien

  public static func backupPath(_ configPath: String) -> String { configPath + ".lumi-bak" }

  /// Liest, ändert, sichert (`config.yaml.lumi-bak`) und schreibt atomar. Ohne Änderung wird nichts geschrieben.
  public static func apply(configPath inputPath: String, _ edit: (String) throws -> String) throws {
    let fm = FileManager.default
    // Symlink: das Ziel beschreiben, den Link nicht ersetzen.
    let configPath = (inputPath as NSString).resolvingSymlinksInPath
    let old = fm.fileExists(atPath: configPath) ? try String(contentsOfFile: configPath, encoding: .utf8) : ""
    let new = try edit(old)
    guard new != old else { return }
    do {
      try fm.createDirectory(atPath: (configPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      let attrs = try? fm.attributesOfItem(atPath: configPath)
      let perms = attrs?[.posixPermissions]
      let bak = backupPath(configPath)
      // Das Original bleibt erhalten: nur sichern, wenn noch keine Sicherung da ist.
      if fm.fileExists(atPath: configPath), !fm.fileExists(atPath: bak) {
        try Data(old.utf8).write(to: URL(fileURLWithPath: bak), options: .atomic)
        if let perms { try? fm.setAttributes([.posixPermissions: perms], ofItemAtPath: bak) }
      }
      try Data(new.utf8).write(to: URL(fileURLWithPath: configPath), options: .atomic)
      if let perms { try? fm.setAttributes([.posixPermissions: perms], ofItemAtPath: configPath) }
    } catch {
      throw Failure.io("config.yaml konnte nicht geschrieben werden: \(error.localizedDescription)")
    }
  }

  public static func connect(configPath: String, command: String, readOnly: Bool) throws {
    try apply(configPath: configPath) { try connect($0, command: command, readOnly: readOnly) }
  }

  public static func disconnect(configPath: String) throws {
    try apply(configPath: configPath) { disconnect($0) }
  }

  public static func status(configPath: String?) -> (connected: Bool, readOnly: Bool) {
    guard let configPath, let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return (false, false) }
    return (isConnected(text), isReadOnly(text))
  }

  // MARK: Test

  public struct TestResult: Equatable, Sendable {
    public var output: String
    /// nil = Zeitlimit erreicht.
    public var exitCode: Int32?
  }

  /// `hermes mcp test lumi` mit Zeitlimit (Standard 20 s).
  public static func test(binary: String, timeout: TimeInterval = 20) async -> TestResult {
    await withCheckedContinuation { cont in
      DispatchQueue.global().async {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = ["mcp", "test", "lumi"]
        p.standardOutput = pipe
        p.standardError = pipe
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = NSHomeDirectory() + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch {
          cont.resume(returning: TestResult(output: "Hermes ließ sich nicht starten: \(error.localizedDescription)", exitCode: -1))
          return
        }
        let reader = DispatchQueue(label: "hermes.test.read")
        let box = OutputBox()
        reader.async { box.set(pipe.fileHandleForReading.readDataToEndOfFile()) }
        let timedOut = done.wait(timeout: .now() + timeout) == .timedOut
        if timedOut { p.terminate() }
        reader.sync {}
        let text = String(decoding: box.get(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        cont.resume(returning: TestResult(output: String(text.suffix(2000)), exitCode: timedOut ? nil : p.terminationStatus))
      }
    }
  }

  private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ d: Data) { lock.withLock { data = d } }
    func get() -> Data { lock.withLock { data } }
  }
}
