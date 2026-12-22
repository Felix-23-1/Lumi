// Harness: Lumi startet Claude Code (`claude -p …`) im Lumi-Ordner `~/Lumi Agenten` oder einem Projekt darin, zeigt den Lauf und kann ihn stoppen.
// Freigaben für Aktionen kommen wie bisher über den Claude-Code-Hook (Agenten-Reiter); Lumi startet nie mit
// abgeschalteten Rückfragen. Die Prozesse hängen an `AgentProcess`, damit Prüfungen eine Attrappe nehmen.
import Foundation

/// Die Läufe dieser Sitzung (von mehreren Fäden angefasst, daher mit Sperre).
final class AgentRunBook: @unchecked Sendable {
  private let lock = NSLock()
  private var items: [AgentRun] = []
  private var procs: [String: AgentProcess] = [:]
  private var stoppedIds: Set<String> = []
  private var reserved = 0
  private var continuing: Set<String> = []
  private var requests: [String: AgentPermissionRequest] = [:]
  private var checkpoints: [String: RunCheckpoint] = [:]
  private var locked = false
  private var undos: [String: RestoreUndo] = [:]
  static let keep = 10

  /// Notaus-Sperre: solange sie steht, starten keine Läufe (auch keine Fortsetzung).
  var isLocked: Bool { lock.lock(); defer { lock.unlock() }; return locked }
  func setLocked(_ v: Bool) { lock.lock(); locked = v; lock.unlock() }
  func checkpoint(_ id: String) -> RunCheckpoint? { lock.lock(); defer { lock.unlock() }; return checkpoints[id] }
  func setCheckpoint(_ id: String, _ cp: RunCheckpoint) { lock.lock(); checkpoints[id] = cp; lock.unlock() }
  /// Nur das letzte Zurücksetzen eines Laufs lässt sich rücknehmen.
  func undo(_ id: String) -> RestoreUndo? { lock.lock(); defer { lock.unlock() }; return undos[id] }
  func setUndo(_ id: String, _ u: RestoreUndo?) { lock.lock(); undos[id] = u; lock.unlock() }
  var openRequests: [AgentPermissionRequest] { lock.lock(); defer { lock.unlock() }; return Array(requests.values) }
  var runningIds: [String] { lock.lock(); defer { lock.unlock() }; return items.filter(\.isRunning).map(\.id) }

  var runs: [AgentRun] { lock.lock(); defer { lock.unlock() }; return items }
  var runningCount: Int { lock.lock(); defer { lock.unlock() }; return items.filter(\.isRunning).count }

  /// Reserviert atomar einen Platz (laufende plus reservierte Läufe unter der Grenze), bevor der Start wartet.
  func reserve(limit: Int) -> Bool {
    lock.lock(); defer { lock.unlock() }
    guard items.filter(\.isRunning).count + reserved < limit else { return false }
    reserved += 1
    return true
  }

  func cancelReservation(continuing id: String? = nil) {
    lock.lock(); reserved = max(0, reserved - 1)
    if let id { continuing.remove(id) }
    lock.unlock()
  }

  enum ContinueSlot { case reserved, missing, running, full }

  /// Prüft „läuft nicht“ und reserviert den Platz in einem Schritt; pro Lauf nur eine Fortsetzung gleichzeitig.
  func reserveContinue(_ id: String, limit: Int) -> ContinueSlot {
    lock.lock(); defer { lock.unlock() }
    guard let run = items.first(where: { $0.id == id }) else { return .missing }
    if run.isRunning || continuing.contains(id) { return .running }
    guard items.filter(\.isRunning).count + reserved < limit else { return .full }
    reserved += 1; continuing.insert(id)
    return .reserved
  }

  /// Zeitgrenze: setzt Fehlertext und „gestoppt“ nur, wenn der Lauf noch läuft. true = wurde gesetzt.
  func expire(_ id: String, message: String) -> Bool {
    lock.lock(); defer { lock.unlock() }
    guard let i = items.firstIndex(where: { $0.id == id }), items[i].isRunning else { return false }
    items[i].error = message
    items[i].append(.error, message)
    stoppedIds.insert(id)
    return true
  }

  /// Nimmt die Reservierung (falls vorhanden) in den Lauf auf.
  func add(_ run: AgentRun, _ proc: AgentProcess) {
    lock.lock(); defer { lock.unlock() }
    reserved = max(0, reserved - 1)
    items.append(run); procs[run.id] = proc
    // Die ältesten fertigen Läufe fallen weg.
    while items.count > Self.keep, let i = items.firstIndex(where: { !$0.isRunning }) { checkpoints[items[i].id] = nil; undos[items[i].id] = nil; items.remove(at: i) }
  }

  func clearFinished() {
    lock.lock(); defer { lock.unlock() }
    let gone = Set(items.filter { !$0.isRunning }.map(\.id))
    items.removeAll { gone.contains($0.id) }
    for id in gone { procs[id] = nil; checkpoints[id] = nil }
  }

  func update(_ id: String, _ change: (inout AgentRun) -> Void) {
    lock.lock(); defer { lock.unlock() }
    if let i = items.firstIndex(where: { $0.id == id }) { change(&items[i]) }
  }

  /// Merkt sich offene Freigabe-Anfragen, damit die Entscheidung später einem Lauf zugeordnet werden kann.
  func noteRequest(_ r: AgentPermissionRequest) { lock.lock(); requests[r.id] = r; lock.unlock() }
  @discardableResult func takeRequest(_ id: String) -> AgentPermissionRequest? { lock.lock(); defer { lock.unlock() }; return requests.removeValue(forKey: id) }

  /// Hängt eine Freigabe-Entscheidung an den einen laufenden Lauf, dessen Ordner zum `cwd` passt (sonst nichts).
  func attachApproval(_ r: AgentPermissionRequest, allowed: Bool) {
    guard let cwd = r.cwd else { return }
    let norm = URL(fileURLWithPath: cwd).standardizedFileURL.resolvingSymlinksInPath().path
    lock.lock(); defer { lock.unlock() }
    let hits = items.indices.filter { items[$0].isRunning && (norm == items[$0].directory || norm.hasPrefix(items[$0].directory + "/")) }
    guard hits.count == 1 else { return }
    let target = AgentStream.firstLine(r.toolInput["command"]?.stringValue ?? r.toolInput["file_path"]?.stringValue
                                       ?? r.toolInput["pattern"]?.stringValue ?? r.toolInput["url"]?.stringValue ?? "")
    let short = target.map { " " + AgentStream.clip($0) } ?? ""
    items[hits[0]].append(.approval, (allowed ? "Erlaubt: " : "Abgelehnt: ") + r.toolName + short)
  }

  /// Setzt einen beendeten Lauf für die Fortsetzung wieder auf „läuft“ (nimmt die Reservierung auf). false = läuft schon.
  func resume(_ id: String, prompt: String, startedAt: String, _ proc: AgentProcess) -> Bool {
    lock.lock(); defer { lock.unlock() }
    guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isRunning else { return false }
    reserved = max(0, reserved - 1)
    continuing.remove(id)
    stoppedIds.remove(id)
    procs[id] = proc
    items[i].status = .running; items[i].result = nil; items[i].error = nil; items[i].startedAt = startedAt
    items[i].append(.user, prompt)
    return true
  }

  func process(_ id: String) -> AgentProcess? { lock.lock(); defer { lock.unlock() }; return procs[id] }
  func markStopped(_ id: String) { lock.lock(); stoppedIds.insert(id); lock.unlock() }
  func wasStopped(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return stoppedIds.contains(id) }
  /// Nur wenn es noch derselbe Prozess ist (eine Fortsetzung hat vielleicht schon einen neuen eingetragen).
  func release(_ id: String, _ proc: AgentProcess) { lock.lock(); if procs[id] === proc { procs[id] = nil }; lock.unlock() }
}

extension AgentRun {
  mutating func append(_ kind: AgentMessage.Kind, _ text: String, detail: String? = nil) {
    messages.append(AgentMessage(id: (messages.last?.id ?? -1) + 1, kind: kind, text: text, detail: detail))
    if messages.count > Self.maxMessages { messages.removeFirst(messages.count - Self.maxMessages) }
  }

  /// Hängt ein Live-Textstück an die strömende Textnachricht an (oder beginnt eine). Höchstens `maxTextChars`.
  mutating func appendDelta(_ t: String) {
    if let i = messages.indices.last, messages[i].kind == .text, messages[i].detail == AgentToolDetail.streamingMarker {
      guard messages[i].text.count < AgentStream.maxTextChars else { return }
      messages[i].text = String((messages[i].text + t).prefix(AgentStream.maxTextChars))
    } else {
      append(.text, t, detail: AgentToolDetail.streamingMarker)
    }
  }

  /// Fertiger Textblock: ersetzt den gestreamten Stand (gleiche id), sonst neue Nachricht.
  mutating func finishText(_ t: String) {
    // Der älteste offene Block wird zuerst fertig (stream-json meldet Blöcke in Reihenfolge).
    if let i = messages.firstIndex(where: { $0.kind == .text && $0.detail == AgentToolDetail.streamingMarker }) {
      messages[i].text = t; messages[i].detail = nil
    } else {
      append(.text, t)
    }
  }

  /// Strömender Text ohne fertigen Block (Abbruch, Werkzeug folgt): Marke entfernen, Text bleibt.
  mutating func closeStreamingText() {
    for i in messages.indices.reversed() where messages[i].detail == AgentToolDetail.streamingMarker {
      let t = messages[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
      messages[i].text = t; messages[i].detail = nil
      if t.isEmpty { messages.remove(at: i) }
    }
  }

  /// Ausgabe zum passenden Werkzeug-Schritt (über `tool_use_id`), Spinner aus.
  mutating func attachResult(_ toolId: String, output: String, failed: Bool) {
    guard let i = messages.lastIndex(where: { $0.kind == .tool && AgentToolDetail.decode($0.detail)?.id == toolId }),
          var d = AgentToolDetail.decode(messages[i].detail) else { return }
    d.output = output.isEmpty ? nil : output
    d.running = false; d.failed = failed
    messages[i].detail = d.encoded
  }

  static let maxChangedFiles = 200
  static let maxPathChars = 300

  /// Pfad normalisiert (Symlinks aufgelöst) und relativ zum Arbeitsordner; außerhalb mit Präfix „außerhalb: “; auf 300 Zeichen gekappt.
  func relative(_ path: String) -> String {
    let base = URL(fileURLWithPath: directory)
    let norm = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL.resolvingSymlinksInPath().path
    let text = norm.hasPrefix(directory + "/") ? String(norm.dropFirst(directory.count + 1)) : "außerhalb: " + norm
    return String(text.prefix(Self.maxPathChars))
  }
}

/// Abbruchmarken der laufenden Modell-Schleifen (von mehreren Fäden angefasst, daher mit Sperre).
final class StopRegistry: @unchecked Sendable {
  private let lock = NSLock()
  private var items: [UUID: @Sendable () -> Void] = [:]
  func add(_ cancel: @escaping @Sendable () -> Void) -> UUID { let id = UUID(); lock.lock(); items[id] = cancel; lock.unlock(); return id }
  func remove(_ id: UUID) { lock.lock(); items[id] = nil; lock.unlock() }
  func cancelAll() { lock.lock(); let all = Array(items.values); lock.unlock(); all.forEach { $0() } }
}

/// Was das Notaus getroffen hat (für die Meldung in der Oberfläche).
public struct EmergencyStopReport: Equatable, Sendable {
  public var runs: Int
  public var cards: Int
  public init(runs: Int, cards: Int) { self.runs = runs; self.cards = cards }
}

extension CoreServices {
  static let maxRunningAgents = 2
  var agentWorkspace: AgentWorkspace { options.agentWorkspaceRoot.map(AgentWorkspace.init(root:)) ?? .live }
  struct HarnessFailure: Error { var code: String; var message: String }

  /// Gemeinsamer Start von Auftrag und Fortsetzung: Claude finden, Schlüssel holen, Argumente bauen, Prozess starten.
  private func launchAgent(prompt: String, dir: String, resume: String?) async -> Result<(AgentProcess, Int), HarnessFailure> {
    let locate = options.claudeLocator ?? { HarnessLocator.claudePath() }
    guard let executable = await Task.detached(operation: { locate() }).value else {
      return .failure(.init(code: "NOT_FOUND", message: AgentSetupHelp.notFound))
    }
    let factory = options.agentProcessFactory ?? {
      try SystemAgentProcess(executable: $0, arguments: $1, directory: $2, setEnv: $3, removeEnv: $4)
    }
    let cfg = settings.agent
    var key: String?
    if let account = AgentConfig.keychainAccount(cfg.login) {
      do { key = try (options.agentKeyStore?(account) ?? KeychainApiKeyStore(service: KeychainApiKeyStore.defaultService, account: account)).get() }
      catch { return .failure(.init(code: "KEYCHAIN", message: "Der Schlüsselbund hat den Schlüssel nicht herausgegeben.")) }
    }
    // Die Startoptionen kommen aus den Einstellungen; „--“ vor dem Auftrag bleibt (ein Auftrag mit „-“ ist nie eine Option).
    let plan: AgentLaunch.Plan
    // Mit „Gedächtnis“: Lumi-Ordner nur lesend freigeben, beim ersten Start die Skill-/Erinnerungsliste an den Auftrag hängen.
    let memoryDir = agentMemoryDirectory()
    let launchPrompt = (memoryDir != nil && resume == nil) ? prompt + "\n\n" + agentMemoryNote(directory: memoryDir ?? "") : prompt
    // Version prüfen (nicht lesbar blockiert nichts); der Lumi-Hook kommt in die eigenen Einstellungen des Laufs.
    let readVersion = options.claudeVersionReader ?? { exe in
      (try? ModProcess.run(exe, ["--version"], timeout: 5)).flatMap { $0.status == 0 ? $0.stdout : nil }
    }
    let version = AgentLaunch.ClaudeVersion.check(await Task.detached(operation: { readVersion(executable) }).value)
    var hook: (relay: String, socket: String)?
    if let relay = options.relayPath, let socket = options.socketPath, FileManager.default.isExecutableFile(atPath: relay) { hook = (relay, socket) }
    switch AgentLaunch.claude(cfg, prompt: launchPrompt, directory: dir, workspace: agentWorkspace.path, key: key, resume: resume,
                              memoryDir: memoryDir, version: version, hook: hook) {
    case .success(let p): plan = p
    case .failure(let p): return .failure(.init(code: "INVALID", message: p.message))
    }
    do { return .success((try factory(executable, plan.arguments, dir, plan.set, plan.remove), cfg.maxMinutes)) }
    catch { return .failure(.init(code: "START", message: "Claude Code konnte nicht gestartet werden.")) }
  }

  public func continueAgentRun(_ id: String, prompt rawPrompt: String) async -> ToolResult<AgentRun> {
    await continueAgentRun(id, prompt: rawPrompt, requireCheckpoint: false)
  }

  /// `requireCheckpoint`: scheitert die Sicherung, startet der Lauf nicht (Code `NO_CHECKPOINT`); die Oberfläche fragt dann nach
  /// und ruft ohne die Pflicht noch einmal auf. Ohne Pflicht startet er mit einem Hinweis im Verlauf.
  public func continueAgentRun(_ id: String, prompt rawPrompt: String, requireCheckpoint: Bool) async -> ToolResult<AgentRun> {
    if agentBook.isLocked { return .failure(code: "LOCKED", error: Self.lockedMessage) }
    let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let run = agentBook.runs.first(where: { $0.id == id }) else { return .failure(code: "NOT_FOUND", error: "Den Lauf gibt es nicht mehr.") }
    if run.isRunning { return .failure(code: "BUSY", error: "Der Agent arbeitet noch. Warte, bis er fertig ist, oder stoppe ihn.") }
    guard let session = run.sessionId, AgentLaunch.validSession(session) else {
      return .failure(code: "INVALID", error: "Dieser Lauf hat keine Sitzung, die sich fortsetzen lässt.")
    }
    if let problem = HarnessRules.promptProblem(prompt) { return .failure(code: "INVALID", error: problem) }
    switch agentBook.reserveContinue(id, limit: Self.maxRunningAgents) {
    case .reserved: break
    case .missing: return .failure(code: "NOT_FOUND", error: "Den Lauf gibt es nicht mehr.")
    case .running: return .failure(code: "BUSY", error: "Der Agent arbeitet noch. Warte, bis er fertig ist, oder stoppe ihn.")
    case .full: return .failure(code: "BUSY", error: "Es laufen schon zwei Agenten. Warte, bis einer fertig ist, oder stoppe einen.")
    }
    var reserved = true
    defer { if reserved { agentBook.cancelReservation(continuing: id) } }
    let proc: AgentProcess, minutes: Int
    let saved = await makeCheckpoint(runId: id, dir: run.directory, require: requireCheckpoint)
    if let f = saved.failure { return .failure(code: f.code, error: f.message) }
    switch await launchAgent(prompt: prompt, dir: run.directory, resume: session) {
    case .success(let r): (proc, minutes) = r
    case .failure(let f): return .failure(code: f.code, error: f.message)
    }
    guard agentBook.resume(id, prompt: prompt, startedAt: LocalTime.format(clock.now()), proc) else {
      proc.terminate()
      return .failure(code: "BUSY", error: "Der Agent arbeitet noch. Warte, bis er fertig ist, oder stoppe ihn.")
    }
    reserved = false
    agentBook.setUndo(id, nil)   // ein neuer Start macht das Zurücksetzen davor endgültig
    if let cp = saved.checkpoint { agentBook.setCheckpoint(id, cp); agentBook.update(id) { $0.checkpointAt = cp.createdAt } }
    if let note = saved.note { agentBook.update(id) { $0.append(.error, note) } }
    auditAgent("agent_continue", "Agent fortgesetzt · " + Self.projectName(run.directory))
    emit(.stateChanged)
    Task { [weak self] in await self?.followAgentRun(id, proc, maxMinutes: minutes) }
    guard let updated = agentBook.runs.first(where: { $0.id == id }) else { return .failure(code: "NOT_FOUND", error: "Den Lauf gibt es nicht mehr.") }
    return .ok(updated)
  }
  
  public func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String) async -> ToolResult<AgentRun> {
    await startAgentRun(prompt: rawPrompt, directory: rawDirectory, taskId: nil)
  }

  func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String, taskId: String?) async -> ToolResult<AgentRun> {
    await startAgentRun(prompt: rawPrompt, directory: rawDirectory, taskId: taskId, requireCheckpoint: false)
  }

  public func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String, requireCheckpoint: Bool) async -> ToolResult<AgentRun> {
    await startAgentRun(prompt: rawPrompt, directory: rawDirectory, taskId: nil, requireCheckpoint: requireCheckpoint)
  }

  /// Siehe `continueAgentRun(_:prompt:requireCheckpoint:)`.
  func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String, taskId: String?, requireCheckpoint: Bool) async -> ToolResult<AgentRun> {
    if agentBook.isLocked { return .failure(code: "LOCKED", error: Self.lockedMessage) }
    let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if let problem = HarnessRules.promptProblem(prompt) { return .failure(code: "INVALID", error: problem) }
    let dir = URL(fileURLWithPath: rawDirectory).standardizedFileURL.resolvingSymlinksInPath().path
    let folder: (String) -> Bool = { var isDir: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue }
    // Nur im Lumi-Ordner (vom Nutzer so entschieden); Lumi legt ihn beim ersten Start an.
    let workspace = agentWorkspace
    guard (try? workspace.ensure()) != nil, workspace.contains(dir) else { return .failure(code: "INVALID", error: AgentWorkspace.refusal) }
    if let problem = HarnessRules.directoryProblem(dir, home: NSHomeDirectory(), isFolder: folder) {
      return .failure(code: "INVALID", error: problem)
    }
    // Platz vor dem ersten `await` reservieren, sonst starten parallele Aufrufe mehr als zwei Läufe.
    guard agentBook.reserve(limit: Self.maxRunningAgents) else {
      return .failure(code: "BUSY", error: "Es laufen schon zwei Agenten. Warte, bis einer fertig ist, oder stoppe einen.")
    }
    var reserved = true
    defer { if reserved { agentBook.cancelReservation() } }
    let proc: AgentProcess, minutes: Int
    let runId = UUID().uuidString
    let saved = await makeCheckpoint(runId: runId, dir: dir, require: requireCheckpoint)
    if let f = saved.failure { return .failure(code: f.code, error: f.message) }
    switch await launchAgent(prompt: prompt, dir: dir, resume: nil) {
    case .success(let r): (proc, minutes) = r
    case .failure(let f): return .failure(code: f.code, error: f.message)
    }
    var run = AgentRun(id: runId, prompt: prompt, directory: dir, startedAt: LocalTime.format(clock.now()), taskId: taskId)
    run.append(.user, prompt)
    if let note = saved.note { run.append(.error, note) }
    agentBook.add(run, proc)
    if let cp = saved.checkpoint { agentBook.setCheckpoint(runId, cp); agentBook.update(runId) { $0.checkpointAt = cp.createdAt } }
    reserved = false
    auditAgent("agent_start", "Agent gestartet · " + Self.projectName(dir))
    emit(.stateChanged)
    Task { [weak self] in await self?.followAgentRun(run.id, proc, maxMinutes: minutes) }
    return .ok(run)
  }

  public func clearFinishedAgentRuns() async { agentBook.clearFinished() }

  static let lockedMessage = "Lumi ist angehalten. Gib sie frei, dann kannst du wieder Agenten starten."
  static func projectName(_ dir: String) -> String { (dir as NSString).lastPathComponent }

  /// Zeile im Protokoll mit Akteur „Agent“: nur Titel und Kennzahl, nie Auftrag oder Inhalt.
  func auditAgent(_ tool: String, _ summary: String, ok: Bool = true, confirmed: Bool = false) {
    audit(actor: AuditActor.agent, tool: tool, confirmed: confirmed, ok: ok, summary: summary)
  }

  /// Sicherungspunkt vor dem Lauf. Ohne Speicher in den Optionen: keiner, kein Fehler. Scheitert er: mit `require` ein Fehler
  /// (die Oberfläche fragt, ob der Lauf trotzdem starten soll), sonst ein Hinweis für den Verlauf.
  private func makeCheckpoint(runId: String, dir: String, require: Bool)
    async -> (checkpoint: RunCheckpoint?, note: String?, failure: HarnessFailure?) {
    guard let store = options.checkpoints else { return (nil, nil, nil) }
    switch await Task.detached(operation: { store.create(project: dir, runId: runId) }).value {
    case .created(let cp): return (cp, nil, nil)
    case .failed(let f):
      if require { return (nil, nil, .init(code: "NO_CHECKPOINT", message: f.message + " Trotzdem ohne Sicherungspunkt starten?")) }
      return (nil, "Kein Sicherungspunkt: " + f.message, nil)
    }
  }

  /// Nach dem Lauf: Dateien, die der Agent geändert hat (auch per Befehl), aus dem Sicherungspunkt zu den Änderungen aus dem Strom.
  private func mergeCheckpointChanges(_ id: String) async {
    guard let store = options.checkpoints, let cp = agentBook.checkpoint(id) else { return }
    guard case .success(let changes) = await Task.detached(operation: { store.changes(since: cp) }).value else { return }
    agentBook.update(id) { run in
      for c in changes where !run.changedFiles.contains(c.path) && run.changedFiles.count < AgentRun.maxChangedFiles {
        run.changedFiles.append(c.path)
      }
    }
  }

  /// Notaus: stoppt alle Agentenläufe, MCP-Server und Mod-Prozesse (ganze Prozessgruppen), lehnt offene Karten ab und sperrt neue
  /// Agentenläufe, bis `releaseEmergencyStop()` aufgerufen wird. Liefert, wie viele Läufe und Karten betroffen waren.
  @discardableResult
  public func emergencyStop() async -> EmergencyStopReport {
    agentBook.setLocked(true)
    stopRegistry.cancelAll()
    clearChatQueue()  // wartende Nachrichten starten nie; die Oberfläche behält sie als Entwurf
    speaker.stop()  // auch Lumis Stimme: „Alles anhalten“ schweigt sofort
    let ids = agentBook.runningIds
    for id in ids { agentBook.markStopped(id); agentBook.process(id)?.terminate() }
    let denied = AgentPermissionDecision(behavior: .deny, message: "Lumi wurde angehalten (Notaus).")
    let agentCards = agentBook.openRequests
    for req in agentCards {
      await resolveAgentRequest(req.id, denied)
      emit(.agentRequestClosed(id: req.id))
    }
    let modelCards = pending.map(\.confirmation.id)
    for id in modelCards { await rejectAction(id) }
    MCPManager.shared.terminateAll()
    await Task.detached { SpawnedProcess.terminateAll(grace: 1) }.value
    let report = EmergencyStopReport(runs: ids.count, cards: agentCards.count + modelCards.count)
    auditAgent("emergency_stop", "Alles angehalten · \(report.runs) \(report.runs == 1 ? "Lauf" : "Läufe"), \(report.cards) \(report.cards == 1 ? "Karte" : "Karten") abgelehnt", confirmed: true)
    emit(.stateChanged)
    return report
  }

  public func releaseEmergencyStop() {
    agentBook.setLocked(false)
    auditAgent("emergency_release", "Sperre aufgehoben", confirmed: true)
    emit(.stateChanged)
  }

  public var isEmergencyStopped: Bool { agentBook.isLocked }

  func requireNotStopped() throws {
    if isEmergencyStopped { throw LlmError(.unknown, ToolRegistry.lockedMessage) }
  }

  /// Führt eine Modell-Schleife so aus, dass der Notaus sie abbrechen kann (und bricht ab, wenn der Aufrufer abbricht).
  func stoppable<T: Sendable>(thread: String? = nil, _ body: @escaping @MainActor () async throws -> T) async throws -> T {
    let work = Task { @MainActor in try await body() }
    let id = stopRegistry.add { work.cancel() }
    if let thread { chatRuntime.turnCancel[thread] = { work.cancel() } }  // Löschen eines Chats bricht seinen Turn ab
    defer { stopRegistry.remove(id); if let thread { chatRuntime.turnCancel[thread] = nil } }
    return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
  }

  /// Setzt einen Lauf (oder nur einzelne Dateien) auf den Sicherungspunkt vor dem letzten Start zurück. Gibt die Zahl der Dateien zurück.
  public func restoreAgentRun(_ id: String, files: [String]?) async -> ToolResult<Int> {
    guard let store = options.checkpoints, let cp = agentBook.checkpoint(id) else {
      return .failure(code: "NOT_FOUND", error: "Für diesen Lauf gibt es keinen Sicherungspunkt.")
    }
    if agentBook.runs.first(where: { $0.id == id })?.isRunning == true {
      return .failure(code: "BUSY", error: "Der Agent arbeitet noch. Stoppe ihn, bevor du zurücksetzt.")
    }
    switch await Task.detached(operation: { store.restoreSaving(cp, files: files) }).value {
    case .success(let u):
      let n = u.changes.count
      agentBook.setUndo(id, n > 0 ? u : nil)   // ein weiteres Zurücksetzen ersetzt das vorige
      auditAgent("agent_restore", "Agent-Änderungen zurückgesetzt · \(n) \(n == 1 ? "Datei" : "Dateien")", confirmed: true)
      return .ok(n)
    case .failure(let f): return .failure(code: "RESTORE", error: f.message)
    }
  }

  /// Nimmt das letzte Zurücksetzen zurück. Wie das Zurücksetzen selbst gilt die Notaus-Sperre nicht: es ist eine Handlung des Nutzers
  /// am eigenen Arbeitsordner, und nach einem Notaus soll man zurücksetzen und zurücknehmen können.
  public func undoRestoreAgentRun(_ id: String) async -> ToolResult<Int> {
    guard let store = options.checkpoints, let u = agentBook.undo(id) else {
      return .failure(code: "NOT_FOUND", error: "Es gibt nichts, was sich zurücknehmen lässt.")
    }
    if agentBook.runs.first(where: { $0.id == id })?.isRunning == true {
      return .failure(code: "BUSY", error: "Der Agent arbeitet wieder. Stoppe ihn, bevor du etwas zurücknimmst.")
    }
    switch await Task.detached(operation: { store.undo(u) }).value {
    case .success(let n):
      agentBook.setUndo(id, nil)
      auditAgent("agent_restore_undo", "Zurücksetzen rückgängig gemacht · \(n) \(n == 1 ? "Datei" : "Dateien")", confirmed: true)
      return .ok(n)
    case .failure(let f): return .failure(code: "RESTORE", error: f.message)
    }
  }

  public func stopAgentRun(_ id: String) async {
    agentBook.markStopped(id)
    agentBook.process(id)?.terminate()
  }

  /// Liest die Ausgabe eines Laufs, bis der Prozess endet, und schließt den Lauf ab.
  private func followAgentRun(_ id: String, _ proc: AgentProcess, maxMinutes: Int) async {
    let book = agentBook
    let sleep = options.agentSleep ?? { try await Task.sleep(nanoseconds: $0) }
    // Zeitgrenze: wie „Stopp“ (Status gestoppt), aber mit Fehlertext.
    let limit: Task<Void, Error>? = maxMinutes > 0 ? Task {
      try await sleep(UInt64(maxMinutes) * 60 * 1_000_000_000)
      if book.expire(id, message: "Zeitgrenze erreicht (\(maxMinutes) Min)") { proc.terminate() }
    } : nil
    // Wächter: Stillstand (keine Zeile) und Plattenverbrauch; beide Zeiten laufen über die Uhr, das Warten dazwischen ist echt.
    let watch = options.agentWatch ?? .standard
    let dir = book.runs.first { $0.id == id }?.directory ?? ""
    var lastActivity = clock.now()
    let monitor = Task { [weak self] in
      var base: Int64?
      var lastDisk = Date.distantPast
      while !Task.isCancelled {
        guard let self else { return }
        let now = clock.now()
        // Wartet der Agent auf eine Freigabekarte, schweigt er mit Recht.
        if !self.pending.isEmpty { lastActivity = now }
        if let why = watch.stallReason(lastActivity: lastActivity, now: now) {
          if book.expire(id, message: why) { proc.terminate() }
          return
        }
        if base == nil || now.timeIntervalSince(lastDisk) >= watch.diskCheckSeconds {
          lastDisk = now
          let size = await Task.detached { AgentWatch.folderBytes(dir) }.value
          if let b = base, let why = watch.diskReason(growth: size - b) {
            if book.expire(id, message: why) { proc.terminate() }
            return
          }
          if base == nil { base = size }
        }
        try? await Task.sleep(nanoseconds: watch.tickNanos)
      }
    }
    defer { monitor.cancel() }
    // Live-Text höchstens ~12-mal pro Sekunde an die Oberfläche melden; alles andere sofort.
    let throttle = PartialThrottle(interval: 1.0 / 12) { [weak self] _ in Task { @MainActor in self?.emit(.stateChanged) } }
    defer { throttle.finish() }
    for await line in proc.lines {
      lastActivity = clock.now()
      for event in AgentStream.parse(line) {
        book.update(id) { run in
          switch event {
          case .step(let step):
            run.steps.append(step)
            if run.steps.count > AgentRun.maxSteps { run.steps.removeFirst(run.steps.count - AgentRun.maxSteps) }
          case .result(let text, let isError):
            let clipped = String(text.prefix(4000))
            run.result = text.isEmpty ? nil : clipped
            let repeated = run.messages.last { $0.kind == .text }?.text == clipped && run.messages.last?.kind == .text
            if !text.isEmpty, !repeated { run.append(.result, clipped) }
            if isError, run.error == nil { run.error = AgentSetupHelp.hint(for: text) ?? "Claude Code meldet einen Fehler."; run.append(.error, run.error ?? "") }
          case .text(let t): run.finishText(t)
          case .delta(let t): run.appendDelta(t)
          case .tool(var d):
            if let target = d.target {
              d.target = target.hasPrefix("/") ? run.relative(target) : String(target.prefix(AgentRun.maxPathChars))
            }
            run.append(.tool, d.label, detail: d.encoded)
          case .toolResult(let toolId, let output, let isError): run.attachResult(toolId, output: output, failed: isError)
          case .session(let sid): run.sessionId = sid
          case .changed(let path):
            let rel = run.relative(path)
            if !run.changedFiles.contains(rel), run.changedFiles.count < AgentRun.maxChangedFiles { run.changedFiles.append(rel) }
          }
        }
        if case .delta = event { throttle.append("") } else { emit(.stateChanged) }
      }
    }
    throttle.finish()
    let (status, stderr) = await proc.wait()
    limit?.cancel()
    let stopped = book.wasStopped(id)
    await mergeCheckpointChanges(id)
    book.update(id) { run in
      run.closeStreamingText()
      if stopped {
        run.status = .stopped
        if run.error == nil { run.append(.error, "Gestoppt.") }
      }
      else if status == 0 && run.error == nil { run.status = .done }
      else {
        run.status = .failed
        if run.error == nil {
          let t = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
          run.error = t.isEmpty ? "Beendet mit Status \(status)." : t
        }
      }
      let since = run.messages.lastIndex { $0.kind == .user } ?? 0
      if let e = run.error, !run.messages[since...].contains(where: { $0.kind == .error && $0.text == e }) { run.append(.error, e) }
    }
    book.release(id, proc)
    if let run = book.runs.first(where: { $0.id == id }) {
      let name = Self.projectName(run.directory)
      switch run.status {
      case .done: auditAgent("agent_done", "Agent fertig · " + name)
      case .stopped: auditAgent("agent_stopped", "Agent abgebrochen · " + name, ok: false)
      default: auditAgent("agent_failed", "Agent gescheitert · " + name, ok: false)
      }
      let n = run.changedFiles.count
      if n > 0 { auditAgent("agent_files", "Agent: \(n) \(n == 1 ? "Datei" : "Dateien") geändert · " + name) }
    }
    emit(.stateChanged)
    if !stopped, let run = book.runs.first(where: { $0.id == id }) {
      if run.taskId != nil { await taskAgentFinished(run) }
      // Bei einer Aufgabe meldet „abhaken?“ das Ende; nur ein Fehlschlag meldet sich wie bisher.
      if run.taskId != nil, run.status == .done { return }
      let last = run.messages.last { $0.kind == .user }?.text ?? run.prompt
      let first = last.split(whereSeparator: \.isNewline).first.map(String.init) ?? last
      emit(.flash(TabyNotification(title: run.status == .done ? "Agent fertig" : "Agent gescheitert",
                                   body: String(first.prefix(120)))))
    }
  }
}
