// Gemeinsamer Starter für Kindprozesse (Agent, MCP-Server, Mods): eigene Prozessgruppe, Grenzen für Dateien/CPU/Prozesse,
// schlanke Signale. Stopp trifft die ganze Gruppe (`killpg`): erst SIGTERM, nach der Frist SIGKILL.
import Darwin
import Foundation

public final class SpawnedProcess: @unchecked Sendable {
  /// Grenzen (`setrlimit`) für den Kindprozess und alles, was er startet. nil = nicht setzen.
  public struct Limits: Equatable, Sendable {
    public var cpuSeconds: Int?
    /// Größte einzelne Datei in Byte (RLIMIT_FSIZE; bei Überschreiten endet der Schreiber mit SIGXFSZ).
    public var fileBytes: Int?
    public var openFiles: Int?
    /// Achtung: auf macOS zählt das Limit alle Prozesse des Benutzers, nicht nur die Gruppe.
    public var processes: Int?
    public init(cpuSeconds: Int? = nil, fileBytes: Int? = nil, openFiles: Int? = nil, processes: Int? = nil) {
      self.cpuSeconds = cpuSeconds; self.fileBytes = fileBytes; self.openFiles = openFiles; self.processes = processes
    }
    var isEmpty: Bool { self == Limits() }

    /// Shell-Anfang, der die Grenzen setzt (`ulimit -f` zählt auf diesem System in 1024-Byte-Blöcken; der Check fängt eine Abweichung).
    var shellPrefix: String {
      var parts: [String] = []
      if let c = cpuSeconds { parts.append("ulimit -t \(max(1, c))") }
      if let f = fileBytes { parts.append("ulimit -f \(max(1, (f + 1023) / 1024))") }
      if let n = openFiles { parts.append("ulimit -n \(max(8, n))") }
      if let p = processes { parts.append("ulimit -u \(max(1, p))") }
      return parts.map { $0 + " || exit 126" }.joined(separator: "; ")
    }
  }

  public let pid: pid_t
  private let lock = NSLock()
  private let exited = DispatchSemaphore(value: 0)
  private var status: Int32?
  private var groupGone = false
  private let onExit: (@Sendable (Int32) -> Void)?

  private static let liveLock = NSLock()
  private static var live: [pid_t: SpawnedProcess] = [:]

  /// `stdin`/`stdout`/`stderr`: Dateikennungen des Aufrufers; nil = /dev/null. Alle anderen Kennungen erbt das Kind nicht.
  public init(executable: String, arguments: [String], directory: String?, environment: [String: String],
              stdin: Int32?, stdout: Int32?, stderr: Int32?, limits: Limits = Limits(),
              onExit: (@Sendable (Int32) -> Void)? = nil) throws {
    var path = executable, args = arguments
    if !limits.isEmpty {
      // Grenzen setzen und dann `exec`: gleiche PID, kein Zwischenprozess.
      path = "/bin/sh"
      args = ["-c", limits.shellPrefix + "; exec \"$0\" \"$@\"", executable] + arguments
    }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    for (target, source) in [(0, stdin), (1, stdout), (2, stderr)] as [(Int32, Int32?)] {
      if let source { posix_spawn_file_actions_adddup2(&actions, source, target) }
      else { posix_spawn_file_actions_addopen(&actions, target, "/dev/null", target == 0 ? O_RDONLY : O_WRONLY, 0) }
    }
    if let directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var all = sigset_t(), none = sigset_t()
    sigfillset(&all); sigemptyset(&none)
    posix_spawnattr_setsigdefault(&attr, &all)   // SIGPIPE & Co. nicht „ignoriert“ vererben
    posix_spawnattr_setsigmask(&attr, &none)
    posix_spawnattr_setpgroup(&attr, 0)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))

    let argv = ([path] + args).map { strdup($0) } + [nil]
    let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
    var child: pid_t = 0
    let rc = posix_spawn(&child, path, &actions, &attr, argv, envp)
    guard rc == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(rc)) }
    pid = child
    self.onExit = onExit
    Self.liveLock.withLock { Self.live[child] = self }
    Thread.detachNewThread { [self] in self.reap() }
  }

  private func reap() {
    var st: Int32 = 0
    while waitpid(pid, &st, 0) < 0 && errno == EINTR {}
    let low = st & 0x7f
    let code = low == 0 ? (st >> 8) & 0xff : 128 + low
    lock.withLock { status = code }
    Self.liveLock.withLock { _ = Self.live.removeValue(forKey: pid) }
    onExit?(code)
    exited.signal()
  }

  public var isRunning: Bool { lock.withLock { status == nil } }
  public var exitStatus: Int32? { lock.withLock { status } }

  /// Blockiert bis zum Ende des Anführers; liefert den Status (bei Signal 128 + Nummer).
  @discardableResult public func waitUntilExit() -> Int32 {
    exited.wait(); exited.signal()
    return exitStatus ?? -1
  }

  /// Ob noch ein Prozess der Gruppe lebt (auch wenn der Anführer schon weg ist).
  public var groupAlive: Bool { lock.withLock { !groupGone } && killpg(pid, 0) == 0 }

  /// SIGTERM an die ganze Gruppe; nach `grace` Sekunden SIGKILL, falls noch jemand lebt. Gibt sofort zurück.
  public func terminate(grace: TimeInterval = 3) {
    guard signalGroup(SIGTERM) else { return }
    DispatchQueue.global().asyncAfter(deadline: .now() + grace) { [self] in _ = signalGroup(SIGKILL) }
  }

  public func killNow() { _ = signalGroup(SIGKILL) }

  private func signalGroup(_ sig: Int32) -> Bool {
    if lock.withLock({ groupGone }) { return false }
    if killpg(pid, sig) == 0 { return true }
    if errno == ESRCH { lock.withLock { groupGone = true } }
    return false
  }

  /// Alle laufenden Gruppen anhalten (Lumi beendet sich): SIGTERM, bis `grace` warten, dann SIGKILL. Blockiert höchstens `grace`.
  public static func terminateAll(grace: TimeInterval = 1) {
    let all = liveLock.withLock { Array(live.values) }
    all.forEach { _ = $0.signalGroup(SIGTERM) }
    let end = Date().addingTimeInterval(grace)
    while Date() < end, all.contains(where: { $0.groupAlive }) { usleep(20_000) }
    all.forEach { _ = $0.signalGroup(SIGKILL) }
  }

  public static var liveCount: Int { liveLock.withLock { live.count } }
}
