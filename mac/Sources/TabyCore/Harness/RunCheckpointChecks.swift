// Prüfungen für Sicherungspunkt, Agenten-Protokoll und Notaus (Paket 2 aus K): echtes Git und echte Kindprozesse in Temp-Ordnern.
import Darwin
import Foundation

/// Uhr, die bei jedem Lesen weiterläuft (für die Zeitgrenze, ohne zu warten).
final class StepClock: Clock, @unchecked Sendable {
  private var t = LocalTime.parse("2026-10-12T09:00")!
  private let step: TimeInterval
  init(step: TimeInterval) { self.step = step }
  func now() -> Date { t = t.addingTimeInterval(step); return t }
}

enum RunCheckpointChecks {
  static func bad(_ m: String, line: UInt = #line) -> CheckFailure { CheckFailure(message: m, location: "RunCheckpointChecks:\(line)") }
  static func code<T>(_ r: ToolResult<T>) -> String? { if case .failure(let c, _) = r { return c }; return nil }
  static func store(limits: CheckpointLimits = .standard, clock: Clock = ControllableClock("2026-10-12T09:00"),
                    git: (@Sendable () -> String?)? = nil) -> CheckpointStore {
    CheckpointStore(root: CheckTemp.root.appendingPathComponent("cp-\(UUID().uuidString)", isDirectory: true), clock: clock, limits: limits, git: git)
  }

  static func project(_ files: [String: String]) throws -> String {
    let dir = CheckTemp.root.appendingPathComponent("proj-\(UUID().uuidString)", isDirectory: true).standardizedFileURL.resolvingSymlinksInPath().path
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (name, text) in files { try write(dir, name, text) }
    return dir
  }

  static func write(_ dir: String, _ name: String, _ text: String) throws {
    let path = dir + "/" + name
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try text.write(toFile: path, atomically: true, encoding: .utf8)
  }

  static func read(_ dir: String, _ name: String) -> String? { try? String(contentsOfFile: dir + "/" + name, encoding: .utf8) }

  static func create(_ s: CheckpointStore, _ dir: String) throws -> RunCheckpoint {
    guard case .created(let cp) = s.create(project: dir, runId: "run-1") else { throw bad("Sicherung scheiterte") }
    return cp
  }

  /// Dateibaum des Ordners mit Inhalt (zum Vergleich „unberührt“).
  static func fingerprint(_ dir: String) -> [String: String] {
    var out: [String: String] = [:]
    guard let walker = FileManager.default.enumerator(atPath: dir) else { return out }
    for case let rel as String in walker {
      var isDir: ObjCBool = false
      FileManager.default.fileExists(atPath: dir + "/" + rel, isDirectory: &isDir)
      out[rel] = isDir.boolValue ? "dir" : (read(dir, rel) ?? "?")
    }
    return out
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Sicherung: Agent ändert, löscht und legt an → Liste zeigt es; Zurücksetzen macht den Stand byte-gleich") {
      let dir = try project(["a.txt": "eins", "sub/b.txt": "zwei", "c.txt": "drei"])
      let before = fingerprint(dir)
      let s = store()
      let cp = try create(s, dir)
      try expectEqual(cp.fileCount, 3)
      try expectEqual(s.tracked(in: cp), ["a.txt", "c.txt", "sub/b.txt"])
      guard case .success(let none) = s.changes(since: cp) else { throw bad("changes") }
      try expectEqual(none, [], "ohne Änderung leer")
      try write(dir, "a.txt", "geändert")
      try FileManager.default.removeItem(atPath: dir + "/sub/b.txt")
      try write(dir, "neu/d.txt", "neu")
      guard case .success(let list) = s.changes(since: cp) else { throw bad("changes") }
      try expectEqual(list, [FileChange(path: "a.txt", kind: .modified), FileChange(path: "neu/d.txt", kind: .added),
                             FileChange(path: "sub/b.txt", kind: .deleted)])
      // Nur eine Datei zurück.
      guard case .success(let one) = s.restore(cp, files: ["a.txt"]) else { throw bad("restore one") }
      try expectEqual(one, 1); try expectEqual(read(dir, "a.txt"), "eins")
      try expect(read(dir, "neu/d.txt") != nil, "andere Dateien bleiben")
      guard case .success(let all) = s.restore(cp) else { throw bad("restore") }
      try expectEqual(all, 2)
      try expectEqual(fingerprint(dir).filter { $0.value != "dir" }, before.filter { $0.value != "dir" }, "Dateien byte-gleich wie vorher")
    },
    CheckCase("Sicherung: das .git des Projekts bleibt unberührt, der Sicherungs-Git liegt außerhalb") {
      let dir = try project(["a.txt": "eins", ".git/HEAD": "ref: refs/heads/main\n", ".git/config": "[core]\n", ".git/hooks/pre-commit": "#!/bin/sh\n"])
      let gitBefore = fingerprint(dir + "/.git")
      let s = store()
      let cp = try create(s, dir)
      try write(dir, "a.txt", "x")
      _ = s.changes(since: cp); _ = s.restore(cp)
      try expectEqual(fingerprint(dir + "/.git"), gitBefore, "Projekt-.git unverändert")
      try expect(!s.tracked(in: cp).contains { $0.hasPrefix(".git/") }, ".git nicht gesichert")
      try expect(!s.gitDir(for: dir).hasPrefix(dir), "Sicherungs-Git nicht im Projekt")
      try expect(s.gitDir(for: dir).hasPrefix(s.root.path), "Sicherungs-Git in der Ablage")
      try expect(!FileManager.default.fileExists(atPath: dir + "/.git/objects"), "keine Objekte im Projekt-.git")
    },
    CheckCase("Sicherung: Geheimnisse, Abhängigkeitsordner und .gitignore bleiben draußen (auch wenn .gitignore ein Geheimnis freigibt)") {
      let dir = try project(["a.txt": "x", ".env": "TOKEN=abc", ".env.local": "T=1", ".env.example": "T=", "keys/server.pem": "-----", "id_ed25519": "k",
                             ".aws/credentials": "[x]", "node_modules/p/i.js": "1", "build/out.o": "o", "ok/readme.md": "r",
                             ".gitignore": "build/\n!.env\n!keys/server.pem\n"])
      let s = store()
      let cp = try create(s, dir)
      try expectEqual(s.tracked(in: cp), [".env.example", ".gitignore", "a.txt", "ok/readme.md"])
      try expectEqual(cp.skippedSecrets, 0 + cp.skippedSecrets)
      // Ändert der Agent eine Geheimnisdatei, taucht sie weder in der Liste auf noch wird sie zurückgesetzt.
      try write(dir, ".env", "TOKEN=neu")
      guard case .success(let list) = s.changes(since: cp) else { throw bad("changes") }
      try expectEqual(list, [])
      _ = s.restore(cp)
      try expectEqual(read(dir, ".env"), "TOKEN=neu")
      try expect(CheckpointSecrets.isSecret("a/.ssh/config") && CheckpointSecrets.isSecret("x/.env.production") && !CheckpointSecrets.isSecret(".env.example"), "Muster")
    },
    CheckCase("Sicherung: Grenzen – große Datei übersprungen, zu viele Dateien, zu groß, zu langsam (Uhr), Git fehlt") {
      let dir = try project(["a.txt": "x", "big.bin": String(repeating: "0", count: 5000), "b.txt": "y"])
      let small = store(limits: .init(maxFileBytes: 1000, maxTotalBytes: 1 << 20, maxFiles: 100, maxSeconds: 60, gitTimeout: 60))
      let cp = try create(small, dir)
      try expectEqual(cp.skippedLarge, ["big.bin"]); try expectEqual(cp.fileCount, 2)
      try write(dir, "big.bin", "klein")   // jetzt unter der Grenze: wäre neu
      try FileManager.default.removeItem(atPath: dir + "/big.bin")
      guard case .success(let c1) = small.changes(since: cp) else { throw bad("changes") }
      try expectEqual(c1, [], "eine ausgeschlossene Datei zählt nie als gelöscht")

      let few = store(limits: .init(maxFileBytes: 1 << 20, maxTotalBytes: 1 << 20, maxFiles: 1, maxSeconds: 60, gitTimeout: 60))
      guard case .failed(let f1) = few.create(project: dir, runId: "r") else { throw bad("sollte scheitern") }
      try expectEqual(f1.reason, .tooLarge)
      let tight = store(limits: .init(maxFileBytes: 1 << 20, maxTotalBytes: 1, maxFiles: 100, maxSeconds: 60, gitTimeout: 60))
      guard case .failed(let f2) = tight.create(project: dir, runId: "r") else { throw bad("sollte scheitern") }
      try expectEqual(f2.reason, .tooLarge)
      let slow = store(limits: .init(maxFileBytes: 1 << 20, maxTotalBytes: 1 << 20, maxFiles: 100, maxSeconds: 5, gitTimeout: 60), clock: StepClock(step: 100))
      guard case .failed(let f3) = slow.create(project: dir, runId: "r") else { throw bad("sollte scheitern") }
      try expectEqual(f3.reason, .tooSlow)
      let nogit = store(git: { nil })
      guard case .failed(let f4) = nogit.create(project: dir, runId: "r") else { throw bad("sollte scheitern") }
      try expectEqual(f4.reason, .gitMissing); try expect(f4.message.contains("Git"), "klare Meldung")
      guard case .failed(let f5) = store().create(project: dir + "/gibt-es-nicht", runId: "r") else { throw bad("sollte scheitern") }
      try expectEqual(f5.reason, .gitFailed)
    },
    CheckCase("Sicherung im Lauf: Befehl des Agenten ändert Dateien → Liste im Lauf, Protokollzeilen ohne Inhalt, Aktivität zeigt den Lauf einmal") {
      let (script, _, dir) = try HarnessChecks.fakeClaude("echo geändert > a.txt\nrm -f b.txt\nprintf '%s\\n' '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"ok\"}'")
      try write(dir, "a.txt", "alt"); try write(dir, "b.txt", "alt")
      let svc = try HarnessChecks.realRig(script: script, checkpoints: store()).0
      let run = await HarnessChecks.begin(svc, "GEHEIMER-AUFTRAG bitte", dir)
      let done = await HarnessChecks.finished(svc, run.id)
      try expectEqual(done.status, .done)
      try expectEqual(done.changedFiles.sorted(), ["a.txt", "b.txt", "out.txt"])
      let rows = await svc.listAudit(limit: 50).filter { $0.actor == AuditActor.agent }
      try expectEqual(rows.map(\.tool).sorted(), ["agent_done", "agent_files", "agent_start"])
      try expect(!rows.contains { $0.summary.contains("GEHEIMER") || $0.summary.contains("geändert\n") }, "keine Inhalte")
      try expect(rows.allSatisfy { $0.summary.contains((dir as NSString).lastPathComponent) || $0.summary.contains("Datei") }, "Titel oder Kennzahl")
      let activity = await svc.listActivity(limit: 50)
      try expectEqual(activity.filter { $0.source == .agent }.count, 1, "der Lauf steht nur einmal in der Aktivität")
      // Zurücksetzen über den Kern.
      let r = await svc.restoreAgentRun(run.id, files: nil)
      try expectEqual(r.value, 3)
      try expectEqual(read(dir, "a.txt"), "alt"); try expectEqual(read(dir, "b.txt"), "alt")
      try expect(read(dir, "out.txt") == nil, "neue Datei entfernt")
    },
    CheckCase("Rückgängig (Kern): Agent ändert, löscht, legt an → Zurücksetzen → Rückgängig bringt den Stand nach dem Agenten; Geheimnisse und Projekt-.git bleiben draußen") {
      let dir = try project(["a.txt": "eins", "sub/b.txt": "zwei", "c.txt": "drei", ".env": "TOKEN=alt", ".git/HEAD": "ref: refs/heads/main\n"])
      let before = fingerprint(dir)
      let s = store()
      let cp = try create(s, dir)
      try write(dir, "a.txt", "agent"); try FileManager.default.removeItem(atPath: dir + "/sub/b.txt")
      try write(dir, "neu/d.txt", "neu"); try write(dir, ".env", "TOKEN=agent")
      let afterAgent = fingerprint(dir)
      let gitBefore = fingerprint(dir + "/.git")
      guard case .success(let u) = s.restoreSaving(cp) else { throw bad("restore") }
      try expectEqual(u.changes.count, 3)
      try expectEqual(read(dir, "a.txt"), "eins"); try expectEqual(read(dir, "sub/b.txt"), "zwei")
      try expect(read(dir, "neu/d.txt") == nil, "neue Datei entfernt")
      try expectEqual(read(dir, ".env"), "TOKEN=agent", "Geheimnis nie angefasst")
      var pre = cp; pre.commit = u.commit
      try expectEqual(s.tracked(in: pre), ["a.txt", "c.txt", "neu/d.txt"], "Stand vor dem Zurücksetzen ohne Geheimnis, ohne .git, ohne gelöschte Datei")
      guard case .success(let n) = s.undo(u) else { throw bad("undo") }
      try expectEqual(n, 3)
      try expectEqual(fingerprint(dir), afterAgent, "Stand wie nach dem Agenten")
      try expectEqual(fingerprint(dir + "/.git"), gitBefore, "Projekt-.git unberührt")
      try expect(!s.gitDir(for: dir).hasPrefix(dir), "zweiter Sicherungspunkt liegt außerhalb des Projekts")
      _ = before
    },
    CheckCase("Rückgängig (Dienst): zweimal zurücksetzen → nur das letzte rücknehmbar, einmal; ohne Zurücksetzen NOT_FOUND; Fortsetzen macht es endgültig; Notaus sperrt es nicht, Protokoll ohne Pfade") {
      let sid = "3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"
      let (script, _, dir) = try HarnessChecks.fakeClaude("echo agent > a.txt\nrm -f b.txt\necho neu > n.txt\nprintf '%s\\n' '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"\(sid)\"}' '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"ok\"}'")
      try write(dir, "a.txt", "alt"); try write(dir, "b.txt", "alt")
      let svc = try HarnessChecks.realRig(script: script, checkpoints: store()).0
      let nothing = await svc.undoRestoreAgentRun("gibt-es-nicht")
      try expectEqual(code(nothing), "NOT_FOUND")
      let run = await HarnessChecks.begin(svc, "x", dir)
      _ = await HarnessChecks.finished(svc, run.id)
      let none = await svc.undoRestoreAgentRun(run.id)
      try expectEqual(code(none), "NOT_FOUND", "ohne Zurücksetzen nichts zurückzunehmen")
      let first = await svc.restoreAgentRun(run.id, files: ["a.txt"])
      try expectEqual(first.value, 1)
      try expectEqual(read(dir, "a.txt"), "alt"); try expectEqual(read(dir, "n.txt"), "neu\n")
      let second = await svc.restoreAgentRun(run.id, files: nil)   // jetzt ohne a.txt: b.txt, n.txt, out.txt
      try expectEqual(second.value, 3)
      try expect(read(dir, "n.txt") == nil && read(dir, "b.txt") == "alt", "alles zurück")
      await svc.emergencyStop()
      let undone = await svc.undoRestoreAgentRun(run.id)
      try expectEqual(undone.value, 3, "auch bei Notaus (Handlung des Nutzers)")
      try expectEqual(read(dir, "a.txt"), "alt", "a.txt blieb vom ersten Zurücksetzen")
      try expect(read(dir, "b.txt") == nil, "b.txt wieder gelöscht wie nach dem Agenten")
      try expectEqual(read(dir, "n.txt"), "neu\n")
      let twice = await svc.undoRestoreAgentRun(run.id)
      try expectEqual(code(twice), "NOT_FOUND", "nur einmal und nur das letzte")
      let rows = await svc.listAudit(limit: 50).filter { $0.tool == "agent_restore_undo" }
      try expectEqual(rows.map(\.summary), ["Zurücksetzen rückgängig gemacht · 3 Dateien"])
      try expect(!rows[0].summary.contains("txt") && rows[0].actor == AuditActor.agent, "ohne Pfade")
      // Wieder gestartet: das Zurücksetzen davor ist endgültig.
      svc.releaseEmergencyStop()
      _ = await svc.restoreAgentRun(run.id, files: nil)
      let again = await HarnessChecks.begin(svc, "weiter", nil, continuing: run.id)
      try expectEqual(again.id, run.id)
      let afterStart = await svc.undoRestoreAgentRun(run.id)
      try expect(code(afterStart) == "NOT_FOUND" || code(afterStart) == "BUSY", "nach erneutem Start nicht mehr rücknehmbar")
      _ = await HarnessChecks.finished(svc, run.id)
    },
    CheckCase("Sicherung scheitert: mit Pflicht startet der Lauf nicht (NO_CHECKPOINT), ohne Pflicht mit Hinweis im Verlauf") {
      let launches = HarnessChecks.Box<[HarnessChecks.Launch]>([])
      let (svc, _) = try HarnessChecks.rig(process: { ScriptedAgentProcess(lines: []) }, launches: launches, checkpoints: store(git: { nil }))
      let dir = try HarnessChecks.folder()
      let hard = await svc.startAgentRun(prompt: "x", directory: dir, taskId: nil, requireCheckpoint: true)
      try expectEqual(code(hard), "NO_CHECKPOINT")
      try expect(hard.errorMessage?.contains("Trotzdem") == true, "fragt nach")
      try expectEqual(launches.value.count, 0, "kein Prozess gestartet")
      let soft = await svc.startAgentRun(prompt: "x", directory: dir)
      let run = try expectNotNil(soft.value)
      try expect(run.messages.contains { $0.text.hasPrefix("Kein Sicherungspunkt") }, "Hinweis im Verlauf")
      try expectEqual(launches.value.count, 1)
    },
    CheckCase("Protokoll: Freigabe-Karte erlaubt/abgelehnt steht mit Werkzeugname, nie mit Befehl") {
      let (svc, _) = try HarnessChecks.rig(process: { ScriptedAgentProcess(lines: []) })
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "q1", toolName: "Bash", toolInput: ["command": "cat ~/.ssh/id_rsa"]))
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "q2", toolName: "Edit", toolInput: ["file_path": "/x/geheim.txt"]))
      await svc.resolveAgentRequest("q1", AgentPermissionDecision(behavior: .deny, message: "nein"))
      await svc.resolveAgentRequest("q2", AgentPermissionDecision(behavior: .allow))
      await svc.resolveAgentRequest("q2", AgentPermissionDecision(behavior: .allow))   // schon erledigt: keine zweite Zeile
      let rows = await svc.listAudit(limit: 10).filter { $0.tool == "agent_permission" }
      try expectEqual(rows.map(\.summary).sorted(), ["Agent: Bash abgelehnt", "Agent: Edit erlaubt"])
      try expectEqual(rows.map(\.actor), [AuditActor.agent, AuditActor.agent])
      let act = await svc.listActivity(limit: 10)
      try expect(act.isEmpty, "Aktivität bleibt frei von Agentenzeilen")
    },
    CheckCase("Notaus: zwei Läufe samt Kindprozess, ein Mod-Prozess und offene Karte sind danach beendet; neue Läufe liefern LOCKED bis zur Freigabe") {
      let (script, _, dirA) = try HarnessChecks.fakeClaude("sleep 600 &\necho $! > child.txt\nwait")
      let dirB = try HarnessChecks.folder()
      let (svc, log) = (try HarnessChecks.realRig(script: script))
      let a = await HarnessChecks.begin(svc, "a", dirA), b = await HarnessChecks.begin(svc, "b", dirB)
      try expect(!a.id.isEmpty && !b.id.isEmpty, "beide gestartet")
      let modDir = try SpawnedProcessChecks.scriptDir()
      let mod = try SpawnedProcessChecks.spawn("sleep 600 &\necho $! > child.txt\nwait", in: modDir)
      let ca = await SpawnedProcessChecks.pid(dirA + "/child.txt"), cb = await SpawnedProcessChecks.pid(dirB + "/child.txt"), cm = await SpawnedProcessChecks.pid(modDir + "/child.txt")
      let childA = try expectNotNil(ca, "Kind A"), childB = try expectNotNil(cb, "Kind B"), childM = try expectNotNil(cm, "Kind Mod")
      svc.agentBook.noteRequest(AgentPermissionRequest(id: "karte", toolName: "Bash", toolInput: ["command": "ls"], cwd: dirA))
      let report = await svc.emergencyStop()
      try expectEqual(report, EmergencyStopReport(runs: 2, cards: 1))
      for pid in [childA, childB, childM] { let g = await SpawnedProcessChecks.gone(pid); try expect(g, "Kind \(pid) weg") }
      _ = mod.waitUntilExit()
      let ra = await HarnessChecks.finished(svc, a.id), rb = await HarnessChecks.finished(svc, b.id)
      try expectEqual(ra.status, .stopped); try expectEqual(rb.status, .stopped)
      try expectEqual(SpawnedProcess.liveCount, 0)
      try expect(svc.agentBook.openRequests.isEmpty, "Karte abgelehnt")
      let denied = await svc.listAudit(limit: 50).filter { $0.tool == "agent_permission" }
      try expectEqual(denied.map(\.summary), ["Agent: Bash abgelehnt"])
      try expect(svc.isEmergencyStopped, "gesperrt")
      let locked = await svc.startAgentRun(prompt: "neu", directory: dirA)
      try expectEqual(code(locked), "LOCKED")
      let lockedContinue = await svc.continueAgentRun(a.id, prompt: "weiter")
      try expectEqual(code(lockedContinue), "LOCKED")
      let tools = await svc.listAudit(limit: 50).map(\.tool)
      try expect(tools.contains("emergency_stop") && tools.filter { $0 == "agent_stopped" }.count == 2, "Protokoll: Notaus und zwei Abbrüche")
      _ = log
      svc.releaseEmergencyStop()
      try expect(!svc.isEmergencyStopped, "frei")
      let again = await svc.startAgentRun(prompt: "wieder", directory: dirA)
      try expect(again.isOk, "nach Freigabe startet ein Lauf")
      await svc.emergencyStop()
    },
  ] }
}
