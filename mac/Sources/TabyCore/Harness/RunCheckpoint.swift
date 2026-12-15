// Sicherungspunkt vor einem Agentenlauf: ein getrenntes Git-Verzeichnis (`--git-dir` unter Application Support, nie im Projekt)
// hält eine Momentaufnahme des Arbeitsordners. Das `.git` des Projekts wird nicht angefasst, der Agent kommt nicht an den Sicherungs-Git.
// Nach dem Lauf liefert derselbe Git die Liste der geänderten Dateien und setzt auf Wunsch zurück. Geheimnisse, große Dateien und
// Abhängigkeitsordner kommen nicht hinein. Scheitert die Sicherung, liefert `create` einen Fehler-Ergebnistyp, den die Oberfläche fragen kann.
import Darwin
import Foundation

public struct RunCheckpoint: Equatable, Sendable {
  public var runId: String
  /// Aufgelöster Pfad des Arbeitsordners.
  public var project: String
  public var commit: String
  /// Lokale Zeit der Sicherung.
  public var createdAt: String
  public var fileCount: Int
  /// Dateien über der Größengrenze (relativ), nicht gesichert.
  public var skippedLarge: [String]
  /// Zahl der Geheimnis-Dateien, die absichtlich nicht gesichert wurden (nie die Namen).
  public var skippedSecrets: Int
}

/// Der Stand vor einem Zurücksetzen (zweiter Sicherungspunkt) samt den Dateien, die es berührt hat.
public struct RestoreUndo: Equatable, Sendable {
  public var runId: String
  public var project: String
  public var commit: String
  public var changes: [FileChange]
}

public struct CheckpointFailure: Equatable, Sendable, Error {
  public enum Reason: String, Sendable { case gitMissing, tooLarge, tooSlow, gitFailed }
  public var reason: Reason
  /// Deutscher Text für die Oberfläche („Ohne Sicherung weitermachen?“).
  public var message: String
}

public enum CheckpointOutcome: Equatable, Sendable {
  case created(RunCheckpoint)
  case failed(CheckpointFailure)
}

public struct FileChange: Equatable, Sendable {
  public enum Kind: String, Sendable { case added, modified, deleted }
  public var path: String
  public var kind: Kind
}

public struct CheckpointLimits: Sendable, Equatable {
  public var maxFileBytes: Int64
  public var maxTotalBytes: Int64
  public var maxFiles: Int
  /// Gesamtbudget nach der injizierten Uhr (Zählen, Sichern).
  public var maxSeconds: Double
  /// Harte Grenze je Git-Aufruf (echtes Warten, nur wenn Git hängt).
  public var gitTimeout: TimeInterval
  public static let standard = CheckpointLimits(maxFileBytes: 10 << 20, maxTotalBytes: 1 << 30, maxFiles: 50_000, maxSeconds: 60, gitTimeout: 120)
  public init(maxFileBytes: Int64, maxTotalBytes: Int64, maxFiles: Int, maxSeconds: Double, gitTimeout: TimeInterval) {
    self.maxFileBytes = maxFileBytes; self.maxTotalBytes = maxTotalBytes; self.maxFiles = maxFiles
    self.maxSeconds = maxSeconds; self.gitTimeout = gitTimeout
  }
}

/// Dateien, die nie in eine Sicherung gehören (auch wenn das Projekt sie per `.gitignore` freigibt).
enum CheckpointSecrets {
  static let names: Set<String> = [".npmrc", ".netrc", ".pypirc", ".git-credentials", "credentials", "credentials.json", "secrets.json", "secrets.yml", "secrets.yaml"]
  static let extensions: Set<String> = ["pem", "key", "p12", "pfx", "keystore", "jks", "secret"]
  static let folders: Set<String> = [".ssh", ".aws", ".gnupg", ".kube", ".docker"]
  static let safeSuffixes = [".example", ".sample", ".template", ".dist"]

  static func isSecret(_ path: String) -> Bool {
    let parts = path.split(separator: "/").map { $0.lowercased() }
    guard let name = parts.last else { return false }
    if parts.dropLast().contains(where: { folders.contains($0) }) { return true }
    if name == ".env" || (name.hasPrefix(".env.") && !safeSuffixes.contains { name.hasSuffix($0) }) { return true }
    if names.contains(name) { return true }
    if ["id_rsa", "id_ed25519", "id_ecdsa", "id_dsa"].contains(where: { name.hasPrefix($0) }) { return true }
    if let dot = name.lastIndex(of: "."), extensions.contains(String(name[name.index(after: dot)...])) { return true }
    return false
  }

  /// Zusätzlich für Git (schneller: Git steigt gar nicht erst ein).
  static let excludeFile = """
  .env
  .env.*
  !.env.example
  !.env.sample
  !.env.template
  *.pem
  *.key
  *.p12
  *.pfx
  *.keystore
  .ssh/
  .aws/
  .gnupg/
  node_modules/
  .build/
  DerivedData/
  .venv/
  venv/
  __pycache__/
  Pods/
  .gradle/
  .DS_Store

  """
}

public final class CheckpointStore: @unchecked Sendable {
  public let root: URL
  private let gitPath: @Sendable () -> String?
  private let clock: Clock
  private let limits: CheckpointLimits

  /// `root`: Ordner der Sicherungs-Git-Verzeichnisse (ein Verzeichnis je Projekt).
  public init(root: URL, clock: Clock, limits: CheckpointLimits = .standard, git: (@Sendable () -> String?)? = nil) {
    self.root = root; self.clock = clock; self.limits = limits
    self.gitPath = git ?? { Self.locateGit() }
  }

  /// Git ohne Rückfrage-Dialog: `/usr/bin/git` ist ohne Entwicklerwerkzeuge nur ein Platzhalter, der einen Installationsdialog öffnet.
  public static func locateGit() -> String? {
    let fm = FileManager.default
    for p in ["/opt/homebrew/bin/git", "/usr/local/bin/git"] where fm.isExecutableFile(atPath: p) { return p }
    for p in ["/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"] where fm.isExecutableFile(atPath: p) { return p }
    return nil
  }

  /// Das Sicherungs-Git-Verzeichnis eines Projekts (Name aus dem Pfad, nie ein Pfad im Projekt).
  public func gitDir(for project: String) -> String {
    var h: UInt64 = 1469598103934665603
    for b in project.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
    let name = (project as NSString).lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    return root.appendingPathComponent("\(name.prefix(40))-\(String(h, radix: 16)).git", isDirectory: true).path
  }

  // MARK: Sichern

  public func create(project rawProject: String, runId: String) -> CheckpointOutcome {
    let project = URL(fileURLWithPath: rawProject).standardizedFileURL.resolvingSymlinksInPath().path
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: project, isDirectory: &isDir), isDir.boolValue else {
      return .failed(.init(reason: .gitFailed, message: "Der Arbeitsordner fehlt, Lumi kann keinen Sicherungspunkt anlegen."))
    }
    let started = clock.now()
    do {
      let staged = try stage(project, started: started)
      _ = try git(project, ["commit", "--allow-empty", "-q", "-m", "Lumi checkpoint \(runId)"])
      let commit = try git(project, ["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
      return .created(RunCheckpoint(runId: runId, project: project, commit: commit, createdAt: LocalTime.format(clock.now()),
                                    fileCount: staged.count, skippedLarge: staged.large, skippedSecrets: staged.secrets))
    } catch let f as CheckpointFailure {
      return .failed(f)
    } catch {
      return .failed(.init(reason: .gitFailed, message: "Der Sicherungspunkt konnte nicht angelegt werden."))
    }
  }

  // MARK: Unterschied und Zurücksetzen

  /// Dateien, die sich seit dem Sicherungspunkt geändert haben (neu, geändert, gelöscht), relativ zum Projekt, sortiert.
  public func changes(since cp: RunCheckpoint) -> Result<[FileChange], CheckpointFailure> {
    do { return .success(try changesThrowing(cp)) } catch let f as CheckpointFailure { return .failure(f) }
    catch { return .failure(.init(reason: .gitFailed, message: "Die geänderten Dateien konnten nicht ermittelt werden.")) }
  }

  private func changesThrowing(_ cp: RunCheckpoint) throws -> [FileChange] {
    _ = try stage(cp.project, started: clock.now())
    let out = try git(cp.project, ["diff", "--cached", "--no-renames", "--name-status", "-z", cp.commit])
    let parts = out.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
    var result: [FileChange] = []
    var i = 0
    while i + 1 < parts.count {
      let kind: FileChange.Kind? = switch parts[i] { case "A": .added; case "M", "T": .modified; case "D": .deleted; default: nil }
      let path = parts[i + 1]
      i += 2
      guard let kind else { continue }
      // Eine inzwischen ausgeschlossene (zu große) Datei fehlt im Stand, ist aber nicht gelöscht.
      if kind == .deleted, FileManager.default.fileExists(atPath: cp.project + "/" + path) { continue }
      result.append(FileChange(path: path, kind: kind))
    }
    return result.sorted { $0.path < $1.path }
  }

  /// Setzt zurück: `files` (relative Pfade aus `changes`) oder nil für alles. Neue Dateien werden gelöscht, geänderte und gelöschte
  /// kommen aus dem Sicherungspunkt. Gibt die Zahl der zurückgesetzten Dateien zurück.
  public func restore(_ cp: RunCheckpoint, files: [String]? = nil) -> Result<Int, CheckpointFailure> {
    restoreSaving(cp, files: files).map(\.changes.count)
  }

  /// Wie `restore`, sichert aber vorher den aktuellen Stand in einem zweiten Sicherungspunkt („vor dem Zurücksetzen“, im selben
  /// getrennten Git). Scheitert diese Sicherung, bleibt der Arbeitsordner unberührt. Das Ergebnis führt `undo` aus.
  public func restoreSaving(_ cp: RunCheckpoint, files: [String]? = nil) -> Result<RestoreUndo, CheckpointFailure> {
    do {
      let all = try changesThrowing(cp)   // der Index steht danach auf dem aktuellen Stand
      let picked = files.map { wanted in all.filter { wanted.contains($0.path) } } ?? all
      var undo = RestoreUndo(runId: cp.runId, project: cp.project, commit: "", changes: picked)
      if !picked.isEmpty {
        _ = try git(cp.project, ["commit", "--allow-empty", "-q", "-m", "Lumi before restore \(cp.runId)"])
        undo.commit = try git(cp.project, ["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      var bring: [String] = []
      for c in picked {
        switch c.kind {
        case .added: try removeAdded(cp.project, c.path)
        case .modified, .deleted: bring.append(c.path)
        }
      }
      try checkout(cp.project, cp.commit, bring)
      return .success(undo)
    } catch let f as CheckpointFailure { return .failure(f) }
    catch { return .failure(.init(reason: .gitFailed, message: "Das Zurücksetzen hat nicht geklappt.")) }
  }

  /// Stellt den Stand vor dem Zurücksetzen wieder her: was das Zurücksetzen überschrieben oder gelöscht hat, kommt zurück,
  /// was es neu angelegt hat, wird wieder entfernt. Gibt die Zahl der Dateien zurück.
  public func undo(_ u: RestoreUndo) -> Result<Int, CheckpointFailure> {
    do {
      var bring: [String] = []
      for c in u.changes {
        if c.kind == .deleted { try removeAdded(u.project, c.path) } else { bring.append(c.path) }
      }
      try checkout(u.project, u.commit, bring)
      return .success(u.changes.count)
    } catch let f as CheckpointFailure { return .failure(f) }
    catch { return .failure(.init(reason: .gitFailed, message: "Das Rückgängigmachen hat nicht geklappt.")) }
  }

  private func checkout(_ project: String, _ commit: String, _ paths: [String]) throws {
    guard !paths.isEmpty else { return }
    let list = root.appendingPathComponent("paths-\(UUID().uuidString).txt")
    try Data((paths.joined(separator: "\0") + "\0").utf8).write(to: list)
    defer { try? FileManager.default.removeItem(at: list) }
    _ = try git(project, ["--literal-pathspecs", "checkout", commit, "--pathspec-from-file=" + list.path, "--pathspec-file-nul"])
  }

  /// Löscht eine vom Agenten angelegte Datei, aber nur wenn ihr Ordner nach dem Auflösen von Verknüpfungen im Projekt liegt.
  private func removeAdded(_ project: String, _ rel: String) throws {
    let url = URL(fileURLWithPath: project + "/" + rel)
    let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
    guard parent == project || parent.hasPrefix(project + "/") else { return }
    try? FileManager.default.removeItem(at: url)   // entfernt eine Verknüpfung selbst, folgt ihr nicht
  }

  /// Dateien, die der Sicherungspunkt enthält (relativ), sortiert.
  public func tracked(in cp: RunCheckpoint) -> [String] {
    let out = (try? git(cp.project, ["ls-tree", "-r", "-z", "--name-only", cp.commit])) ?? ""
    return out.split(separator: "\0").map(String.init).sorted()
  }

  // MARK: Innenleben

  struct Staged { var count: Int; var large: [String]; var secrets: Int }

  /// Baut den Index frisch aus dem Arbeitsordner (ohne Geheimnisse, zu große Dateien, Abhängigkeitsordner).
  private func stage(_ project: String, started: Date) throws -> Staged {
    guard gitPath() != nil else {
      throw CheckpointFailure(reason: .gitMissing, message: "Git fehlt auf diesem Mac. Installiere die Entwicklerwerkzeuge (xcode-select --install), dann klappt der Sicherungspunkt.")
    }
    try prepare(project)
    _ = try git(project, ["read-tree", "--empty"])
    let listed = try git(project, ["ls-files", "-z", "--others", "--exclude-standard"])
    let paths = listed.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
    if paths.count > limits.maxFiles { throw tooLarge() }
    var keep: [String] = [], large: [String] = [], secrets = 0
    var total: Int64 = 0
    for (n, p) in paths.enumerated() {
      if n % 500 == 0, clock.now().timeIntervalSince(started) > limits.maxSeconds { throw tooSlow() }
      if CheckpointSecrets.isSecret(p) { secrets += 1; continue }
      var st = stat()
      guard lstat(project + "/" + p, &st) == 0 else { continue }
      let size = Int64(st.st_size)
      if (st.st_mode & S_IFMT) == S_IFREG, size > limits.maxFileBytes { large.append(p); continue }
      total += size
      if total > limits.maxTotalBytes { throw tooLarge() }
      keep.append(p)
    }
    if clock.now().timeIntervalSince(started) > limits.maxSeconds { throw tooSlow() }
    if !keep.isEmpty {
      let list = root.appendingPathComponent("paths-\(UUID().uuidString).txt")
      try Data((keep.joined(separator: "\0") + "\0").utf8).write(to: list)
      defer { try? FileManager.default.removeItem(at: list) }
      _ = try git(project, ["--literal-pathspecs", "add", "--pathspec-from-file=" + list.path, "--pathspec-file-nul"])
    }
    return Staged(count: keep.count, large: large, secrets: secrets)
  }

  private func tooLarge() -> CheckpointFailure {
    .init(reason: .tooLarge, message: "Der Arbeitsordner ist für einen Sicherungspunkt zu groß.")
  }
  private func tooSlow() -> CheckpointFailure {
    .init(reason: .tooSlow, message: "Der Sicherungspunkt hat zu lange gedauert.")
  }

  private func prepare(_ project: String) throws {
    let dir = gitDir(for: project)
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    if !fm.fileExists(atPath: dir + "/HEAD") { _ = try run(["--git-dir", dir, "init", "-q"], cwd: root.path) }
    try fm.createDirectory(atPath: dir + "/info", withIntermediateDirectories: true)
    try CheckpointSecrets.excludeFile.write(toFile: dir + "/info/exclude", atomically: true, encoding: .utf8)
  }

  private func git(_ project: String, _ args: [String]) throws -> String {
    // Globale Optionen (`--literal-pathspecs`) stehen vor dem Befehl, daher nach den Verzeichnis-Optionen einfügen.
    var pre: [String] = [], rest = args
    while let first = rest.first, first.hasPrefix("--") { pre.append(rest.removeFirst()) }
    let base = ["--git-dir", gitDir(for: project), "--work-tree", project,
                "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "gc.auto=0", "-c", "core.autocrlf=false",
                "-c", "user.name=Lumi", "-c", "user.email=lumi@localhost", "-c", "commit.gpgsign=false"]
    return try run(base + pre + rest, cwd: project)
  }

  private func run(_ args: [String], cwd: String) throws -> String {
    guard let exe = gitPath() else {
      throw CheckpointFailure(reason: .gitMissing, message: "Git fehlt auf diesem Mac.")
    }
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let outURL = root.appendingPathComponent("out-\(UUID().uuidString).tmp")
    fm.createFile(atPath: outURL.path, contents: nil)
    defer { try? fm.removeItem(at: outURL) }
    let handle = try FileHandle(forWritingTo: outURL)
    defer { try? handle.close() }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    // Keine Benutzer- und Systemkonfiguration, keine Rückfragen: das Ergebnis hängt nur von diesen Argumenten ab.
    p.environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "XDG_CONFIG_HOME": root.path, "GIT_CONFIG_GLOBAL": "/dev/null",
                     "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"]
    p.standardOutput = handle
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in done.signal() }
    do { try p.run() } catch {
      throw CheckpointFailure(reason: .gitFailed, message: "Git konnte nicht gestartet werden.")
    }
    if done.wait(timeout: .now() + limits.gitTimeout) == .timedOut {
      p.terminate()
      throw tooSlow()
    }
    guard p.terminationStatus == 0 else {
      throw CheckpointFailure(reason: .gitFailed, message: "Git meldet einen Fehler beim Sicherungspunkt.")
    }
    try? handle.synchronize()
    return String(decoding: (try? Data(contentsOf: outURL)) ?? Data(), as: UTF8.self)
  }
}
