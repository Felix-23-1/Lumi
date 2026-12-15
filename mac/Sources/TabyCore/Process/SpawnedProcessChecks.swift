// Prüfungen für den gemeinsamen Starter: echte Kindprozesse mit kleinen Shell-Skripten im Temp-Ordner.
import Darwin
import Foundation

enum SpawnedProcessChecks {
  static func scriptDir() throws -> String {
    let dir = CheckTemp.root.appendingPathComponent("spawn-\(UUID().uuidString)", isDirectory: true).path
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
  }

  static func spawn(_ body: String, in dir: String, limits: SpawnedProcess.Limits = .init()) throws -> SpawnedProcess {
    let script = dir + "/run.sh"
    try ("#!/bin/sh\n" + body + "\n").write(toFile: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
    return try SpawnedProcess(executable: script, arguments: [], directory: dir, environment: ["PATH": "/usr/bin:/bin"],
                              stdin: nil, stdout: nil, stderr: nil, limits: limits)
  }

  static func pid(_ file: String) async -> pid_t? {
    for _ in 0..<250 {
      if let t = try? String(contentsOfFile: file, encoding: .utf8), let p = Int32(t.trimmingCharacters(in: .whitespacesAndNewlines)) { return p }
      try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return nil
  }

  static func gone(_ pid: pid_t) async -> Bool {
    for _ in 0..<150 { if kill(pid, 0) != 0 { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
    return false
  }

  static func content(_ file: String, waitFor: Bool = true) async -> String {
    for _ in 0..<250 {
      if let t = try? String(contentsOfFile: file, encoding: .utf8), !t.isEmpty { return t.trimmingCharacters(in: .whitespacesAndNewlines) }
      try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return ""
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Prozess: eigene Gruppe, Stopp trifft auch das Kind (Enkel-Prozess `sleep 600`)") {
      let dir = try scriptDir()
      let p = try spawn("sleep 600 &\necho $! > child.txt\necho $$ > leader.txt\nwait", in: dir)
      let childraw = await pid(dir + "/child.txt"); let child = try expectNotNil(childraw, "Kind")
      let leaderraw = await pid(dir + "/leader.txt"); let leader = try expectNotNil(leaderraw, "Anführer")
      try expectEqual(leader, p.pid)
      try expectEqual(getpgid(p.pid), p.pid, "eigene Prozessgruppe")
      try expect(getpgid(p.pid) != getpgrp(), "nicht unsere Gruppe")
      try expectEqual(getpgid(child), p.pid, "Kind in derselben Gruppe")
      p.terminate(grace: 3)
      let g1 = await gone(child); try expect(g1, "Kind weg")
      let g2 = await gone(leader); try expect(g2, "Anführer weg")
      try expectEqual(p.waitUntilExit(), 128 + SIGTERM)
    },
    CheckCase("Prozess: wer SIGTERM ignoriert (samt Kind), ist nach der Frist mit SIGKILL weg") {
      let dir = try scriptDir()
      let p = try spawn("trap '' TERM\n(trap '' TERM; sleep 600) &\necho $! > child.txt\necho $$ > leader.txt\nwhile :; do sleep 1; done", in: dir)
      let childraw = await pid(dir + "/child.txt"); let child = try expectNotNil(childraw, "Kind")
      let leaderraw = await pid(dir + "/leader.txt"); let leader = try expectNotNil(leaderraw, "Anführer")
      p.terminate(grace: 0.4)
      try? await Task.sleep(nanoseconds: 150_000_000)
      try expect(kill(leader, 0) == 0, "Anführer lebt nach SIGTERM noch")
      let g3 = await gone(leader), g4 = await gone(child)
      try expect(g3, "Anführer nach SIGKILL weg"); try expect(g4, "Kind nach SIGKILL weg")
    },
    CheckCase("Prozess: Stopp wirkt auch, wenn der Anführer schon beendet ist, aber ein Kind weiterläuft") {
      let dir = try scriptDir()
      let p = try spawn("(trap '' TERM; sleep 600) &\necho $! > child.txt\nexit 0", in: dir)
      let childraw = await pid(dir + "/child.txt"); let child = try expectNotNil(childraw, "Kind")
      try expectEqual(p.waitUntilExit(), 0)
      try expect(kill(child, 0) == 0 && p.groupAlive, "Kind lebt, Gruppe lebt")
      p.terminate(grace: 0.3)
      let g1 = await gone(child); try expect(g1, "Kind weg")
    },
    CheckCase("Prozess: Grenze für Dateigröße greift (großes Schreiben scheitert, kleines geht)") {
      let dir = try scriptDir()
      let body = "head -c 100000 /dev/zero > small.bin; echo $? > small.rc\nhead -c 3000000 /dev/zero > big.bin; echo $? > big.rc"
      let p = try spawn(body, in: dir, limits: .init(fileBytes: 1_000_000))
      p.waitUntilExit()
      let smallRC = await content(dir + "/small.rc"); try expectEqual(smallRC, "0")
      let size = (try? FileManager.default.attributesOfItem(atPath: dir + "/big.bin")[.size] as? Int) ?? 0
      try expect(size <= 1_001_000 && size > 0, "große Datei am Limit abgeschnitten, ist \(size)")
      let bigRC = await content(dir + "/big.rc")
      try expect(!bigRC.isEmpty && bigRC != "0", "Schreiber endete mit Fehler")
    },
    CheckCase("Prozess: Grenze für Prozesse greift (Fork scheitert), Grenze ungesetzt: Fork klappt") {
      let dir = try scriptDir()
      let body = "/bin/echo hi > out.txt 2> err.txt; echo $? > rc.txt"
      let open = try spawn(body, in: dir)
      open.waitUntilExit()
      let rc0 = await content(dir + "/rc.txt"), out0 = await content(dir + "/out.txt"); try expectEqual(rc0, "0"); try expectEqual(out0, "hi")
      let dir2 = try scriptDir()
      let limited = try spawn(body, in: dir2, limits: .init(processes: 1))
      limited.waitUntilExit()
      let out = (try? String(contentsOfFile: dir2 + "/out.txt", encoding: .utf8)) ?? ""
      try expect(!out.contains("hi"), "der Kindprozess lief nicht")
    },
    CheckCase("Prozess: Offene-Dateien-Grenze und Kennungen: das Kind erbt nur die Standardkanäle") {
      let dir = try scriptDir()
      let leak = open("/dev/null", O_RDONLY)   // würde ohne CLOEXEC_DEFAULT im Kind offen bleiben
      defer { close(leak) }
      let p = try spawn("ulimit -n > nofile.txt\n[ -e /dev/fd/\(leak) ] && echo leak > fd.txt || echo none > fd.txt", in: dir, limits: .init(openFiles: 64))
      p.waitUntilExit()
      let nf = await content(dir + "/nofile.txt"), fd = await content(dir + "/fd.txt")
      try expectEqual(nf, "64"); try expectEqual(fd, "none")
    },
    CheckCase("Prozess: terminateAll beendet alle laufenden Gruppen (Lumi beendet sich)") {
      let dir = try scriptDir(), dir2 = try scriptDir()
      let a = try spawn("sleep 600 &\necho $! > child.txt\nwait", in: dir)
      let b = try spawn("trap '' TERM\necho $$ > leader.txt\nwhile :; do sleep 1; done", in: dir2)
      let childraw = await pid(dir + "/child.txt"); let child = try expectNotNil(childraw, "Kind")
      let leaderraw = await pid(dir2 + "/leader.txt"); let leader = try expectNotNil(leaderraw, "b")
      SpawnedProcess.terminateAll(grace: 0.3)
      let ga = await gone(child), gb = await gone(leader)
      try expect(ga, "Kind von a weg"); try expect(gb, "b (ignoriert SIGTERM) weg")
      _ = (a.waitUntilExit(), b.waitUntilExit())
      try expectEqual(SpawnedProcess.liveCount, 0)
    },
    CheckCase("Mods: ModProcess.run beendet einen Befehl, der SIGTERM ignoriert, nach der Frist mit SIGKILL (samt Kind)") {
      let dir = try scriptDir()
      let script = dir + "/stur.sh"
      try "#!/bin/sh\ntrap '' TERM\ncd \"$(dirname \"$0\")\"\n(trap '' TERM; sleep 600) &\necho $! > child.txt\nwhile :; do sleep 1; done\n"
        .write(toFile: script, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
      let started = Date()
      let r = try ModProcess.run(script, [], timeout: 0.3, killGrace: 0.3)
      try expect(r.timedOut, "Zeitüberschreitung gemeldet")
      try expect(Date().timeIntervalSince(started) < 5, "kein endloses Warten")
      let childRaw = await pid(dir + "/child.txt")
      if let child = childRaw { let g = await gone(child); try expect(g, "Kind weg") }
    },
    CheckCase("Mods: ModProcess.run deckelt die Ausgabe und hält den Befehl an") {
      let r = try ModProcess.run("/usr/bin/yes", [], timeout: 20, killGrace: 0.3, maxOutput: 100_000)
      try expect(r.truncated && !r.timedOut, "gekürzt")
      try expect(r.stdout.utf8.count <= 100_000, "Ausgabe gedeckelt")
      let ok = try ModProcess.run("/bin/echo", ["hallo"], timeout: 5)
      try expectEqual(ok.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hallo")
      try expect(!ok.truncated && !ok.timedOut)
    },
    CheckCase("Mods: der Kindprozess hat keine Geheimnisse aus der Umgebung der App") {
      setenv("OPENAI_API_KEY", "geheim-pruefung", 1); defer { unsetenv("OPENAI_API_KEY") }
      let r = try ModProcess.run("/usr/bin/env", [], timeout: 5)
      try expect(!r.stdout.contains("geheim-pruefung") && r.stdout.contains("PATH="), "ohne Schlüssel, mit PATH")
    },
    CheckCase("MCP: Stopp des Servers beendet auch dessen Kinder (Gruppe)") {
      let dir = try scriptDir()
      let script = dir + "/server.sh"
      try "#!/bin/sh\n(trap '' TERM; sleep 600) &\necho $! > \"$1\"\nwhile read line; do echo \"$line\"; done\n"
        .write(toFile: script, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
      let t = MCPProcessTransport(command: script, args: [dir + "/child.txt"])
      t.connect(receive: { _ in }, closed: {})
      try t.start()
      let childRaw = await pid(dir + "/child.txt"); let child = try expectNotNil(childRaw, "Kind")
      t.terminate()
      let g = await gone(child); try expect(g, "Kind des Servers weg")
    },
    CheckCase("Agent echt: Stopp beendet den Lauf samt Enkel-Prozess; shutdown beendet alle Läufe") {
      let childFile = try HarnessChecks.folder() + "/child.txt"
      let fake = try HarnessChecks.fakeClaude("(trap '' TERM; sleep 600) &\necho $! > \"\(childFile)\"\ntrap '' TERM\nwhile :; do sleep 1; done")
      let (svc, _) = try HarnessChecks.realRig(script: fake.script)
      let a = await HarnessChecks.begin(svc, "x", try HarnessChecks.folder())
      let childRaw = await pid(childFile); let child = try expectNotNil(childRaw, "Enkel")
      svc.shutdown()   // wie beim Beenden von Lumi
      let g = await gone(child); try expect(g, "Enkel nach shutdown weg")
      let run = await HarnessChecks.settled(svc, a.id)
      try expect(run?.isRunning == false, "Lauf beendet")
    },
    CheckCase("Wächter: Stillstand (keine Zeile seit N Minuten, nach der Uhr) hält den Lauf an; Zeilen und Freigabe-Wartezeit setzen zurück") {
      let clock = ControllableClock("2026-10-12T09:00")
      let watch = AgentWatch(stallMinutes: 5, maxGrowthBytes: 0, diskCheckSeconds: 0, tickNanos: 10_000_000)
      var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock, keyStore: InMemoryApiKeyStore(),
                                      systemNotifier: SinkNotifier(), plannerInterval: nil)
      opts.appleIntelligence = false; opts.agentWorkspaceRoot = HarnessChecks.workspaceRoot; opts.agentWatch = watch
      opts.claudeLocator = { "/usr/local/bin/claude" }; opts.claudeVersionReader = { _ in nil }
      let proc = ScriptedAgentProcess(lines: [HarnessChecks.assistantText], blocking: true)
      opts.agentProcessFactory = { _, _, _, _, _ in proc }
      let svc = try CoreServices(options: opts)
      let startedRaw = await svc.startAgentRun(prompt: "x", directory: try HarnessChecks.folder())
      let started = try expectNotNil(startedRaw.value, startedRaw.errorMessage ?? "kein Lauf")
      for _ in 0..<200 where svc.agentBook.runs.first(where: { $0.id == started.id })?.messages.count ?? 0 < 2 { try? await Task.sleep(nanoseconds: 10_000_000) }  // Zeile ist gelesen
      try? await Task.sleep(nanoseconds: 50_000_000)
      clock.advance(seconds: 4 * 60)
      try? await Task.sleep(nanoseconds: 120_000_000)
      try expect(svc.agentBook.runs.first { $0.id == started.id }?.isRunning == true, "4 Min Stille: läuft noch")
      clock.advance(seconds: 2 * 60)
      let doneRaw = await HarnessChecks.settled(svc, started.id)
      let done = try expectNotNil(doneRaw, "Lauf")
      try expectEqual(done.status, .stopped)
      try expectEqual(done.error, "Keine Ausgabe seit 5 Min. Lumi hat den Agenten angehalten.")
      try expect(proc.terminated, "Prozess angehalten")
      // Reine Regel: genau an der Grenze, mit 0 abgeschaltet.
      let t0 = clock.now()
      try expect(watch.stallReason(lastActivity: t0.addingTimeInterval(-299), now: t0) == nil && watch.stallReason(lastActivity: t0.addingTimeInterval(-300), now: t0) != nil)
      try expect(AgentWatch(stallMinutes: 0, maxGrowthBytes: 0, diskCheckSeconds: 1, tickNanos: 1).stallReason(lastActivity: .distantPast, now: t0) == nil)
    },
    CheckCase("Wächter: Plattenverbrauch (Wachstum des Arbeitsordners) hält einen echten Lauf samt Kind an") {
      let dir = try HarnessChecks.folder()
      let fake = try HarnessChecks.fakeClaude("echo $$ > \"\(dir)/pid.txt\"\nwhile [ ! -e \"\(dir)/go\" ]; do sleep 0.05; done\nhead -c 400000 /dev/zero > \"\(dir)/riesig.bin\"\nwhile :; do sleep 1; done")
      let watch = AgentWatch(stallMinutes: 0, maxGrowthBytes: 100_000, diskCheckSeconds: 0, tickNanos: 20_000_000)
      let (svc, _) = try HarnessChecks.realRig(script: fake.script, watch: watch)
      let startedRaw = await svc.startAgentRun(prompt: "x", directory: dir)
      let started = try expectNotNil(startedRaw.value, startedRaw.errorMessage ?? "kein Lauf")
      let pidRaw = await pid(dir + "/pid.txt"); let leader = try expectNotNil(pidRaw, "Prozess")
      try? await Task.sleep(nanoseconds: 300_000_000)   // Messung der Ausgangsgröße abwarten
      FileManager.default.createFile(atPath: dir + "/go", contents: Data())
      let doneRaw = await HarnessChecks.settled(svc, started.id)
      let done = try expectNotNil(doneRaw, "Lauf")
      try expectEqual(done.status, .stopped)
      try expect((done.error ?? "").contains("gewachsen"), done.error ?? "kein Fehlertext")
      let g = await gone(leader); try expect(g, "Prozess weg")
    },
  ] }
}
