// Der Prozess hinter einem Agentenlauf. Das Protokoll trennt Lumi vom echten Programm, damit Prüfungen
// eine Attrappe nehmen; `SystemAgentProcess` startet wirklich `claude`.
import Darwin
import Foundation

public protocol AgentProcess: AnyObject, Sendable {
  /// Zeilen der Standardausgabe; endet mit dem Prozess.
  var lines: AsyncStream<String> { get }
  /// Wartet auf das Ende; liefert Exit-Status und den (gekürzten) Fehlerkanal.
  func wait() async -> (status: Int32, stderr: String)
  func terminate()
}

public typealias AgentProcessFactory = @Sendable (_ executable: String, _ arguments: [String], _ directory: String,
                                          _ setEnv: [String: String], _ removeEnv: [String]) throws -> AgentProcess

/// Findet das Programm `claude` auf diesem Mac (bekannte Orte, sonst über die Anmelde-Shell).
public enum HarnessLocator {
  static let candidates = ["~/.local/bin/claude", "~/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

  static func claudePath(
    isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
    shell: () -> String? = {
      guard let r = try? ModProcess.run("/bin/zsh", ["-lc", "command -v claude"], timeout: 5), r.status == 0 else { return nil }
      return r.stdout.split(whereSeparator: \.isNewline).first.map(String.init)
    }
  ) -> String? {
    for c in candidates {
      let path = (c as NSString).expandingTildeInPath
      if isExecutable(path) { return path }
    }
    if let found = shell()?.trimmingCharacters(in: .whitespacesAndNewlines), found.hasPrefix("/"), isExecutable(found) { return found }
    if let bundled = desktopBundled(), isExecutable(bundled) { return bundled }
    return nil
  }

  /// Claude Code, das die Claude-Desktop-App mitbringt (keine eigene Installation nötig):
  /// `~/Library/Application Support/Claude/claude-code/<Version>/<Kennung>/claude.app/Contents/MacOS/claude`, neueste Version.
  static func desktopBundled(root: String = ("~/Library/Application Support/Claude/claude-code" as NSString).expandingTildeInPath,
                             list: (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }) -> String? {
    func newer(_ a: String, _ b: String) -> Bool {
      let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
      for i in 0..<max(x.count, y.count) where (i < x.count ? x[i] : 0) != (i < y.count ? y[i] : 0) {
        return (i < x.count ? x[i] : 0) > (i < y.count ? y[i] : 0)
      }
      return false
    }
    for version in list(root).filter({ $0.first?.isNumber == true }).sorted(by: newer) {
      for build in list(root + "/" + version) where !build.hasPrefix(".") {
        return root + "/" + version + "/" + build + "/claude.app/Contents/MacOS/claude"
      }
    }
    return nil
  }
}

public final class SystemAgentProcess: AgentProcess, @unchecked Sendable {
  private var spawned: SpawnedProcess?
  private let lock = NSLock()
  private var exitStatus: Int32?
  private var waiter: CheckedContinuation<Void, Never>?
  private var errText = ""
  public let lines: AsyncStream<String>

  /// Grenzen für den Agenten und alles, was er startet: keine einzelne Datei über 4 GB, höchstens 4096 offene Dateien.
  /// Prozesse und CPU bleiben ohne Grenze (auf macOS zählt RLIMIT_NPROC alle Prozesse des Benutzers; Handtest H8).
  public static let defaultLimits = SpawnedProcess.Limits(fileBytes: 4 << 30, openFiles: 4096)

  public init(executable: String, arguments: [String], directory: String,
              setEnv: [String: String] = [:], removeEnv: [String] = [],
              limits: SpawnedProcess.Limits = SystemAgentProcess.defaultLimits) throws {
    let out = Pipe(), err = Pipe()
    var cont: AsyncStream<String>.Continuation!
    lines = AsyncStream { cont = $0 }
    let continuation = cont!
    // Beide Kanäle laufen über Sperren, weil der Leser und das Prozessende auf verschiedenen Fäden arbeiten.
    let outLock = NSLock()
    var buffer = Data()
    func feedOut(_ chunk: Data, final: Bool = false) {
      outLock.lock(); defer { outLock.unlock() }
      buffer.append(chunk)
      while let nl = buffer.firstIndex(of: 0x0A) {
        let line = buffer[buffer.startIndex..<nl]
        buffer.removeSubrange(buffer.startIndex...nl)
        if let s = String(data: line, encoding: .utf8) { continuation.yield(s) }
      }
      if final, !buffer.isEmpty {
        if let s = String(data: buffer, encoding: .utf8) { continuation.yield(s) }
        buffer.removeAll()
      }
    }
    func feedErr(_ chunk: Data) {
      guard !chunk.isEmpty, let s = String(data: chunk, encoding: .utf8) else { return }
      lock.lock(); if errText.count < 4000 { errText += s }; lock.unlock()
    }
    out.fileHandleForReading.readabilityHandler = { h in
      let chunk = h.availableData
      if !chunk.isEmpty { feedOut(chunk) }
    }
    err.fileHandleForReading.readabilityHandler = { h in feedErr(h.availableData) }
    let exitHandler: @Sendable (Int32) -> Void = { [weak self] code in
      // Handler abschalten und den Rest lesen, der beim Ende noch in den Rohren liegt (sonst gehen letzte Zeilen und Fehlertext verloren).
      // Nicht blockierend: ein Enkel-Prozess kann die Rohre noch offen halten.
      out.fileHandleForReading.readabilityHandler = nil
      err.fileHandleForReading.readabilityHandler = nil
      feedOut(Self.drain(out.fileHandleForReading.fileDescriptor), final: true)
      feedErr(Self.drain(err.fileHandleForReading.fileDescriptor))
      continuation.finish()
      guard let self else { return }
      self.lock.lock()
      self.exitStatus = code
      let w = self.waiter; self.waiter = nil
      self.lock.unlock()
      w?.resume()
    }
    let env = Self.childEnvironment(parent: ProcessInfo.processInfo.environment, setEnv: setEnv, removeEnv: removeEnv)
    let child = try SpawnedProcess(executable: executable, arguments: arguments, directory: directory, environment: env,
                                   stdin: nil, stdout: out.fileHandleForWriting.fileDescriptor, stderr: err.fileHandleForWriting.fileDescriptor,
                                   limits: limits, onExit: exitHandler)
    spawned = child
    // Schreibenden Enden gehören jetzt dem Kind; sonst käme nie ein Dateiende.
    try? out.fileHandleForWriting.close()
    try? err.fileHandleForWriting.close()
  }

  /// Liest, was gerade in der Rohre liegt, ohne auf weitere Daten zu warten.
  static func drain(_ fd: Int32) -> Data {
    let flags = fcntl(fd, F_GETFL)
    _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
    var all = Data()
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
      let n = read(fd, &buf, buf.count)
      if n <= 0 { break }
      all.append(buf, count: n)
    }
    return all
  }

  /// Namen, die vom Elternprozess durchgehen. Alles andere (z. B. GITHUB_TOKEN, AWS_*) bleibt draußen; sandboxte Befehle erben diese Umgebung.
  static let inheritedNames: Set<String> = ["HOME", "USER", "LOGNAME", "SHELL", "LANG", "LC_ALL", "LC_CTYPE", "TMPDIR",
                                            "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "no_proxy",
                                            "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS", "CLAUDE_CONFIG_DIR"]
  static let inheritedPrefixes = ["ANTHROPIC_", "CLAUDE_CODE_"]

  static func childEnvironment(parent: [String: String], setEnv: [String: String], removeEnv: [String]) -> [String: String] {
    var env = parent.filter { k, _ in inheritedNames.contains(k) || inheritedPrefixes.contains { k.hasPrefix($0) } }
    env["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", (("~/.local/bin") as NSString).expandingTildeInPath, parent["PATH"] ?? "/usr/bin:/bin"]
      .joined(separator: ":")
    env["TERM"] = "dumb"
    for name in removeEnv { env[name] = nil }
    for (name, value) in setEnv { env[name] = value }
    return env
  }

  public func wait() async -> (status: Int32, stderr: String) {
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
      lock.lock()
      if exitStatus != nil { lock.unlock(); c.resume() } else { waiter = c; lock.unlock() }
    }
    lock.lock(); defer { lock.unlock() }
    return (exitStatus ?? -1, String(errText.suffix(600)))
  }

  /// SIGTERM an die ganze Prozessgruppe, nach 3 s SIGKILL (auch für Enkel-Prozesse).
  public func terminate() { spawned?.terminate(grace: 3) }
}
