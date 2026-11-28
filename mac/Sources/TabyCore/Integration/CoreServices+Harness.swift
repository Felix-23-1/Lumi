// Harness: Lumi startet Claude Code (`claude -p …`) in einem Projektordner, zeigt den Lauf und kann ihn stoppen.
// Freigaben für Aktionen kommen wie bisher über den Claude-Code-Hook (Agenten-Reiter); Lumi startet nie mit
// abgeschalteten Rückfragen. Die Prozesse hängen an `AgentProcess`, damit Prüfungen eine Attrappe nehmen.
import Foundation

/// Die Läufe dieser Sitzung (von mehreren Fäden angefasst, daher mit Sperre).
final class AgentRunBook: @unchecked Sendable {
  private let lock = NSLock()
  private var items: [AgentRun] = []
  private var procs: [String: AgentProcess] = [:]
  private var stoppedIds: Set<String> = []
  static let keep = 10

  var runs: [AgentRun] { lock.lock(); defer { lock.unlock() }; return items }
  var runningCount: Int { lock.lock(); defer { lock.unlock() }; return items.filter(\.isRunning).count }

  func add(_ run: AgentRun, _ proc: AgentProcess) {
    lock.lock(); defer { lock.unlock() }
    items.append(run); procs[run.id] = proc
    // Die ältesten fertigen Läufe fallen weg.
    while items.count > Self.keep, let i = items.firstIndex(where: { !$0.isRunning }) { items.remove(at: i) }
  }

  func update(_ id: String, _ change: (inout AgentRun) -> Void) {
    lock.lock(); defer { lock.unlock() }
    if let i = items.firstIndex(where: { $0.id == id }) { change(&items[i]) }
  }

  func process(_ id: String) -> AgentProcess? { lock.lock(); defer { lock.unlock() }; return procs[id] }
  func markStopped(_ id: String) { lock.lock(); stoppedIds.insert(id); lock.unlock() }
  func wasStopped(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return stoppedIds.contains(id) }
  func release(_ id: String) { lock.lock(); procs[id] = nil; lock.unlock() }
}

extension CoreServices {
  static let maxRunningAgents = 2
  
  public func startAgentRun(prompt rawPrompt: String, directory rawDirectory: String) async -> ToolResult<AgentRun> {
    let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if let problem = HarnessRules.promptProblem(prompt) { return .failure(code: "INVALID", error: problem) }
    let dir = URL(fileURLWithPath: rawDirectory).standardizedFileURL.resolvingSymlinksInPath().path
    let folder: (String) -> Bool = { var isDir: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue }
    if let problem = HarnessRules.directoryProblem(dir, home: NSHomeDirectory(), isFolder: folder) {
      return .failure(code: "INVALID", error: problem)
    }
    guard agentBook.runningCount < Self.maxRunningAgents else {
      return .failure(code: "BUSY", error: "Es laufen schon zwei Agenten. Warte, bis einer fertig ist, oder stoppe einen.")
    }
    let locate = options.claudeLocator ?? { HarnessLocator.claudePath() }
    guard let executable = await Task.detached(operation: { locate() }).value else {
      return .failure(code: "NOT_FOUND", error: "Claude Code ist auf diesem Mac nicht installiert (der Befehl „claude“ fehlt).")
    }
    let factory = options.agentProcessFactory ?? {
      try SystemAgentProcess(executable: $0, arguments: $1, directory: $2, setEnv: $3, removeEnv: $4)
    }
    let cfg = settings.agent
    let key = AgentConfig.keychainAccount(cfg.login).flatMap {
      try? KeychainApiKeyStore(service: KeychainApiKeyStore.defaultService, account: $0).get()
    }
    // Die Startoptionen kommen aus den Einstellungen; „--“ vor dem Auftrag bleibt (ein Auftrag mit „-“ ist nie eine Option).
    let plan: AgentLaunch.Plan
    switch AgentLaunch.claude(cfg, prompt: prompt, directory: dir, key: key) {
    case .success(let p): plan = p
    case .failure(let p): return .failure(code: "INVALID", error: p.message)
    }
    let proc: AgentProcess
    do { proc = try factory(executable, plan.arguments, dir, plan.set, plan.remove) } catch {
      return .failure(code: "START", error: "Claude Code konnte nicht gestartet werden.")
    }
    let run = AgentRun(id: UUID().uuidString, prompt: prompt, directory: dir, startedAt: LocalTime.format(clock.now()))
    agentBook.add(run, proc)
    emit(.stateChanged)
    let minutes = cfg.maxMinutes
    Task { [weak self] in await self?.followAgentRun(run.id, proc, maxMinutes: minutes) }
    return .ok(run)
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
      book.update(id) { $0.error = "Zeitgrenze erreicht (\(maxMinutes) Min)" }
      book.markStopped(id)
      proc.terminate()
    } : nil
    for await line in proc.lines {
      for event in AgentStream.parse(line) {
        book.update(id) { run in
          switch event {
          case .step(let step):
            run.steps.append(step)
            if run.steps.count > AgentRun.maxSteps { run.steps.removeFirst(run.steps.count - AgentRun.maxSteps) }
          case .result(let text, let isError):
            run.result = text.isEmpty ? nil : String(text.prefix(4000))
            if isError, run.error == nil { run.error = "Claude Code meldet einen Fehler." }
          }
        }
        emit(.stateChanged)
      }
    }
    let (status, stderr) = await proc.wait()
    limit?.cancel()
    let stopped = book.wasStopped(id)
    book.update(id) { run in
      if stopped { run.status = .stopped }
      else if status == 0 && run.error == nil { run.status = .done }
      else {
        run.status = .failed
        if run.error == nil {
          let t = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
          run.error = t.isEmpty ? "Beendet mit Status \(status)." : t
        }
      }
    }
    book.release(id)
    emit(.stateChanged)
    if !stopped, let run = book.runs.first(where: { $0.id == id }) {
      let first = run.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? run.prompt
      emit(.flash(TabyNotification(title: run.status == .done ? "Agent fertig" : "Agent gescheitert",
                                   body: String(first.prefix(120)))))
    }
  }
}
