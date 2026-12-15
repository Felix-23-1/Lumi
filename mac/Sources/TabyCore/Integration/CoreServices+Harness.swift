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
  static let keep = 10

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
    while items.count > Self.keep, let i = items.firstIndex(where: { !$0.isRunning }) { items.remove(at: i) }
  }

  func clearFinished() {
    lock.lock(); defer { lock.unlock() }
    let gone = Set(items.filter { !$0.isRunning }.map(\.id))
    items.removeAll { gone.contains($0.id) }
    for id in gone { procs[id] = nil }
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
    switch await launchAgent(prompt: prompt, dir: run.directory, resume: session) {
    case .success(let r): (proc, minutes) = r
    case .failure(let f): return .failure(code: f.code, error: f.message)
    }
    guard agentBook.resume(id, prompt: prompt, startedAt: LocalTime.format(clock.now()), proc) else {
      proc.terminate()
      return .failure(code: "BUSY", error: "Der Agent arbeitet noch. Warte, bis er fertig ist, oder stoppe ihn.")
    }
    reserved = false
    emit(.stateChanged)
    Task { [weak self] in await self?.followAgentRun(id, proc, maxMinutes: minutes) }
    guard let updated = agentBook.runs.first(where: { $0.id == id }) else { return .failure(code: "NOT_FOUND", error: "Den Lauf gibt es nicht mehr.") }
    return .ok(updated)
  }
  
  public func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String) async -> ToolResult<AgentRun> {
    await startAgentRun(prompt: rawPrompt, directory: rawDirectory, taskId: nil)
  }

  func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String, taskId: String?) async -> ToolResult<AgentRun> {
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
    switch await launchAgent(prompt: prompt, dir: dir, resume: nil) {
    case .success(let r): (proc, minutes) = r
    case .failure(let f): return .failure(code: f.code, error: f.message)
    }
    var run = AgentRun(id: UUID().uuidString, prompt: prompt, directory: dir, startedAt: LocalTime.format(clock.now()), taskId: taskId)
    run.append(.user, prompt)
    agentBook.add(run, proc)
    reserved = false
    emit(.stateChanged)
    Task { [weak self] in await self?.followAgentRun(run.id, proc, maxMinutes: minutes) }
    return .ok(run)
  }

  public func clearFinishedAgentRuns() async { agentBook.clearFinished() }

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
