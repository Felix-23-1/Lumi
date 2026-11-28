// Prüfungen für den Harness: Ausgabe lesen, Regeln, Start/Ende/Stopp/Grenzen – mit einer Attrappe statt echtem `claude`.
import Darwin
import Foundation

/// Attrappe für einen Agentenprozess: spielt Zeilen ab; mit `blocking` endet der Strom erst bei `terminate()`.
final class ScriptedAgentProcess: AgentProcess, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let status: Int32
  private let stderr: String
  private let lock = NSLock()
  private var finish: (() -> Void)?
  private(set) var terminated = false

  init(lines scripted: [String], status: Int32 = 0, stderr: String = "", blocking: Bool = false) {
    self.status = status; self.stderr = stderr
    var cont: AsyncStream<String>.Continuation!
    lines = AsyncStream { cont = $0 }
    let c = cont!
    for l in scripted { c.yield(l) }
    if blocking { finish = { c.finish() } } else { c.finish() }
  }

  func wait() async -> (status: Int32, stderr: String) {
    while true {
      lock.lock(); let done = finish == nil; lock.unlock()
      if done { return (status, stderr) }
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
  }

  func terminate() {
    lock.lock(); terminated = true; let f = finish; finish = nil; lock.unlock()
    f?()
  }
}

enum HarnessChecks {
  struct Launch: @unchecked Sendable { var exe = ""; var args: [String] = []; var dir = "" }
  final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

  static func line(_ json: String) -> String { json }
  static let assistantText = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Ich lese zuerst die Datei.\nDann ändere ich sie."}]}}"#
  static let assistantTool = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"swift test"}}]}}"#
  static let resultOK = #"{"type":"result","subtype":"success","is_error":false,"result":"Alle Tests laufen."}"#
  static let resultBad = #"{"type":"result","subtype":"error_max_turns","is_error":true,"result":""}"#

  static func folder() throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("lumi-harness-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.standardizedFileURL.resolvingSymlinksInPath().path
  }

  @MainActor static func rig(locator: (@Sendable () -> String?)? = { "/usr/local/bin/claude" },
                             process: @escaping @Sendable () -> ScriptedAgentProcess,
                             launches: Box<[Launch]> = Box([])) throws -> (CoreServices, IntegrationEventLog) {
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = false
    opts.claudeLocator = locator
    opts.agentProcessFactory = { exe, args, dir in
      launches.value.append(Launch(exe: exe, args: args, dir: dir))
      return process()
    }
    let svc = try CoreServices(options: opts)
    let log = IntegrationEventLog()
    svc.subscribe { log.record($0) }
    return (svc, log)
  }

  @MainActor static func settled(_ svc: CoreServices, _ id: String) async -> AgentRun? {
    for _ in 0..<300 {
      if let r = svc.agentBook.runs.first(where: { $0.id == id }), !r.isRunning { return r }
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return svc.agentBook.runs.first { $0.id == id }
  }


  /// Ersatz für `claude`: ein Shell-Skript, das Ordner und Argumente notiert und je nach Wunsch Zeilen ausgibt.
  static func fakeClaude(_ body: String) throws -> (script: String, out: String, dir: String) {
    let dir = try folder()
    let script = dir + "/claude"
    let out = dir + "/out.txt"
    let text = "#!/bin/sh\npwd > \"\(out)\"\nfor a in \"$@\"; do printf '%s\\n' \"$a\" >> \"\(out)\"; done\n" + body + "\n"
    try text.write(toFile: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
    return (script, out, dir)
  }

  @MainActor static func realRig(script: String) throws -> (CoreServices, IntegrationEventLog) {
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = false
    opts.claudeLocator = { script }   // kein agentProcessFactory: der echte SystemAgentProcess startet das Skript
    let svc = try CoreServices(options: opts)
    let log = IntegrationEventLog()
    svc.subscribe { log.record($0) }
    return (svc, log)
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Harness echt: das Skript läuft im gewählten Ordner mit den Argumenten, Ausgabe wird gelesen, auch sehr viel davon") {
      let body = "i=0; while [ $i -lt 3000 ]; do echo \"Rauschen $i\"; i=$((i+1)); done\n"
        + "echo '\(assistantTool)'\n" + "echo '\(resultOK)'\n"
      let fake = try fakeClaude(body)
      let (svc, log) = try realRig(script: fake.script)
      let work = try folder()
      let started = await svc.startAgentRun(prompt: "Zeig mir die Dateien", directory: work)
      let run = try expectNotNil(started.value, started.errorMessage ?? "kein Lauf")
      let doneRaw = await settled(svc, run.id)
      let done = try expectNotNil(doneRaw, "Lauf")
      try expectEqual(done.status, .done, done.error ?? "")
      try expectEqual(done.steps, ["Bash: swift test"], "Rauschen zählt nicht als Schritt")
      try expectEqual(done.result, "Alle Tests laufen.")
      let written = try String(contentsOfFile: fake.out, encoding: .utf8).split(separator: "\n").map(String.init)
      let norm: (String?) -> String? = { $0.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } }
      try expectEqual(norm(written.first), norm(work), "Arbeitsordner")
      try expectEqual(Array(written.dropFirst()),
                      ["-p", "--output-format", "stream-json", "--verbose", "--", "Zeig mir die Dateien"], "Argumente")
      try expect(log.flashes.contains { $0.title == "Agent fertig" })
    },
    CheckCase("Harness echt: Fehlerstatus mit Fehlertext, und Stopp beendet den laufenden Prozess wirklich") {
      let failing = try fakeClaude("echo kaputt >&2\nexit 3")
      let (svc, _) = try realRig(script: failing.script)
      let s1 = await svc.startAgentRun(prompt: "x", directory: try folder())
      let r1 = try expectNotNil(s1.value, "Lauf")
      let f1 = await settled(svc, r1.id)
      let failed = try expectNotNil(f1, "Lauf")
      try expectEqual(failed.status, .failed)
      try expect((failed.error ?? "").contains("kaputt"), failed.error ?? "")
      let pidFile = try folder() + "/pid.txt"
      let sleeper = try fakeClaude("echo $$ > \"\(pidFile)\"\nexec sleep 60")
      let (svc2, _) = try realRig(script: sleeper.script)
      let s2start = await svc2.startAgentRun(prompt: "x", directory: try folder())
      let r2 = try expectNotNil(s2start.value, "Lauf")
      var pid: Int32 = 0
      for _ in 0..<200 {
        if let t = try? String(contentsOfFile: pidFile, encoding: .utf8), let p = Int32(t.trimmingCharacters(in: .whitespacesAndNewlines)) { pid = p; break }
        try? await Task.sleep(nanoseconds: 20_000_000)
      }
      try expect(pid > 0, "Prozess hat sich gemeldet")
      try expect(kill(pid, 0) == 0, "läuft")
      await svc2.stopAgentRun(r2.id)
      let s2 = await settled(svc2, r2.id)
      let stopped = try expectNotNil(s2, "Lauf")
      try expectEqual(stopped.status, .stopped)
      var gone = false
      for _ in 0..<100 { if kill(pid, 0) != 0 { gone = true; break }; try? await Task.sleep(nanoseconds: 20_000_000) }
      try expect(gone, "der Prozess ist nach dem Stopp weg")
    },
    CheckCase("Harness-Ausgabe: Text und Werkzeug werden kurze Schritte, das Ergebnis kommt mit Fehlerkennzeichen, Unsinn ist leer") {
      try expectEqual(AgentStream.parse(assistantText), [.step("Ich lese zuerst die Datei.")])
      try expectEqual(AgentStream.parse(assistantTool), [.step("Bash: swift test")])
      try expectEqual(AgentStream.parse(resultOK), [.result("Alle Tests laufen.", isError: false)])
      try expectEqual(AgentStream.parse(resultBad), [.result("", isError: true)])
      try expectEqual(AgentStream.parse("kein json"), [])
      try expectEqual(AgentStream.parse(#"{"type":"system","subtype":"init"}"#), [])
      let long = #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(String(repeating: "x", count: 400))"}]}}"#
      if case .step(let s)? = AgentStream.parse(long).first { try expect(s.count <= AgentStream.maxStepChars, "gekürzt") } else { try expect(false, "Schritt") }
    },
    CheckCase("Harness-Regeln: Auftrag und Arbeitsordner – nie leer, nie Systemordner, nie der ganze Rechner") {
      try expect(HarnessRules.promptProblem("  ") != nil)
      try expect(HarnessRules.promptProblem(String(repeating: "a", count: HarnessRules.maxPromptChars + 1)) != nil)
      try expect(HarnessRules.promptProblem("Räume den Ordner auf") == nil)
      let ok: (String) -> Bool = { _ in true }
      for bad in ["/", "/Volumes", "/Users", "/Users/me", "/System/Library", "/usr/bin", "/private/etc", "/Applications/X.app"] {
        try expect(HarnessRules.directoryProblem(bad, home: "/Users/me", isFolder: ok) != nil, bad)
      }
      try expect(HarnessRules.directoryProblem("/Volumes/New/Projekt", home: "/Users/me", isFolder: ok) == nil, "externe Platte ist erlaubt")
      try expect(HarnessRules.directoryProblem("/Users/me/Projekt", home: "/Users/me", isFolder: ok) == nil)
      try expect(HarnessRules.directoryProblem("/Users/me/Weg", home: "/Users/me", isFolder: { _ in false }) != nil, "fehlender Ordner")
    },
    CheckCase("Harness: Lauf startet im Ordner ohne Abkürzungen bei Freigaben, zeigt Schritte, endet mit Ergebnis und Meldung") {
      let launches = Box<[Launch]>([])
      let (svc, log) = try rig(process: { ScriptedAgentProcess(lines: [assistantText, assistantTool, resultOK]) }, launches: launches)
      let dir = try folder()
      let started = await svc.startAgentRun(prompt: "  -rf Tests laufen lassen  ", directory: dir)
      let run = try expectNotNil(started.value, started.errorMessage ?? "kein Lauf")
      let doneRaw = await settled(svc, run.id)
      let done = try expectNotNil(doneRaw, "Lauf")
      try expectEqual(done.status, .done)
      try expectEqual(done.steps, ["Ich lese zuerst die Datei.", "Bash: swift test"])
      try expectEqual(done.result, "Alle Tests laufen.")
      let l = try expectNotNil(launches.value.first, "Start")
      try expectEqual(l.dir, dir)
      try expect(!l.args.contains("--dangerously-skip-permissions") && !l.args.contains { $0.contains("bypass") }, "keine Rückfragen abgeschaltet")
      try expectEqual(l.args.suffix(2), ["--", "-rf Tests laufen lassen"], "Auftrag steht hinter „--“, getrimmt")
      try expect(l.args.starts(with: ["-p", "--output-format", "stream-json"]))
      try expect(log.flashes.contains { $0.title == "Agent fertig" }, "Meldung")
    },
    CheckCase("Harness: ohne claude, mit Fehlerstatus und bei Startfehler kommen klare deutsche Meldungen") {
      let (none, _) = try rig(locator: { nil }, process: { ScriptedAgentProcess(lines: []) })
      let r1 = await none.startAgentRun(prompt: "x", directory: try folder())
      try expect((r1.errorMessage ?? "").contains("nicht installiert"), r1.errorMessage ?? "")
      let (bad, log) = try rig(process: { ScriptedAgentProcess(lines: [assistantTool], status: 1, stderr: "boom") })
      let runRaw = (await bad.startAgentRun(prompt: "x", directory: try folder())).value
      let run = try expectNotNil(runRaw, "Lauf")
      let failedRaw = await settled(bad, run.id)
      let failed = try expectNotNil(failedRaw, "Lauf")
      try expectEqual(failed.status, .failed)
      try expectEqual(failed.error, "boom")
      try expect(log.flashes.contains { $0.title == "Agent gescheitert" })
      let rule = await bad.startAgentRun(prompt: "x", directory: "/System")
      try expect((rule.errorMessage ?? "").contains("Systemordner"))
    },
    CheckCase("Harness: Stopp beendet den Prozess ohne Meldung, höchstens zwei Läufe gleichzeitig") {
      let (svc, log) = try rig(process: { ScriptedAgentProcess(lines: [assistantText], blocking: true) })
      let dir = try folder()
      let aRaw = (await svc.startAgentRun(prompt: "a", directory: dir)).value
      let a = try expectNotNil(aRaw, "a")
      let bRaw = (await svc.startAgentRun(prompt: "b", directory: dir)).value
      let b = try expectNotNil(bRaw, "b")
      let third = await svc.startAgentRun(prompt: "c", directory: dir)
      try expect((third.errorMessage ?? "").contains("zwei Agenten"), third.errorMessage ?? "")
      await svc.stopAgentRun(a.id)
      let stoppedRaw = await settled(svc, a.id)
      let stopped = try expectNotNil(stoppedRaw, "a")
      try expectEqual(stopped.status, .stopped)
      try expect(!log.flashes.contains { $0.title.hasPrefix("Agent") }, "gestoppt: keine Meldung")
      await svc.stopAgentRun(b.id)
      _ = await settled(svc, b.id)
      let again = await svc.startAgentRun(prompt: "d", directory: dir)
      try expect(again.isOk, "nach dem Ende ist wieder Platz")
      if let id = again.value?.id { await svc.stopAgentRun(id); _ = await settled(svc, id) }
    },
  ] }
}
