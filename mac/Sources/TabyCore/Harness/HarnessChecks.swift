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
  struct Launch: @unchecked Sendable { var exe = ""; var args: [String] = []; var dir = ""; var set: [String: String] = [:]; var remove: [String] = [] }
  final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

  static func line(_ json: String) -> String { json }
  static let assistantText = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Ich lese zuerst die Datei.\nDann ändere ich sie."}]}}"#
  static let assistantTool = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"swift test"}}]}}"#
  static let resultOK = #"{"type":"result","subtype":"success","is_error":false,"result":"Alle Tests laufen."}"#
  static let resultBad = #"{"type":"result","subtype":"error_max_turns","is_error":true,"result":""}"#

  /// Lumi-Ordner der Prüfungen (nie der echte unter dem Benutzerordner); alle Arbeitsordner liegen darin.
  static let workspaceRoot = CheckTemp.root.appendingPathComponent("lumi-agenten-\(UUID().uuidString)", isDirectory: true).path

  static func folder() throws -> String {
    let url = URL(fileURLWithPath: workspaceRoot).appendingPathComponent("lumi-harness-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.standardizedFileURL.resolvingSymlinksInPath().path
  }

  @MainActor static func rig(locator: (@Sendable () -> String?)? = { "/usr/local/bin/claude" },
                             process: @escaping @Sendable () -> ScriptedAgentProcess,
                             launches: Box<[Launch]> = Box([]), checkpoints: CheckpointStore? = nil) throws -> (CoreServices, IntegrationEventLog) {
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = false
    opts.agentWorkspaceRoot = workspaceRoot
    opts.checkpoints = checkpoints
    opts.claudeLocator = locator
    opts.claudeVersionReader = { _ in nil }   // nie ein echtes Programm nach der Version fragen
    opts.agentProcessFactory = { exe, args, dir, set, remove in
      launches.value.append(Launch(exe: exe, args: args, dir: dir, set: set, remove: remove))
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

  @MainActor static func realRig(script: String, watch: AgentWatch? = nil, clock: Clock = ControllableClock("2026-10-12T09:00"),
                              checkpoints: CheckpointStore? = nil) throws -> (CoreServices, IntegrationEventLog) {
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock,
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = false
    opts.agentWorkspaceRoot = workspaceRoot
    opts.claudeVersionReader = { _ in nil }
    opts.agentWatch = watch
    opts.checkpoints = checkpoints
    opts.claudeLocator = { script }   // kein agentProcessFactory: der echte SystemAgentProcess startet das Skript
    let svc = try CoreServices(options: opts)
    let log = IntegrationEventLog()
    svc.subscribe { log.record($0) }
    return (svc, log)
  }

  @MainActor static func begin(_ svc: CoreServices, _ prompt: String, _ dir: String?, continuing id: String? = nil) async -> AgentRun {
    let r = if let id { await svc.continueAgentRun(id, prompt: prompt) } else { await svc.startAgentRun(prompt: prompt, directory: dir ?? "") }
    return r.value ?? AgentRun(id: "", prompt: r.errorMessage ?? "kein Lauf", directory: "", startedAt: "")
  }

  @MainActor static func finished(_ svc: CoreServices, _ id: String) async -> AgentRun {
    await settled(svc, id) ?? AgentRun(id: "", prompt: "Lauf fehlt", directory: "", startedAt: "")
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Lumi-Ordner: Agenten starten nur im Ordner und darin, nie außerhalb, über Verknüpfung oder ../") {
      let root = CheckTemp.root.appendingPathComponent("ws-\(UUID().uuidString)/\(AgentWorkspace.folderName)").path
      defer { try? FileManager.default.removeItem(atPath: (root as NSString).deletingLastPathComponent) }
      let ws = AgentWorkspace(root: root)
      try expect(!FileManager.default.fileExists(atPath: root), "not there yet")
      try ws.ensure()
      var isDir: ObjCBool = false
      try expect(FileManager.default.fileExists(atPath: root, isDirectory: &isDir) && isDir.boolValue, "ensure creates it")
      try expectEqual((try FileManager.default.attributesOfItem(atPath: root)[.posixPermissions] as? Int) ?? 0, 0o700)
      let outside = (root as NSString).deletingLastPathComponent + "/draussen"
      try FileManager.default.createDirectory(atPath: outside, withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: outside)
      try expect(ws.contains(root) && ws.contains(root + "/web") && !ws.contains(outside), "contains")
      try expect(!ws.contains(root + "/../draussen") && !ws.contains(root + "2") && !ws.contains(root + "/link"), "escapes")
      try expectEqual(ws.projectNameProblem(" "), "Gib dem Projektordner einen Namen.")
      try expect(ws.projectNameProblem("a/b") != nil && ws.projectNameProblem(".geheim") != nil, "slash, dot")
      let web = try ws.createProject(" web ")
      try expectEqual(web, root + "/web")
      try expectEqual(ws.projectNameProblem("web"), "Diesen Ordner gibt es schon.")
      try expect((try? ws.createProject("../x")) == nil, "no escape when creating")
      try FileManager.default.createDirectory(atPath: root + "/.versteckt", withIntermediateDirectories: true)
      try expectEqual(ws.projects(), ["web"], "direct subfolders, no hidden ones, no symlink to outside")

      var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                      keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
      opts.appleIntelligence = false
      opts.agentWorkspaceRoot = root
      opts.claudeLocator = { "/usr/local/bin/claude" }
      let launches = Box<[Launch]>([])
      opts.agentProcessFactory = { exe, args, dir, set, remove in
        launches.value.append(Launch(exe: exe, args: args, dir: dir, set: set, remove: remove))
        return ScriptedAgentProcess(lines: [resultOK])
      }
      let svc = try CoreServices(options: opts)
      for bad in [outside, root + "/link", root + "/../draussen", root + "/web/../../draussen"] {
        let r = await svc.startAgentRun(prompt: "x", directory: bad)
        try expectEqual(r.errorMessage, AgentWorkspace.refusal, bad)
      }
      for good in [root, web] {
        let r = await svc.startAgentRun(prompt: "x", directory: good)
        let run = try expectNotNil(r.value, r.errorMessage ?? good)
        _ = await settled(svc, run.id)
      }
      try expectEqual(launches.value.map(\.dir), [ws.path, AgentWorkspace.resolve(web)], "starts in root and project")
      for l in launches.value {
        let addDirs = l.args.indices.filter { l.args[$0] == "--add-dir" }.map { l.args[$0 + 1] }
        try expectEqual(addDirs, [ws.path], "--add-dir is the workspace")
      }
    },
    CheckCase("Agent-Hilfe: fehlende Anmeldung und fehlendes Claude Code bekommen einen Schritt-für-Schritt-Hinweis") {
      try expect(AgentSetupHelp.hint(for: "Please run /login · API Error") == AgentSetupHelp.loginNeeded, "login")
      try expect(AgentSetupHelp.hint(for: "Invalid API key") == AgentSetupHelp.loginNeeded, "invalid key")
      try expect(AgentSetupHelp.hint(for: "Netz kaputt") == nil, "other errors stay as they are")
      try expect(AgentSetupHelp.notFound.contains("claude.ai/download") && AgentSetupHelp.notFound.contains("Code"), "notFound")
      try expect(AgentSetupHelp.loginNeeded.contains("Bei Claude anmelden"), "login button named")
      try expect(AgentSetupHelp.loginNeeded.contains("anmeldung") && AgentSetupHelp.loginNeeded.contains("Ja"), "trust answer named")
      let script = AgentSetupHelp.loginScript(claudePath: "/Users/a b/Lib's/claude", workDir: "/x/Lumi Agenten/anmeldung")
      try expect(script.contains(#"'/Users/a b/Lib'\''s/claude' /login"#) && script.contains("cd '/x/Lumi Agenten/anmeldung' || exit 1"), script)
      let dir = CheckTemp.root.appendingPathComponent("login-\(UUID().uuidString)")
      let ws = AgentWorkspace(root: dir.appendingPathComponent(AgentWorkspace.folderName).path)
      try expect(ws.contains(ws.loginFolder) && ws.loginFolder != ws.root, "login folder inside the workspace")
      let url = try expectNotNil(AgentSetupHelp.writeLoginScript(folder: dir, workDir: ws.loginFolder, locate: { "/x/claude" }), "script written")
      let perms = (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0
      try expectEqual(perms, 0o700)
      try expect(try String(contentsOf: url, encoding: .utf8).contains("cd '\(ws.loginFolder)'"), "script starts in the login folder")
      try expect((try FileManager.default.contentsOfDirectory(atPath: ws.loginFolder)).isEmpty, "login folder exists and stays empty")
      try expect(!ws.projects().contains(AgentWorkspace.loginFolderName), "login folder is no project")
      try expect(AgentSetupHelp.writeLoginScript(folder: dir, workDir: ws.loginFolder, locate: { nil }) == nil, "no claude, no script")
      try? FileManager.default.removeItem(at: dir)
    },
    CheckCase("Harness-Suche: Claude Code aus der Claude-Desktop-App, neueste Version, ohne eigene Installation") {
      let tree = ["/r": ["2.1.9", "2.1.330", ".DS_Store", "2.0.99"], "/r/2.1.330": [".tmp", "abc123"], "/r/2.1.9": ["x"]]
      try expectEqual(HarnessLocator.desktopBundled(root: "/r", list: { tree[$0] ?? [] }),
                      "/r/2.1.330/abc123/claude.app/Contents/MacOS/claude")
      try expectEqual(HarnessLocator.desktopBundled(root: "/r", list: { _ in [] }), nil)
      let found = HarnessLocator.claudePath(isExecutable: { $0.hasSuffix("/MacOS/claude") }, shell: { nil })
      try expect(found == nil || found!.hasSuffix("/claude.app/Contents/MacOS/claude"), found ?? "")
    },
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
      let got = Array(written.dropFirst())
      try expect(got.starts(with: ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--permission-mode", "default"]), "Argumente \(got)")
      try expectEqual(Array(got.suffix(2)), ["--", "Zeig mir die Dateien"], "Auftrag hinter „--“")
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
      try expectEqual(AgentStream.parse(assistantText), [.step("Ich lese zuerst die Datei."), .text("Ich lese zuerst die Datei.\nDann ändere ich sie.")])
      try expectEqual(AgentStream.parse(assistantTool), [.step("Bash: swift test"), .tool(AgentToolDetail(name: "Bash", target: "swift test", input: "swift test"))])
      try expectEqual(AgentStream.parse(resultOK), [.result("Alle Tests laufen.", isError: false)])
      try expectEqual(AgentStream.parse(#"{"type":"result","subtype":"success","session_id":"abc-12345678","result":"ok"}"#), [.session("abc-12345678"), .result("ok", isError: false)])
      try expectEqual(AgentStream.parse(#"{"type":"system","subtype":"init","session_id":"abc-12345678"}"#), [.session("abc-12345678")])
      let edit = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"/p/a.swift"}},{"type":"tool_use","name":"Grep","input":{"pattern":"foo"}}]}}"#
      try expectEqual(AgentStream.parse(edit), [.step("Edit: /p/a.swift"), .tool(AgentToolDetail(name: "Edit", target: "/p/a.swift")), .changed("/p/a.swift"),
                                                .step("Grep: foo"), .tool(AgentToolDetail(name: "Grep", target: "foo"))])
      let longCmd = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"\#(String(repeating: "c", count: 200))"}}]}}"#
      if case .tool(let d)? = AgentStream.parse(longCmd).last, let t = d.target { try expect(t.count <= AgentStream.maxCommandChars, "Befehl gekürzt") } else { try expect(false, "Werkzeug") }
      try expectEqual(AgentStream.parse(resultBad), [.result("", isError: true)])
      try expectEqual(AgentStream.parse("kein json"), [])
      try expectEqual(AgentStream.parse(#"{"type":"system","subtype":"init"}"#), [])
      let long = #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(String(repeating: "x", count: 400))"}]}}"#
      if case .step(let s)? = AgentStream.parse(long).first { try expect(s.count <= AgentStream.maxStepChars, "gekürzt") } else { try expect(false, "Schritt") }
    },
    CheckCase("Harness-Ausgabe: Teil-Nachrichten strömen als Text, Edit/Write/Bash tragen ihre Eingabe, Ergebnisse sind gekürzt") {
      let delta = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hal"}}}"#
      try expectEqual(AgentStream.parse(delta), [.delta("Hal")])
      let jsonDelta = #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{"}}}"#
      try expectEqual(AgentStream.parse(jsonDelta), [], "Werkzeug-Eingabe strömt nicht")
      try expectEqual(AgentStream.parse(#"{"type":"stream_event","event":{"type":"message_start"}}"#), [])
      let edit = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/p/style.css","old_string":"a\nb\nc","new_string":"a\nB\nc\nd"}}]}}"#
      guard case .tool(let e)? = AgentStream.parse(edit).dropFirst().first else { throw CheckFailure(message: "Edit", location: "HarnessChecks") }
      try expectEqual(e.id, "t1"); try expectEqual(e.added, 2); try expectEqual(e.removed, 1)
      try expectEqual(e.input, "- b\n+ B\n  c\n+ d")
      try expectEqual(e.label, "Ändert style.css (+2 −1)")
      let write = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t2","name":"Write","input":{"file_path":"/p/index.html","content":"<h1>\n</h1>\n"}}]}}"#
      guard case .tool(let w)? = AgentStream.parse(write).dropFirst().first else { throw CheckFailure(message: "Write", location: "HarnessChecks") }
      try expectEqual(w.added, 2); try expectEqual(w.removed, 0); try expectEqual(w.label, "Schreibt index.html")
      try expect(w.input?.hasPrefix("+ <h1>") == true, w.input ?? "")
      let bash = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t3","name":"Bash","input":{"command":"npm test\necho ok"}}]}}"#
      guard case .tool(let b)? = AgentStream.parse(bash).dropFirst().first else { throw CheckFailure(message: "Bash", location: "HarnessChecks") }
      try expectEqual(b.target, "npm test"); try expectEqual(b.input, "npm test\necho ok"); try expectEqual(b.label, "Führt aus: npm test")
      let big = String(repeating: "x", count: 9000)
      let result = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t3","content":"\#(big)","is_error":true}]}}"#
      guard case .toolResult(let id, let out, let err)? = AgentStream.parse(result).first else { throw CheckFailure(message: "Ergebnis", location: "HarnessChecks") }
      try expectEqual(id, "t3"); try expect(err, "Fehler")
      try expect(out.count <= AgentToolDetail.maxChars + 20 && out.hasSuffix(AgentToolDetail.truncatedMark), "gekürzt")
      let parts = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t4","content":[{"type":"text","text":"eins"},{"type":"text","text":"zwei"}]}]}}"#
      try expectEqual(AgentStream.parse(parts), [.toolResult(id: "t4", output: "eins\nzwei", isError: false)])
      try expectEqual(AgentToolDetail.decode(e.encoded), e, "JSON hin und zurück")
      try expectEqual(AgentToolDetail.decode("a.swift"), nil, "alte Details bleiben Text")
    },
    CheckCase("Harness: Zeilen-Diff zählt +/−, große Änderungen ohne LCS") {
      let r = AgentLineDiff.diff("eins\nzwei\ndrei", "eins\nZWEI\ndrei\nvier")
      try expectEqual(r.added, 2); try expectEqual(r.removed, 1)
      try expectEqual(AgentLineDiff.diff("", "a\nb").added, 2)
      try expectEqual(AgentLineDiff.diff("a\nb", "").removed, 2)
      try expectEqual(AgentLineDiff.diff("gleich", "gleich").lines, [])
      let old = (0..<300).map { "a\($0)" }.joined(separator: "\n"), new = (0..<300).map { "b\($0)" }.joined(separator: "\n")
      let huge = AgentLineDiff.diff(old, new)
      try expectEqual(huge.added, 300); try expectEqual(huge.removed, 300)
      try expectEqual(AgentLineDiff.lineCount("a\nb\n"), 2)
    },
    CheckCase("Harness: Live-Text wächst in einer Nachricht, fertiger Block ersetzt ihn, Ergebnis landet am Werkzeug, Grenzen halten") {
      let work = try folder()
      func delta(_ t: String) -> String { #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(t)"}}}"# }
      let lines = [delta("Ich "), delta("lese."), #"{"type":"assistant","message":{"content":[{"type":"text","text":"Ich lese."}]}}"#,
                   #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"b1","name":"Bash","input":{"command":"ls"}}]}}"#,
                   #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"b1","content":"a.txt"}]}}"#,
                   delta("Abgebrochen mitten"), resultOK]
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: lines) })
      let done = await finished(svc, (await begin(svc, "a", work)).id)
      try expectEqual(done.messages.map(\.kind), [.user, .text, .tool, .text, .result])
      try expectEqual(done.messages[1].text, "Ich lese."); try expectEqual(done.messages[1].detail, nil)
      let tool = try expectNotNil(AgentToolDetail.decode(done.messages[2].detail), "Werkzeug")
      try expectEqual(tool.output, "a.txt"); try expect(!tool.running, "fertig")
      try expectEqual(done.messages[3].text, "Abgebrochen mitten"); try expectEqual(done.messages[3].detail, nil, "keine Marke nach dem Ende")
      var run = AgentRun(id: "x", prompt: "p", directory: "/w", startedAt: "2026-12-01T10:00")
      for _ in 0..<2000 { run.appendDelta("0123456789") }
      try expectEqual(run.messages.count, 1); try expect(run.messages[0].text.count <= AgentStream.maxTextChars, "Text gedeckelt")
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
    CheckCase("Harness-Start: Modus nie ohne Rückfrage-Schutz, Werkzeug-Regeln, deny, Sandbox, Reihenfolge vor dem Auftrag") {
      func plan(_ c: AgentConfig, key: String? = nil) throws -> AgentLaunch.Plan {
        switch AgentLaunch.claude(c, prompt: "Tu es", directory: "/tmp", workspace: "/ws", key: key) {
        case .success(let p): return p
        case .failure(let e): throw CheckFailure(message: e.message, location: "HarnessChecks")
        }
      }
      let expected: [AgentConfig.Mode: String] = [.ask: "default", .edits: "acceptEdits", .plan: "plan", .auto: "auto"]
      for m in AgentConfig.Mode.allCases {
        let a = try plan(AgentConfig(mode: m)).arguments
        let i = try expectNotNil(a.firstIndex(of: "--permission-mode"), "Modus")
        try expectEqual(a[i + 1], expected[m], "\(m)")
        try expect(!a.joined(separator: " ").contains("bypassPermissions") && !a.contains("dontAsk") && !a.contains("--dangerously-skip-permissions"), "nie ohne Schutz")
      }
      let p = try plan(AgentConfig(model: " opus ", systemPrompt: " Sei kurz. "))
      let a = p.arguments
      try expectEqual(Array(a.suffix(2)), ["--", "Tu es"], "„--“ direkt vor dem Auftrag")
      try expect(a.contains("--model") && a[a.firstIndex(of: "--model")! + 1] == "opus", "Modell getrimmt")
      try expect(a[a.firstIndex(of: "--append-system-prompt")! + 1] == "Sei kurz.", "Systemprompt")
      let at = a.firstIndex(of: "--allowedTools")!
      try expectEqual(Array(a[(at + 1)...].prefix { !$0.hasPrefix("--") }), ["Read", "Glob", "Grep"], "erlaubt: Web nie pauschal")
      let dt = a.firstIndex(of: "--disallowedTools")!
      try expectEqual(Array(a[(dt + 1)...].prefix(2)), ["Agent", "Task"], "verboten (Unteragenten heißen Agent und Task)")
      try expectEqual(Array(a.suffix(5)), ["--strict-mcp-config", "--setting-sources", "", "--", "Tu es"], "keine Einstellungsdateien, nur gewählte MCP, vor „--“")
      let allowedList = Array(a[(a.firstIndex(of: "--allowedTools")! + 1)...].prefix { !$0.hasPrefix("--") })
      try expect(!allowedList.contains("mcp__*"), "mcp nie in allowedTools")
      try expect(!a.contains("--max-budget-usd"), "Abo hat kein Budget")
      try expectEqual(a[a.firstIndex(of: "--max-turns")! + 1], "100", "Abo: Schritte statt Dollar (5 $ = 100 Schritte)")
      let json = a[a.firstIndex(of: "--settings")! + 1]
      let obj = try expectNotNil(try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], "JSON")
      let perms = try expectNotNil(obj["permissions"] as? [String: Any], "permissions")
      // Ziel geändert: deny enthält die Liste des Nutzers und zusätzlich die Sperren für Zugangsdaten (Paket 1).
      let deny = perms["deny"] as? [String] ?? []
      try expectEqual(Array(deny.prefix(AgentConfig.defaultDenyList.count)), AgentConfig.defaultDenyList, "deny aus der Liste zuerst")
      try expect(deny.contains("Read(~/.config/gh/**)") && deny.contains("Read(~/Library/Messages/**)"), "Zugangsdaten für das Read-Werkzeug gesperrt")
      try expectEqual(perms["ask"] as? [String], ["Edit", "Write", "NotebookEdit", "Bash", "WebSearch", "mcp__*"], "ask (Suche fragt immer)")
      let sb = try expectNotNil(obj["sandbox"] as? [String: Any], "sandbox")
      try expectEqual(sb["enabled"] as? Bool, true)
      try expectEqual(sb["allowUnsandboxedCommands"] as? Bool, false)
      let denyRead = (sb["filesystem"] as? [String: Any])?["denyRead"] as? [String] ?? []
      try expect(["~/.ssh", "~/Library/Keychains", "~/.aws", "~/.gnupg"].allSatisfy(denyRead.contains), "denyRead (alte Einträge bleiben)")
      var off = AgentConfig(sandbox: false, denyList: [" ", ""])
      off.toolRules = [:]
      let b = try plan(off).arguments
      try expect(b.contains("--settings"), "ask-Regeln bleiben")
      try expect(!(b[b.firstIndex(of: "--settings")! + 1]).contains("sandbox"), "ohne Sandbox")
      // Ziel geändert: leere Einträge fallen weiter weg; die Sperren für Zugangsdaten stehen immer in deny.
      let offJson = b[b.firstIndex(of: "--settings")! + 1]
      try expect(!offJson.contains(#"" ""#) && !offJson.contains(#""""#), "leere deny-Einträge fallen weg")
      let w = try plan(AgentConfig(allowedHosts: ["example.com"]))
      try expect(w.arguments.joined(separator: " ").contains(#""allowedDomains":["example.com"]"#), "Hosts")
      // Web erlaubt heißt nur: WebFetch für die Hosts der Liste.
      try expect(w.arguments.contains("WebFetch(domain:example.com)") && !w.arguments.contains("WebFetch"), "WebFetch nur für Hosts")
    },
    CheckCase("Harness-Start: Ordner, Abo, Schlüssel, Gateways, Budget und Codex") {
      func run(_ c: AgentConfig, key: String? = nil) -> Result<AgentLaunch.Plan, AgentLaunch.LaunchProblem> {
        AgentLaunch.claude(c, prompt: "x", directory: "/tmp", workspace: "/ws", key: key)
      }
      // Früher: allowedDirs wurden zu --add-dir und /System wurde abgelehnt. Jetzt zählt nur der Lumi-Ordner (Nutzerentscheidung),
      // gespeicherte allowedDirs werden ignoriert, auch ungültige.
      let work = try folder()
      guard case .success(let withDir) = run(AgentConfig(allowedDirs: [work, "/System"])) else { throw CheckFailure(message: "Ordner", location: "HarnessChecks") }
      let addDirs = withDir.arguments.indices.filter { withDir.arguments[$0] == "--add-dir" }.map { withDir.arguments[$0 + 1] }
      try expectEqual(addDirs, ["/ws"], "--add-dir only for the workspace")
      try expect(!withDir.arguments.contains(work) && !withDir.arguments.contains("/System"), "no extra dirs from allowedDirs")
      let wj = try expectNotNil(try? JSONSerialization.jsonObject(with: Data(withDir.arguments[withDir.arguments.firstIndex(of: "--settings")! + 1].utf8)) as? [String: Any], "JSON")
      let wfs = try expectNotNil((wj["sandbox"] as? [String: Any])?["filesystem"] as? [String: Any], "filesystem")
      try expectEqual(wfs["allowWrite"] as? [String], ["/ws"], "allowWrite")
      guard case .success(let sub) = run(AgentConfig(login: .subscription), key: "geheim-abo") else { throw CheckFailure(message: "Abo", location: "HarnessChecks") }
      try expectEqual(Set(sub.remove), ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "ANTHROPIC_CUSTOM_HEADERS",
                                        "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"], "Abo entfernt")
      try expect(sub.set.isEmpty, "Abo setzt nichts")
      for login in [AgentConfig.Login.apiKey, .langdock, .custom] {
        let r = run(AgentConfig(login: login, baseURL: "https://gw.example.com"), key: nil)
        guard case .failure(let e) = r else { throw CheckFailure(message: "\(login) ohne Schlüssel", location: "HarnessChecks") }
        try expect(e.message.hasPrefix("Für diese Anmeldung fehlt der Schlüssel"), e.message)
      }
      let secret = "sk-test-GEHEIM-123"
      guard case .success(let api) = run(AgentConfig(login: .apiKey, maxBudget: 2.5), key: secret) else { throw CheckFailure(message: "apiKey", location: "HarnessChecks") }
      try expectEqual(api.set, ["ANTHROPIC_API_KEY": secret])
      try expectEqual(Set(api.remove), ["ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"])
      try expect(!api.arguments.joined(separator: "\n").contains(secret), "Schlüssel nie in den Argumenten")
      let bi = try expectNotNil(api.arguments.firstIndex(of: "--max-budget-usd"), "Budget")
      try expectEqual(api.arguments[bi + 1], "2.50")
      guard case .success(let ld) = run(AgentConfig(login: .langdock), key: secret) else { throw CheckFailure(message: "langdock", location: "HarnessChecks") }
      try expectEqual(ld.set["ANTHROPIC_AUTH_TOKEN"], secret)
      try expectEqual(ld.set["ANTHROPIC_BASE_URL"], AgentLaunch.langdockBaseURL)
      try expect(!ld.arguments.joined(separator: "\n").contains(secret))
      guard case .success(let cu) = run(AgentConfig(login: .custom, baseURL: "http://localhost:4000"), key: secret) else { throw CheckFailure(message: "custom", location: "HarnessChecks") }
      try expectEqual(cu.set["ANTHROPIC_BASE_URL"], "http://localhost:4000")
      for bad in ["", "ftp://x.de", "kein url", "http://gw.example.com", "http://localhost.evil.com"] {
        guard case .failure = run(AgentConfig(login: .custom, baseURL: bad), key: secret) else { throw CheckFailure(message: "custom \(bad)", location: "HarnessChecks") }
      }
      guard case .failure = run(AgentConfig(login: .langdock, baseURL: "http://gw.example.com"), key: secret) else { throw CheckFailure(message: "langdock http", location: "HarnessChecks") }
      for (raw, want) in [("https://gw.example.com/v1", "https://gw.example.com"), ("https://gw.example.com/", "https://gw.example.com"),
                          ("https://gw.example.com/v1/", "https://gw.example.com"), ("http://127.0.0.1:4000/v1", "http://127.0.0.1:4000"),
                          ("http://[::1]:4000", "http://[::1]:4000"), ("https://gw.example.com/anthropic", "https://gw.example.com/anthropic")] {
        guard case .success(let n) = run(AgentConfig(login: .custom, baseURL: raw), key: secret) else { throw CheckFailure(message: "custom \(raw)", location: "HarnessChecks") }
        try expectEqual(n.set["ANTHROPIC_BASE_URL"], want, raw)
      }
      for bad in ["opus; rm", "--x", "a b", "-opus", "mo del"] {
        guard case .failure(let e) = run(AgentConfig(model: bad)) else { throw CheckFailure(message: "Modell \(bad)", location: "HarnessChecks") }
        try expectEqual(e.message, "Ungültiger Modellname.", bad)
      }
      for good in ["opus", "claude-sonnet-4-5", "anthropic.claude-3:0", "opus[1m]", ""] {
        guard case .success = run(AgentConfig(model: good)) else { throw CheckFailure(message: "Modell \(good)", location: "HarnessChecks") }
      }
      guard case .failure(let cx) = run(AgentConfig(kind: .codex, login: .chatgpt)) else { throw CheckFailure(message: "codex", location: "HarnessChecks") }
      try expectEqual(cx.message, "Codex kann Lumi noch nicht starten. Wähle Claude Code.")
    },
    CheckCase("Harness: Zeitgrenze stoppt den Lauf mit Fehlertext; ohne Schlüssel startet kein Lauf; Abo-Umgebung geht an den Start") {
      let launches = Box<[Launch]>([])
      var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                      keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
      opts.appleIntelligence = false; opts.agentWorkspaceRoot = workspaceRoot
      opts.claudeLocator = { "/usr/local/bin/claude" }
      opts.agentSleep = { _ in }   // die Grenze läuft sofort ab
      opts.agentProcessFactory = { exe, args, dir, set, remove in
        launches.value.append(Launch(exe: exe, args: args, dir: dir, set: set, remove: remove))
        return ScriptedAgentProcess(lines: [assistantText], blocking: true)
      }
      let svc = try await MainActor.run { try CoreServices(options: opts) }
      let started = await svc.startAgentRun(prompt: "x", directory: try folder())
      let run = try expectNotNil(started.value, started.errorMessage ?? "kein Lauf")
      let doneRaw = await settled(svc, run.id)
      let done = try expectNotNil(doneRaw, "Lauf")
      try expectEqual(done.status, .stopped)
      try expectEqual(done.error, "Zeitgrenze erreicht (30 Min)")
      let l = try expectNotNil(launches.value.first, "Start")
      try expect(Set(l.remove).isSuperset(of: ["ANTHROPIC_API_KEY", "ANTHROPIC_CUSTOM_HEADERS", "CLAUDE_CODE_USE_BEDROCK"]))
      _ = try svc.store.settings.update(SettingsPatch(agent: AgentConfig(login: .apiKey)))
      let none = await svc.startAgentRun(prompt: "x", directory: try folder())
      try expect((none.errorMessage ?? "").contains("fehlt der Schlüssel"), none.errorMessage ?? "")
      try expectEqual(launches.value.count, 1, "kein zweiter Start")
    },
    CheckCase("Harness: Schlüsselbund-Fehler ist eine eigene Meldung; Zeitgrenze setzt nur laufende Läufe; mehr als zwei gleichzeitige Starts gibt es nie") {
      struct Broken: Error {}
      final class ThrowingStore: ApiKeyStore, @unchecked Sendable {
        func get() throws -> String? { throw Broken() }
        func set(_ key: String) throws {}
        func delete() throws {}
        func hasKey() -> Bool { false }
      }
      var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T09:00"),
                                      keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
      opts.appleIntelligence = false; opts.agentWorkspaceRoot = workspaceRoot
      opts.claudeLocator = { "/usr/local/bin/claude" }
      opts.agentKeyStore = { _ in ThrowingStore() }
      opts.agentProcessFactory = { _, _, _, _, _ in ScriptedAgentProcess(lines: [], blocking: true) }
      let svc = try await MainActor.run { try CoreServices(options: opts) }
      _ = try svc.store.settings.update(SettingsPatch(agent: AgentConfig(login: .apiKey)))
      let dir = try folder()
      let broken = await svc.startAgentRun(prompt: "x", directory: dir)
      try expectEqual(broken.errorMessage, "Der Schlüsselbund hat den Schlüssel nicht herausgegeben.")
      // Der Platz wurde wieder freigegeben: nach dem Fehler sind noch zwei Läufe möglich.
      _ = try svc.store.settings.update(SettingsPatch(agent: AgentConfig(login: .subscription)))
      async let r1 = svc.startAgentRun(prompt: "1", directory: dir)
      async let r2 = svc.startAgentRun(prompt: "2", directory: dir)
      async let r3 = svc.startAgentRun(prompt: "3", directory: dir)
      async let r4 = svc.startAgentRun(prompt: "4", directory: dir)
      let results = await [r1, r2, r3, r4]
      try expectEqual(results.filter(\.isOk).count, 2, "genau zwei Läufe starten")
      try expectEqual(svc.agentBook.runningCount, 2)
      for r in results { if let id = r.value?.id { await svc.stopAgentRun(id); _ = await settled(svc, id) } }
      // Zeitgrenze nach dem Ende: kein Fehlertext mehr.
      let book = AgentRunBook()
      book.add(AgentRun(id: "a", prompt: "x", directory: dir, startedAt: "", status: .done), ScriptedAgentProcess(lines: []))
      try expect(!book.expire("a", message: "Zeitgrenze"), "fertiger Lauf bleibt unberührt")
      try expectEqual(book.runs.first?.error, nil)
      try expect(!book.wasStopped("a"))
      book.add(AgentRun(id: "b", prompt: "x", directory: dir, startedAt: ""), ScriptedAgentProcess(lines: []))
      try expect(book.expire("b", message: "Zeitgrenze"), "laufender Lauf läuft ab")
      try expect(book.wasStopped("b"))
    },
    CheckCase("Harness: Verlauf leeren entfernt beendete Läufe und lässt laufende stehen") {
      let book = AgentRunBook()
      book.add(AgentRun(id: "done", prompt: "x", directory: "/", startedAt: "", status: .done), ScriptedAgentProcess(lines: []))
      book.add(AgentRun(id: "live", prompt: "x", directory: "/", startedAt: ""), ScriptedAgentProcess(lines: []))
      book.clearFinished()
      try expectEqual(book.runs.map(\.id), ["live"])
    },
    CheckCase("Harness echt: ein Prozess, der SIGTERM ignoriert, wird nach 3 s mit SIGKILL beendet") {
      let pidFile = try folder() + "/pid.txt"
      let stubborn = try fakeClaude("trap '' TERM\necho $$ > \"\(pidFile)\"\nwhile :; do sleep 1; done")
      let (svc, _) = try realRig(script: stubborn.script)
      let startedRaw = await svc.startAgentRun(prompt: "x", directory: try folder())
      let started = try expectNotNil(startedRaw.value, "Lauf")
      var pid: Int32 = 0
      for _ in 0..<200 {
        if let t = try? String(contentsOfFile: pidFile, encoding: .utf8), let p = Int32(t.trimmingCharacters(in: .whitespacesAndNewlines)) { pid = p; break }
        try? await Task.sleep(nanoseconds: 20_000_000)
      }
      try expect(pid > 0, "Prozess hat sich gemeldet")
      await svc.stopAgentRun(started.id)
      try? await Task.sleep(nanoseconds: 1_000_000_000)
      try expect(kill(pid, 0) == 0, "nach 1 s lebt er noch (SIGTERM wird ignoriert)")
      var gone = false
      for _ in 0..<100 { if kill(pid, 0) != 0 { gone = true; break }; try? await Task.sleep(nanoseconds: 50_000_000) }
      try expect(gone, "nach SIGKILL weg")
    },
    CheckCase("Harness: ohne claude, mit Fehlerstatus und bei Startfehler kommen klare deutsche Meldungen") {
      let (none, _) = try rig(locator: { nil }, process: { ScriptedAgentProcess(lines: []) })
      let r1 = await none.startAgentRun(prompt: "x", directory: try folder())
      try expect((r1.errorMessage ?? "").contains("nicht gefunden") && (r1.errorMessage ?? "").contains("Claude-App"), r1.errorMessage ?? "")
      let (bad, log) = try rig(process: { ScriptedAgentProcess(lines: [assistantTool], status: 1, stderr: "boom") })
      let runRaw = (await bad.startAgentRun(prompt: "x", directory: try folder())).value
      let run = try expectNotNil(runRaw, "Lauf")
      let failedRaw = await settled(bad, run.id)
      let failed = try expectNotNil(failedRaw, "Lauf")
      try expectEqual(failed.status, .failed)
      try expectEqual(failed.error, "boom")
      try expect(log.flashes.contains { $0.title == "Agent gescheitert" })
      // Früher kam hier die Systemordner-Meldung; /System liegt außerhalb des Lumi-Ordners, also greift dessen Meldung zuerst.
      let rule = await bad.startAgentRun(prompt: "x", directory: "/System")
      try expectEqual(rule.errorMessage, AgentWorkspace.refusal)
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
    CheckCase("Harness echt: Verlauf in Reihenfolge, Sitzung gelesen, geänderte Dateien eindeutig und relativ, Fortsetzung mit --resume") {
      let work = try folder()
      func tool(_ name: String, _ input: String) -> String { #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"\#(name)","input":\#(input)}]}}"# }
      let lines = [
        #"{"type":"system","subtype":"init","session_id":"3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"}"#, assistantText,
        tool("Read", #"{"file_path":"\#(work)/a.swift"}"#), tool("Edit", #"{"file_path":"\#(work)/a.swift"}"#),
        tool("Write", #"{"file_path":"\#(work)/sub/b.txt"}"#), tool("Edit", #"{"file_path":"\#(work)/a.swift"}"#),
        tool("Bash", #"{"command":"swift test"}"#), tool("WebFetch", #"{"url":"https://example.org"}"#), tool("TodoWrite", "{}"),
        #"{"type":"result","subtype":"success","is_error":false,"session_id":"3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b","result":"Fertig."}"#,
      ]
      let fake = try fakeClaude(lines.map { "printf '%s\\n' '\($0)'" }.joined(separator: "\n"))
      let (svc, _) = try realRig(script: fake.script)
      let run = (await begin(svc, "Mach es", work))
      let done = (await finished(svc, run.id))
      try expectEqual(done.status, .done, done.error ?? "")
      try expectEqual(done.messages.map(\.kind), [.user, .text, .tool, .tool, .tool, .tool, .tool, .tool, .tool, .result])
      try expectEqual(done.messages.map(\.id), Array(0..<10), "fortlaufende ids")
      try expectEqual(done.messages.first?.text, "Mach es")
      try expectEqual(done.messages[2].text, "Liest a.swift"); try expectEqual(AgentToolDetail.decode(done.messages[2].detail)?.target, "a.swift")
      try expectEqual(done.messages[3].text, "Ändert a.swift"); try expectEqual(AgentToolDetail.decode(done.messages[4].detail)?.target, "sub/b.txt")
      try expectEqual(done.messages[6].text, "Führt aus: swift test"); try expectEqual(AgentToolDetail.decode(done.messages[6].detail)?.target, "swift test")
      try expectEqual(done.messages[7].text, "Öffnet https://example.org")
      try expectEqual(done.messages[8].text, "Aktualisiert die Aufgabenliste")
      try expectEqual(done.messages.last?.text, "Fertig.")
      try expectEqual(done.sessionId, "3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b")
      try expectEqual(done.changedFiles, ["a.swift", "sub/b.txt"])
      let again = (await begin(svc, "Und jetzt Tests", nil, continuing: run.id))
      try expectEqual(again.id, run.id, "derselbe Lauf")
      let done2 = (await finished(svc, run.id))
      try expectEqual(done2.messages.filter { $0.kind == .user }.map(\.text), ["Mach es", "Und jetzt Tests"])
      try expectEqual(svc.agentBook.runs.count, 1)
      let written = try String(contentsOfFile: fake.out, encoding: .utf8).split(separator: "\n").map(String.init)
      let r = try expectNotNil(written.firstIndex(of: "--resume=3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"), "--resume= \(written)")
      try expectEqual(Array(written.suffix(2)), ["--", "Und jetzt Tests"])
      try expect(r < written.count - 2, "--resume= steht vor „--“")
    },
    CheckCase("Harness-Sicherheit: Sitzung nur als UUID, Modell ohne führenden Bindestrich, --resume= als ein Argument vor „--“") {
      let uuid = "3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"
      try expect(AgentLaunch.validSession(uuid), "gültige UUID")
      for bad in ["-" + uuid.dropFirst(), uuid + "\n", "sess-1234abcd", "--help", ""] { try expect(!AgentLaunch.validSession(bad), "abgelehnt: \(bad)") }
      try expect(!AgentLaunch.validModel("-x"), "Modell mit Bindestrich vorn")
      try expect(!AgentLaunch.validModel("opus\n"), "Modell mit Zeilenumbruch")
      try expect(AgentLaunch.validModel("claude-opus-4:1m"), "gültiges Modell")
      guard case .success(let plan) = AgentLaunch.claude(AgentConfig(), prompt: "x", directory: "/tmp", workspace: "/ws", key: nil, resume: uuid) else { throw CheckFailure(message: "Plan", location: "HarnessChecks") }
      let r = try expectNotNil(plan.arguments.firstIndex(of: "--resume=" + uuid), "--resume=")
      try expect(r < plan.arguments.firstIndex(of: "--")!, "vor „--“")
      try expect(!plan.arguments.contains("--resume"), "kein getrenntes --resume")
      if case .success = AgentLaunch.claude(AgentConfig(), prompt: "x", directory: "/tmp", workspace: "/ws", key: nil, resume: "-" + uuid.dropFirst()) { try expect(false, "führender Bindestrich") }
    },
    CheckCase("Harness-Ausgabe: Steuer- und Bidi-Zeichen werden ersetzt, Zeilenumbruch und Tab bleiben") {
      let line = #"{"type":"assistant","message":{"content":[{"type":"text","text":"a\u001b[31mb\u202Ec\nd\te"}]}}"#
      try expectEqual(AgentStream.parse(line), [.step("a\u{FFFD}[31mb\u{FFFD}c"), .text("a\u{FFFD}[31mb\u{FFFD}c\nd\te")])
    },
    CheckCase("Harness: Stopp schreibt „Gestoppt.“, Pfade außerhalb sind gekennzeichnet, Ergebnis wiederholt keinen Text") {
      let work = try folder()
      let other = try folder()
      let edit = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"\#(other)/x.txt"}}]}}"#
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: [assistantText, edit], blocking: true) })
      let run = await begin(svc, "a", work)
      await svc.stopAgentRun(run.id)
      let stoppedRaw = await settled(svc, run.id)
      let stopped = try expectNotNil(stoppedRaw, "Lauf")
      try expectEqual(stopped.status, .stopped)
      try expectEqual(stopped.messages.filter { $0.kind == .error }.map(\.text), ["Gestoppt."])
      try expectEqual(stopped.changedFiles.count, 1)
      try expect(stopped.changedFiles[0].hasPrefix("außerhalb: "), stopped.changedFiles[0])
      let dup = #"{"type":"result","subtype":"success","result":"Ich lese zuerst die Datei.\nDann ändere ich sie."}"#
      let (svc2, _) = try rig(process: { ScriptedAgentProcess(lines: [assistantText, dup]) })
      let done = await finished(svc2, (await begin(svc2, "b", work)).id)
      try expectEqual(done.messages.map(\.kind), [.user, .text])
    },
    CheckCase("Harness: höchstens 200 Nachrichten (die ältesten fallen weg), ids bleiben aufsteigend") {
      let many = (0..<250).map { #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"echo \#($0)"}}]}}"# } + [resultOK]
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: many) })
      let run = (await begin(svc, "viel", try folder()))
      let done = (await finished(svc, run.id))
      try expectEqual(done.messages.count, AgentRun.maxMessages)
      try expectEqual(done.messages.last?.kind, .result)
      try expectEqual(done.messages.last?.id, 251)
      try expect(zip(done.messages, done.messages.dropFirst()).allSatisfy { $0.id < $1.id }, "aufsteigend")
    },
    CheckCase("Harness: Freigabe-Entscheidung landet im Verlauf des Laufs mit passendem Ordner, sonst nirgends") {
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: [assistantText], blocking: true) })
      let dir = try folder()
      let run = (await begin(svc, "a", dir))
      let input = try expectNotNil(JSONValue.parse(#"{"command":"rm -rf build"}"#), "json")
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "r1", toolName: "Bash", toolInput: input, cwd: dir))
      await svc.resolveAgentRequest("r1", AgentPermissionDecision(behavior: .allow))
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "r2", toolName: "Bash", toolInput: input, cwd: dir + "/sub"))
      await svc.resolveAgentRequest("r2", AgentPermissionDecision(behavior: .deny, message: "Nein"))
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "r3", toolName: "Bash", toolInput: input, cwd: "/Volumes/anderswo"))
      await svc.resolveAgentRequest("r3", AgentPermissionDecision(behavior: .allow))
      await svc.resolveAgentRequest("unbekannt", AgentPermissionDecision(behavior: .allow))
      let cur = try expectNotNil(svc.agentBook.runs.first { $0.id == run.id }, "Lauf")
      try expectEqual(cur.messages.filter { $0.kind == .approval }.map(\.text), ["Erlaubt: Bash rm -rf build", "Abgelehnt: Bash rm -rf build"])
      await svc.stopAgentRun(run.id); _ = await settled(svc, run.id)
    },
    CheckCase("Harness: Fortsetzen scheitert bei laufendem Lauf, ohne Sitzung, mit ungültiger Sitzung oder leerem Auftrag") {
      let resultWith = { (sid: String) in #"{"type":"result","subtype":"success","session_id":"\#(sid)","result":"ok"}"# }
      let launches = Box<[Launch]>([])
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: [assistantText], blocking: true) }, launches: launches)
      let dir = try folder()
      let live = (await begin(svc, "a", dir))
      let busy = await svc.continueAgentRun(live.id, prompt: "weiter")
      try expect((busy.errorMessage ?? "").contains("arbeitet noch"), busy.errorMessage ?? "")
      await svc.stopAgentRun(live.id); _ = await settled(svc, live.id)
      let none = await svc.continueAgentRun(live.id, prompt: "weiter")
      try expect((none.errorMessage ?? "").contains("keine Sitzung"), none.errorMessage ?? "")
      let (svc2, _) = try rig(process: { ScriptedAgentProcess(lines: [resultWith("-bad-0000-0000-0000-000000000000")]) }, launches: launches)
      let bad = (await begin(svc2, "a", dir))
      _ = await settled(svc2, bad.id)
      let before = launches.value.count
      let invalid = await svc2.continueAgentRun(bad.id, prompt: "weiter")
      try expect(!invalid.isOk, "ungültige Sitzung")
      let (svc3, _) = try rig(process: { ScriptedAgentProcess(lines: [resultWith("3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b")]) }, launches: launches)
      let good = (await begin(svc3, "a", dir))
      _ = await settled(svc3, good.id)
      let empty = await svc3.continueAgentRun(good.id, prompt: "  ")
      try expect(!empty.isOk, "leerer Auftrag")
      try expectEqual(launches.value.count, before + 1, "bei Fehlern wird nichts gestartet")
      let ok = await svc3.continueAgentRun(good.id, prompt: "weiter")
      try expect(ok.isOk, ok.errorMessage ?? "")
      let args = try expectNotNil(launches.value.last?.args, "Start")
      let r = try expectNotNil(args.firstIndex(of: "--resume=3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"), "--resume=")
      try expectEqual(Array(args.suffix(2)), ["--", "weiter"])
      try expect(r < args.count - 2)
      _ = await settled(svc3, good.id)
    },
    CheckCase("Harness-Sicherheit (Paket 1): Standard-Konfig enthält alle Schlüssel, Web nie pauschal, nur gewählte MCP, Gedächtnis nur lesbar, Hook eigen") {
      func plan(_ c: AgentConfig = AgentConfig(), memory: String? = nil, version: AgentLaunch.ClaudeVersion = .ok,
                hook: (relay: String, socket: String)? = nil) throws -> AgentLaunch.Plan {
        switch AgentLaunch.claude(c, prompt: "x", directory: "/tmp", workspace: "/ws", key: nil, memoryDir: memory, version: version, hook: hook) {
        case .success(let p): return p
        case .failure(let e): throw CheckFailure(message: e.message, location: "HarnessChecks")
        }
      }
      func settings(_ p: AgentLaunch.Plan) throws -> JSONValue {
        try expectNotNil(p.arguments.firstIndex(of: "--settings").flatMap { JSONValue.parse(p.arguments[$0 + 1]) }, "Einstellungen")
      }
      let p = try plan(memory: "/vault/Lumi", hook: ("/App/taby-hook-relay", "/data/sock"))
      let j = try settings(p)
      try expectEqual(j["permissions"]?["blockReadsOutsideWorkingDirectories"]?.boolValue, true, "Lesen außerhalb gesperrt")
      try expectEqual(j["sandbox"]?["failIfUnavailable"]?.boolValue, true, "Sandbox-Pflicht")
      try expectEqual(j["sandbox"]?["network"]?["strictAllowlist"]?.boolValue, true, "strenge Netzliste")
      try expectEqual(j["sandbox"]?["credentials"]?["preset"]?.stringValue, "standard", "Credentials-Preset")
      let files = j["sandbox"]?["credentials"]?["files"]?.arrayValue?.compactMap { $0["path"]?.stringValue } ?? []
      for must in ["~/.config/gh", "~/Library/Messages", "~/Library/Mail", "~/Library/Cookies", "~/Library/Application Support/Taby",
                   "~/Library/Application Support/Google/Chrome", "~/Library/Safari", "~/.npmrc", "~/.docker", "~/.kube", "~/.netrc"] {
        try expect(files.contains(must), "gesperrt: \(must)")
      }
      try expect(j["sandbox"]?["filesystem"]?["denyWrite"]?.arrayValue?.compactMap(\.stringValue).contains("**/.git/hooks") == true, ".git/hooks nicht beschreibbar")
      let a = p.arguments
      let allowed = Array(a[(a.firstIndex(of: "--allowedTools")! + 1)...].prefix { !$0.hasPrefix("--") })
      try expect(!allowed.contains("WebFetch") && !allowed.contains("WebSearch"), "web steht nicht in --allowedTools")
      try expect(j["permissions"]?["ask"]?.arrayValue?.compactMap(\.stringValue).contains("WebSearch") == true, "Suche fragt")
      try expect(a.contains("--strict-mcp-config") && !a.contains("--mcp-config"), "nur gewählte MCP (hier keine)")
      try expectEqual(Array(a.suffix(5)), ["--strict-mcp-config", "--setting-sources", "", "--", "x"], "keine Einstellungsdateien")
      try expect(!a.contains("user"), "Nutzereinstellungen nicht geladen")
      // Gedächtnis: lesbar (--add-dir), aber nie schreibbar.
      let write = j["sandbox"]?["filesystem"]?["allowWrite"]?.arrayValue?.compactMap(\.stringValue) ?? []
      try expectEqual(write, ["/ws"], "Gedächtnis-Ordner nicht in allowWrite")
      try expect(j["sandbox"]?["filesystem"]?["denyWrite"]?.arrayValue?.compactMap(\.stringValue).contains("/vault/Lumi") == true, "Gedächtnis in denyWrite")
      try expect(j["permissions"]?["deny"]?.arrayValue?.compactMap(\.stringValue).contains("Edit(//vault/Lumi/**)") == true, "Schreib-Regel verboten")
      // Hook: eigener Eintrag in den Einstellungen des Laufs, nur PermissionRequest.
      let cmd = j["hooks"]?["PermissionRequest"]?.arrayValue?.first?["hooks"]?.arrayValue?.first?["command"]?.stringValue
      try expectEqual(cmd, "'/App/taby-hook-relay' '/data/sock'", "Lumi-Hook in den eigenen Einstellungen")
      let noHook = try settings(plan())
      try expect(noHook["hooks"] == nil, "ohne Relay kein Hook")
      // Web mit Hosts: nur WebFetch(domain:…), Fremdes wird verworfen.
      let w = try plan(AgentConfig(allowedHosts: ["example.com", "*.npmjs.org", "evil.com) Bash(*", " ", "a b"]))
      let wa = Array(w.arguments[(w.arguments.firstIndex(of: "--allowedTools")! + 1)...].prefix { !$0.hasPrefix("--") })
      try expectEqual(wa, ["Read", "Glob", "Grep", "WebFetch(domain:example.com)", "WebFetch(domain:*.npmjs.org)"], "nur gültige Hosts")
      // Ordner unter einem gesperrten Pfad (Vault in ~/Documents) bleibt lesbar.
      let vault = NSHomeDirectory() + "/Documents/Vault/Lumi"
      let jv = try settings(plan(memory: vault))
      try expect(jv["sandbox"]?["filesystem"]?["denyRead"]?.arrayValue?.compactMap(\.stringValue).contains("~/Documents") == false, "Vault-Ordner nicht ausgesperrt")
      try expect(j["sandbox"]?["filesystem"]?["denyRead"]?.arrayValue?.compactMap(\.stringValue).contains("~/Documents") == true, "sonst gesperrt")
      // Auto-Modus nur mit Sandbox.
      if case .success = AgentLaunch.claude(AgentConfig(mode: .auto, sandbox: false), prompt: "x", directory: "/tmp", workspace: "/ws", key: nil) { try expect(false, "auto ohne Sandbox") }
      let auto = try settings(plan(AgentConfig(mode: .auto)))
      try expectEqual(auto["sandbox"]?["network"]?["strictAllowlist"]?.boolValue, true, "auto mit strenger Netzliste")
    },
    CheckCase("Harness-Sicherheit (Paket 1): Versionsprüfung zu alt / nicht lesbar / ok") {
      try expectEqual(AgentLaunch.ClaudeVersion.check("2.1.341 (Claude Code)\n"), .ok)
      try expectEqual(AgentLaunch.ClaudeVersion.check("2.2.0"), .ok)
      try expectEqual(AgentLaunch.ClaudeVersion.check("3.0.1 (Claude Code)"), .ok)
      try expectEqual(AgentLaunch.ClaudeVersion.check("2.1.340 (Claude Code)"), .tooOld("2.1.340"))
      try expectEqual(AgentLaunch.ClaudeVersion.check("1.0.128"), .tooOld("1.0.128"))
      try expectEqual(AgentLaunch.ClaudeVersion.check(nil), .unreadable)
      try expectEqual(AgentLaunch.ClaudeVersion.check("kaputt"), .unreadable)
      guard case .failure(let e) = AgentLaunch.claude(AgentConfig(), prompt: "x", directory: "/tmp", workspace: "/ws", key: nil, version: .tooOld("2.0.1")) else {
        throw CheckFailure(message: "zu alt muss ablehnen", location: "HarnessChecks")
      }
      try expect(e.message.contains("2.0.1") && e.message.contains("2.1.341") && e.message.contains("claude update"), e.message)
      // Nicht lesbar: Start nicht blockiert, nur alte Schlüssel (kein Schlüssel, den eine alte Version still ignorieren würde).
      guard case .success(let p) = AgentLaunch.claude(AgentConfig(), prompt: "x", directory: "/tmp", workspace: "/ws", key: nil, version: .unreadable) else {
        throw CheckFailure(message: "unlesbar darf nicht blockieren", location: "HarnessChecks")
      }
      let json = p.arguments[p.arguments.firstIndex(of: "--settings")! + 1]
      for neu in ["failIfUnavailable", "strictAllowlist", "\"credentials\"", "blockReadsOutsideWorkingDirectories"] { try expect(!json.contains(neu), "kein \(neu)") }
      for alt in ["allowUnsandboxedCommands", "denyRead", "denyWrite", "allowedDomains"] { try expect(json.contains(alt), "weiter \(alt)") }
      // Über den Dienst: Version nicht lesbar (Attrappe liefert nil) blockiert den Start nicht.
      let launches = Box<[Launch]>([])
      let (svc, _) = try rig(process: { ScriptedAgentProcess(lines: [resultOK]) }, launches: launches)
      let dir = try folder()
      let ok = await begin(svc, "a", dir)
      try expect(ok.id != "", "Version nicht lesbar: Start läuft")
      _ = await settled(svc, ok.id)
    },
    CheckCase("Harness-Sicherheit (Paket 1): Umgebung des Kindprozesses ohne GITHUB_TOKEN & Co., mit Anmeldung") {
      let parent = ["HOME": "/Users/x", "PATH": "/usr/bin", "LANG": "de_DE.UTF-8", "TMPDIR": "/tmp/x", "GITHUB_TOKEN": "ghp_geheim", "GH_TOKEN": "g",
                    "AWS_SECRET_ACCESS_KEY": "a", "NPM_TOKEN": "n", "SSH_AUTH_SOCK": "/s", "ANTHROPIC_API_KEY": "alt", "ANTHROPIC_BASE_URL": "https://x"]
      let env = SystemAgentProcess.childEnvironment(parent: parent, setEnv: ["ANTHROPIC_API_KEY": "neu"], removeEnv: ["ANTHROPIC_BASE_URL"])
      for name in ["GITHUB_TOKEN", "GH_TOKEN", "AWS_SECRET_ACCESS_KEY", "NPM_TOKEN", "SSH_AUTH_SOCK"] { try expect(env[name] == nil, "\(name) nicht vererbt") }
      try expectEqual(env["HOME"], "/Users/x"); try expectEqual(env["LANG"], "de_DE.UTF-8"); try expectEqual(env["TMPDIR"], "/tmp/x")
      try expectEqual(env["ANTHROPIC_API_KEY"], "neu", "Anmeldung gesetzt")
      try expect(env["ANTHROPIC_BASE_URL"] == nil, "entfernt")
      try expect(env["PATH"]?.hasSuffix(":/usr/bin") == true, "PATH bleibt")
      // Grenze Prozess: ein echtes Kind sieht die Variable nicht, auch wenn der Elternprozess sie hat.
      setenv("GITHUB_TOKEN", "ghp_pruefung", 1); defer { unsetenv("GITHUB_TOKEN") }
      let script = CheckTemp.root.appendingPathComponent("env-\(UUID().uuidString).sh").path
      try "#!/bin/sh\nprintf '%s' \"${GITHUB_TOKEN:-leer}\"\n".write(toFile: script, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
      let child = try SystemAgentProcess(executable: script, arguments: [], directory: "/tmp")
      var out = ""
      for await l in child.lines { out += l }
      _ = await child.wait()
      try expectEqual(out, "leer", "Kindprozess sieht GITHUB_TOKEN nicht")
    },
  ] + TaskAgentChecks.cases + SpawnedProcessChecks.cases + RunCheckpointChecks.cases + EmergencyStopAllChecks.cases }
}
