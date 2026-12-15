// Prüfungen: Der Notaus sperrt alle Wege (Werkzeuge, MCP, Chat, Aufträge, Mod-Trigger), nicht nur Agentenläufe.
// Modell geskriptet (Stub-HTTP), MCP-Server und Kurzbefehle sind echte kleine Attrappen an der Grenze, Uhr injiziert.
import Foundation

enum EmergencyStopAllChecks {
  static let message = "Alles ist angehalten. Gib es frei, damit Lumi weiterarbeitet."

  static func bad(_ m: String, line: UInt = #line) -> CheckFailure { CheckFailure(message: m, location: "EmergencyStopAllChecks:\(line)") }

  /// Wartet (kurz getaktet, begrenzt), bis die Bedingung gilt.
  @MainActor static func until(_ what: String, _ cond: () -> Bool) async throws {
    for _ in 0..<600 { if cond() { return }; try? await Task.sleep(nanoseconds: 5_000_000) }
    throw bad("nie eingetreten: \(what)")
  }

  static func code(_ v: JSONValue) -> String? { v["code"]?.stringValue }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Notaus alle Wege: Werkzeuge – Modell, Auftrag und executeTool liefern LOCKED; Nutzer-Eingaben, Rückgängig und Freigabe bleiben; Freigabe stellt her") {
      let rig = try await ConnectionMessagingChecks.rig(model: [StubServer.text("x")])
      let svc = rig.svc
      let user = svc.toolContext(actor: .user)
      let first = await ToolRegistry.execute(name: "add_task", args: ["title": "Vorher"], ctx: user)
      try expect(first["ok"]?.boolValue == true, "Nutzer legt vor dem Stopp an")
      await svc.emergencyStop()
      for actor in [ActionActor.assistant, .job] {
        let ctx = svc.toolContext(actor: actor)
        for (name, args) in [("add_task", JSONValue.object(["title": "Neu"])), ("list_tasks", .object([:]))] {
          let r = await ToolRegistry.execute(name: name, args: args, ctx: ctx)
          try expectEqual(code(r), "LOCKED", "\(actor) \(name)")
          try expectEqual(r["error"]?.stringValue, message)
        }
      }
      let viaLoop = await executeTool(name: "add_task", args: ["title": "Neu"], ctx: svc.toolContext(actor: .assistant))
      try expectEqual(code(viaLoop), "LOCKED", "executeTool")
      let viaJson = await ToolRegistry.execute(name: "add_task", argumentsJSON: #"{"title":"Neu"}"#, ctx: svc.toolContext(actor: .assistant))
      try expectEqual(code(viaJson), "LOCKED", "argumentsJSON")
      try expectEqual(try svc.store.tasks.list().map(\.title), ["Vorher"], "nichts angelegt")
      // Der Nutzer selbst bleibt handlungsfähig, Rückgängig und Freigabe gehen.
      let own = await ToolRegistry.execute(name: "add_task", args: ["title": "Händisch"], ctx: user)
      try expect(own["ok"]?.boolValue == true, "Nutzer-Eingabe bleibt möglich")
      let undone = await svc.undoLast()
      try expect(undone.isOk || undone.errorMessage != message, "Rückgängig wird nicht gesperrt: \(undone.errorMessage ?? "")")
      svc.releaseEmergencyStop()
      let again = await ToolRegistry.execute(name: "add_task", args: ["title": "Nachher"], ctx: svc.toolContext(actor: .assistant))
      try expect(again["ok"]?.boolValue == true, "nach Freigabe wieder offen")
    },
    CheckCase("Notaus alle Wege: MCP-Aufruf wird bei Sperre nicht gestartet (kein Prozess), Bestätigungskarte läuft nicht; nach Freigabe startet er") {
      let rig = try await ConnectionMessagingChecks.rig(model: [StubServer.text("x")])
      let svc = rig.svc
      let marker = CheckTemp.root.appendingPathComponent("mcp-\(UUID().uuidString).txt").path
      let server = MCPServerConfig(id: "docs", name: "Docs", command: "/bin/sh", args: ["-c", "echo gestartet > '\(marker)'"], enabled: true, allowWrite: true)
      _ = await svc.updateSettings(SettingsPatch(mcpServers: [server]), apiKey: nil)
      let route = MCPRoute(offeredName: "mcp_docs_search", server: server,
                           tool: MCPToolInfo(name: "search", description: "", inputSchema: .object(["type": "object"])), isWrite: false)
      await svc.emergencyStop()
      let r = await svc.mcpCall(route, argumentsJSON: "{}")
      try expectEqual(code(r), "LOCKED"); try expectEqual(r["error"]?.stringValue, message)
      try expect(!FileManager.default.fileExists(atPath: marker), "kein Serverprozess gestartet")
      let test = await svc.testMCPServer(server)
      guard case .failure(let tc, _) = test else { throw bad("Testen lief trotz Sperre") }
      try expectEqual(tc, "LOCKED", "Testen sperrt auch")
      try expect(!FileManager.default.fileExists(atPath: marker), "Testen startet nichts")
      svc.releaseEmergencyStop()
      let after = await svc.mcpCall(route, argumentsJSON: "{}")
      try expect(code(after) != "LOCKED", "nach Freigabe nicht mehr gesperrt")
      try expect(FileManager.default.fileExists(atPath: marker), "Server startet wieder")
      MCPManager.shared.terminateAll()
    },
    CheckCase("Notaus alle Wege: Chat – neuer Lauf meldet klar, mitten im Zug sperrt Werkzeuge, laufende Anfrage wird abgebrochen; Freigabe stellt her") {
      // Neuer Lauf bei Sperre.
      let a = try await ConnectionMessagingChecks.rig(model: [StubServer.text("Hallo")])
      await a.svc.emergencyStop()
      do { _ = try await a.svc.chatSend("Hi"); throw bad("hätte werfen müssen") } catch let e as LlmError {
        try expectEqual(e.message, message)
      }
      try expectEqual(a.model?.requests.count, 0, "kein Modellaufruf")
      try expect(!a.svc.chatInFlight, "kein hängender Lauf")
      a.svc.releaseEmergencyStop()
      let ok = try await a.svc.chatSend("Hi")
      try expect(ok.contains { $0.content == "Hallo" }, "nach Freigabe antwortet das Modell")

      // Sperre fällt mitten im Zug: das Werkzeug des Modells läuft nicht.
      let box = HarnessChecks.Box<CoreServices?>(nil)
      let b = try await ConnectionMessagingChecks.rig(model: [
        .dynamic { box.value?.agentBook.setLocked(true); return StubServer.toolCall("add_task", #"{"title":"Heimlich"}"#) },
        StubServer.text("Fertig")])
      box.value = b.svc
      _ = try await b.svc.chatSend("Lege etwas an")
      try expectEqual(try b.svc.store.tasks.list().count, 0, "Werkzeug lief nicht")
      let second = try expectNotNil(b.model?.requests.last?.body?.jsonString(), "zweite Anfrage")
      try expect(second.contains("LOCKED"), "Modell erfährt LOCKED")

      // Laufende Anfrage wird abgebrochen.
      let c = try await ConnectionMessagingChecks.rig(model: [.hang])
      let running = Task { @MainActor in try await c.svc.chatSend("Hängt") }
      try await until("Anfrage läuft") { c.model?.requests.count == 1 }
      await c.svc.emergencyStop()
      let outcome = await running.result
      guard case .failure(let err) = outcome, let llm = err as? LlmError else { throw bad("hätte abbrechen müssen") }
      try expectEqual(llm.code, .cancelled)
      try expect(!c.svc.chatInFlight, "danach frei")
    },
    CheckCase("Notaus alle Wege: Aufträge – bei Sperre starten sie nicht, ein laufender wird gestoppt; Freigabe stellt her") {
      let a = try await ConnectionMessagingChecks.rig(model: [StubServer.text("Erledigt")])
      guard case .ok(let job) = await a.svc.scheduleJob(ScheduleJobRequest(name: "Morgens", prompt: "Fasse zusammen", rule: .daily(time: "08:30"))) else { throw bad("Auftrag fehlt") }
      await a.svc.emergencyStop()
      let blocked = await a.svc.runJob(job)
      try expect(!blocked.ok && blocked.output == message, "Auftrag startet nicht: \(blocked.output ?? "nil")")
      try expectEqual(a.model?.requests.count, 0, "kein Modellaufruf")
      a.svc.releaseEmergencyStop()
      let ran = await a.svc.runJob(job)
      try expect(ran.ok && ran.output == "Erledigt", "nach Freigabe läuft er")

      let b = try await ConnectionMessagingChecks.rig(model: [.hang])
      guard case .ok(let hanging) = await b.svc.scheduleJob(ScheduleJobRequest(name: "Hängt", prompt: "x", rule: .daily(time: "08:30"))) else { throw bad("Auftrag fehlt") }
      let running = Task { @MainActor in await b.svc.runJob(hanging) }
      try await until("Auftrag läuft") { b.model?.requests.count == 1 }
      await b.svc.emergencyStop()
      let stopped = await running.value
      try expect(!stopped.ok, "laufender Auftrag gestoppt")
    },
    CheckCase("Notaus alle Wege: Mod-Trigger und Mod-Ausführung starten bei Sperre nicht; nach Freigabe laufen sie") {
      let (svc, shortcuts, _) = try modRig()
      guard case .ok(let m) = await svc.createShortcutMod(shortcutName: "Fokus an", description: "Nicht stören", asTool: false, triggers: [.focusStarted]) else { throw bad("Mod fehlt") }
      _ = await svc.setModEnabled(m.id, true)
      await svc.emergencyStop()
      svc.runTriggers(.focusStarted)
      let manual = await svc.runMod(m.id, input: nil)
      guard case .failure(let c, let e) = manual else { throw bad("Mod lief trotz Sperre") }
      try expectEqual(c, "LOCKED"); try expectEqual(e, message)
      for _ in 0..<20 { await Task.yield() }
      try? await Task.sleep(nanoseconds: 50_000_000)
      try expectEqual(shortcuts.runs, [], "nichts ausgeführt")
      svc.releaseEmergencyStop()
      svc.runTriggers(.focusStarted)
      try await until("Trigger läuft") { shortcuts.runs == ["Fokus an"] }
    },
  ] }
}
