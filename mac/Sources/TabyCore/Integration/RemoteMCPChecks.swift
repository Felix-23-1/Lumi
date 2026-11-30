// Prüfungen für den Netz-MCP (RemoteMCP.swift), den eingehenden Webhook auf Tailscale und http für private Webhook-Ziele.
// Grenzen: Interfaces und erlaubter Bereich injiziert (in den Prüfungen 127.0.0.1 statt 100.64/10), Schlüsselbund im
// Arbeitsspeicher, Uhr steuerbar. Echte Sockets nur auf 127.0.0.1; echtes Tailscale wird nie gebraucht.
import Foundation

private final class RemoteSecrets: @unchecked Sendable {
  private let lock = NSLock()
  private var stores: [String: InMemoryApiKeyStore] = [:]
  func store(_ account: String) -> ApiKeyStore {
    lock.lock(); defer { lock.unlock() }
    if let s = stores[account] { return s }
    let s = InMemoryApiKeyStore(); stores[account] = s; return s
  }
}

private func eq<T: Equatable>(_ a: T, _ b: T, _ m: String = "", file: StaticString = #fileID, line: UInt = #line) throws {
  try expectEqual(a, b, m, file: file, line: line)
}

@MainActor
enum RemoteMCPChecks {
  struct Rig {
    let svc: CoreServices
    let clock: ControllableClock
  }

  /// Kern mit gefälschtem utun-Interface auf 127.0.0.1; „Tailscale-Bereich“ = genau 127.0.0.1.
  static func rig(tailscale: Bool = true) throws -> Rig {
    let secrets = RemoteSecrets()
    let clock = ControllableClock("2026-11-30T09:00")
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock, keyStore: InMemoryApiKeyStore(),
                                    systemNotifier: SinkNotifier(), session: StubServer([]).session, plannerInterval: nil)
    opts.appleIntelligence = false
    opts.connectionSecrets = { secrets.store($0) }
    opts.secretClipboard = SecretClipboard(copy: { _ in 1 }, changeCount: { 1 }, clear: {})
    opts.tailnet.interfaces = { tailscale ? [LocalAddress(interface: "en0", ip: "192.168.1.5", netmask: nil),
                                             LocalAddress(interface: "utun4", ip: "127.0.0.1", netmask: nil)] : [] }
    opts.tailnet.inRange = { $0 == "127.0.0.1" }
    opts.tailnet.listenWithoutApp = true
    return Rig(svc: try CoreServices(options: opts), clock: clock)
  }

  static func port() -> Int { Int.random(in: 20_000...60_000) }

  static func request(_ method: String = "POST", _ target: String = RemoteMCP.path, token: String?,
                      body: String = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#,
                      extra: [String: String] = [:]) -> IncomingHook.Request {
    var h = extra
    if let token { h["authorization"] = "Bearer \(token)" }
    return IncomingHook.Request(method: method, target: target, headers: h, body: Data(body.utf8))
  }

  static func toolNames(_ reply: HTTPReply) -> Set<String> {
    let v = JSONValue.parse(String(decoding: reply.body, as: UTF8.self))
    return Set((v?["result"]?["tools"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue })
  }

  /// Audit-Einträge kommen über einen MainActor-Task; kurz warten.
  static func settle() async { try? await Task.sleep(nanoseconds: 80_000_000) }

  static func post(_ url: String, token: String?, body: String = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#) async -> Int? {
    var req = URLRequest(url: URL(string: url)!, timeoutInterval: 3)
    req.httpMethod = "POST"
    if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    req.httpBody = Data(body.utf8)
    guard let (_, resp) = try? await URLSession(configuration: .ephemeral).data(for: req) else { return nil }
    return (resp as? HTTPURLResponse)?.statusCode
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Netz-MCP: Tailscale-Adresse aus den Interfaces (nur utun in 100.64/10)") {
        let list = [LocalAddress(interface: "en0", ip: "192.168.1.5", netmask: nil),
                    LocalAddress(interface: "en1", ip: "100.70.0.1", netmask: nil),  // CGNAT vom Anbieter, kein utun
                    LocalAddress(interface: "utun2", ip: "10.8.0.2", netmask: nil),   // anderes VPN
                    LocalAddress(interface: "utun5", ip: "100.101.102.103", netmask: nil)]
        try eq(RemoteMCP.tailscaleIPv4(list), "100.101.102.103")
        try eq(RemoteMCP.tailscaleIPv4(Array(list.prefix(3))), nil, "ohne Tailscale keine Adresse")
        try eq(RemoteMCP.tailscaleIPv4([]), nil)
        for ip in ["100.64.0.1", "100.127.255.254", "100.100.1.1"] { try expect(RemoteMCP.inTailscaleRange(ip), ip) }
        for ip in ["100.63.255.255", "100.128.0.1", "127.0.0.1", "192.168.1.5", "8.8.8.8", "100.64.0", "100.64.0.1.2", "x.64.0.1", "0100.64.0.1"] {
          try expect(!RemoteMCP.inTailscaleRange(ip), ip)
        }
        try eq(RemoteMCPState.decide(enabled: true, localOnly: false, tailscaleIP: nil), .noTailscale)
        try eq(RemoteMCPState.decide(enabled: false, localOnly: false, tailscaleIP: "100.64.0.1"), .off)
        try eq(RemoteMCPState.decide(enabled: true, localOnly: true, tailscaleIP: "100.64.0.1"), .localOnly)
        try eq(RemoteMCPState.decide(enabled: true, localOnly: false, tailscaleIP: "100.64.0.1"), .listen(ip: "100.64.0.1"))
      },

      CheckCase("Netz-MCP: Gegenstelle außerhalb des erlaubten Bereichs wird sofort getrennt (echter Socket)") {
        // Erlaubt ist hier nur 100.64/10; die Prüfung verbindet von 127.0.0.1 → muss abgewiesen werden.
        let server = HTTPListener(port: 0, maxBody: RemoteMCP.maxBody, maxConnections: 4,
                                  allowPeer: { RemoteMCP.inTailscaleRange($0) },
                                  respond: { _, _ in HTTPReply(status: 200) })
        try server.start()
        defer { server.stop() }
        let p = try expectNotNil(server.boundPort, "Port")
        try eq(await post("http://127.0.0.1:\(p)/mcp", token: "x"), nil, "keine Antwort für Fremde")
      },

      CheckCase("Eingehender Webhook auf Tailscale: Gegenstelle außerhalb 100.64/10 abgewiesen, gleiche Prüfung wie lokal") {
        let r = try rig()
        let token = r.svc.ensureIncomingToken()
        let strict = IncomingWebhookServer(port: 0, handler: r.svc.incomingHandler(), bindHost: "127.0.0.1",
                                           allowPeer: { RemoteMCP.inTailscaleRange($0) })
        try strict.start()
        defer { strict.stop() }
        let p = try expectNotNil(strict.boundPort)
        try eq(await post("http://127.0.0.1:\(p)/lumi/hook", token: token, body: #"{"type":"task","title":"x"}"#), nil)
        try eq(try r.svc.store.tasks.list().count, 0, "nichts angelegt")
        // In der App: eigener Bereich (hier 127.0.0.1) → gleiches Token, gleiche Antworten.
        _ = await r.svc.updateSettings(SettingsPatch(connections: ConnectionSettings(incomingWebhook: true, incomingWebhookPort: port(),
                                                                                     incomingWebhookTailscale: true)), apiKey: nil)
        let server = try expectNotNil(r.svc.incomingTailnetServer, "zweite Instanz auf der Tailscale-Adresse")
        try eq(server.bindHost, "127.0.0.1")
        try await Task.sleep(nanoseconds: 300_000_000)
        let url = "http://127.0.0.1:\(server.port)/lumi/hook"
        try eq(await post(url, token: "falsch", body: #"{"type":"task","title":"x"}"#), 401)
        try eq(await post(url, token: token, body: #"{"type":"task","title":"Aus n8n"}"#), 200)
        try eq(try r.svc.store.tasks.list().first?.title, "Aus n8n")
        try eq(r.svc.currentRemoteMCPStatus().incomingTailnetURL, "http://127.0.0.1:\(server.port)/lumi/hook")
        _ = await r.svc.updateSettings(SettingsPatch(connections: ConnectionSettings(incomingWebhook: true, incomingWebhookTailscale: false)), apiKey: nil)
        try expect(r.svc.incomingTailnetServer == nil, "Schalter aus = Tailscale-Instanz zu")
      },

      CheckCase("Netz-MCP: Bearer richtig/falsch/fehlt, Sperre nach 10 Fehlversuchen für 15 Minuten, 401 ohne Einzelheiten") {
        let r = try rig()
        let token = try expectNotNil(r.svc.ensureRemoteMCPToken())
        try eq(token.count, 43, "32 Bytes base64url")
        try expect(!token.contains("+") && !token.contains("/") && !token.contains("="), "base64url")
        let h = r.svc.makeRemoteMCPHandler()
        try eq(await h.handle(request(token: token), peer: "100.64.0.9").status, 200)
        let bad = await h.handle(request(token: "falsch"), peer: "100.64.0.9")
        try eq(bad.status, 401)
        try eq(bad.body, Data(), "401 ohne Einzelheiten")
        try eq(await h.handle(request(token: nil), peer: "100.64.0.9").status, 401)
        for _ in 0..<8 { _ = await h.handle(request(token: "falsch"), peer: "100.64.0.9") }
        try eq(await h.handle(request(token: token), peer: "100.64.0.9").status, 429, "gesperrt, auch mit richtigem Token")
        try eq(await h.handle(request(token: token), peer: "100.64.0.10").status, 200, "andere IP nicht betroffen")
        r.clock.advance(seconds: 14 * 60)
        try eq(await h.handle(request(token: token), peer: "100.64.0.9").status, 429, "noch gesperrt")
        r.clock.advance(seconds: 61)
        try eq(await h.handle(request(token: token), peer: "100.64.0.9").status, 200, "nach 15 Minuten frei")
        await settle()
        let blocked = await r.svc.listAudit(limit: 50).contains { $0.tool == "remote_mcp_blocked" }
        try expect(blocked, "Sperre im Protokoll")
        // Origin (Browser, DNS-Rebinding) abgewiesen; falscher Pfad, GET.
        try eq(await h.handle(request(token: token, extra: ["origin": "http://evil.example"]), peer: "100.64.0.10").status, 403)
        try eq(await h.handle(request("POST", "/anders", token: token), peer: "100.64.0.10").status, 404)
        let get = await h.handle(request("GET", token: token), peer: "100.64.0.10")
        try eq(get.status, 405)
        try eq(get.headers["Allow"], "POST")
      },

      CheckCase("Netz-MCP: Rumpf über 256 KB abgelehnt, höchstens 60 Anfragen pro Minute je IP") {
        let r = try rig()
        let token = try expectNotNil(r.svc.ensureRemoteMCPToken())
        let h = r.svc.makeRemoteMCPHandler()
        let big = String(repeating: "x", count: RemoteMCP.maxBody + 1)
        try eq(await h.handle(request(token: token, body: big), peer: "100.64.0.2").status, 413)
        let head = "POST /mcp HTTP/1.1\r\nAuthorization: Bearer x\r\nContent-Length: \(RemoteMCP.maxBody + 1)\r\n\r\n"
        if case .tooLarge = IncomingHook.parse(Data(head.utf8), maxBody: RemoteMCP.maxBody) {} else { throw fail("Content-Length über 256 KB") }
        let ok = "POST /mcp HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}"
        if case .request = IncomingHook.parse(Data(ok.utf8), maxBody: RemoteMCP.maxBody) {} else { throw fail("kleiner Rumpf") }
        for _ in 0..<60 { _ = await h.handle(request(token: token), peer: "100.64.0.3") }
        try eq(await h.handle(request(token: token), peer: "100.64.0.3").status, 429, "61. Anfrage in der Minute")
        r.clock.advance(seconds: 61)
        try eq(await h.handle(request(token: token), peer: "100.64.0.3").status, 200, "nach einer Minute frei")
        try eq(RemoteMCP.maxConnections, 4)
        try eq(HTTPListener.headerTimeout, 10)
      },

      CheckCase("Netz-MCP: tools/list standardmäßig nur lesen, mit Schalter auch schreiben; Sperrliste nie dabei") {
        let r = try rig()
        let token = try expectNotNil(r.svc.ensureRemoteMCPToken())
        let h = r.svc.makeRemoteMCPHandler()
        let read = toolNames(await h.handle(request(token: token), peer: "100.64.0.4"))
        try eq(read, Set(HermesConnector.readOnlyTools), "nur lesende")
        try expect(read.contains("list_tasks") && !read.contains("add_task") && !read.contains("remember_fact"), "\(read)")
        let denied = await h.handle(request(token: token, body: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"add_task","arguments":{"title":"x"}}}"#), peer: "100.64.0.4")
        try expect(String(decoding: denied.body, as: UTF8.self).contains(#""isError":true"#), "Schreiben ohne Schalter abgelehnt")
        try eq(try r.svc.store.tasks.list().count, 0)
        r.svc.remoteMCPWriteBox.value = true
        let write = toolNames(await h.handle(request(token: token), peer: "100.64.0.4"))
        try expect(write.isSuperset(of: read) && write.contains("add_task") && write.contains("remember_fact"), "\(write)")
        // Sperrliste: nie angeboten, nie ausführbar – egal welcher Modus.
        for name in write.union(read) { try expect(!RemoteMCP.isDenied(name), "\(name) steht auf der Sperrliste") }
        let all = ToolRegistry.definitions.map(\.name) + Array(RemoteMCP.deniedNames)
          + ["mod_backup", "delete_task", "archive_mail", "trash_mail", "run_shortcut", "find_files", "summarize_file",
             "set_setting", "update_settings", "telegram_pin", "unlock_pin", "run_script"]
        for name in all where RemoteMCP.isDenied(name) {
          try expect(!write.contains(name), "\(name) angeboten")
          let body = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"\#(name)","arguments":{}}}"#
          let out = String(decoding: await h.handle(request(token: token, body: body), peer: "100.64.0.5").body, as: UTF8.self)
          try expect(out.contains(#""isError":true"#), "\(name) muss abgelehnt werden")
        }
        for name in ["find_secret", "find_files", "run_shortcut", "call_webhook", "send_telegram", "delete_task", "archive_mail",
                     "mod_x", "forget_fact", "update_settings", "telegram_pin", "summarize_file", "create_mod"] {
          try expect(RemoteMCP.isDenied(name), "\(name) fehlt in der Sperrliste")
        }
      },

      CheckCase("Netz-MCP: Bestätigungs-Werkzeug legt nur die Karte am Mac an; Protokoll ohne Argumente") {
        let r = try rig()
        r.svc.remoteMCPWriteBox.value = true
        let token = try expectNotNil(r.svc.ensureRemoteMCPToken())
        let h = r.svc.makeRemoteMCPHandler()
        let fact = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"remember_fact","arguments":{"text":"PIN-Brief liegt im Keller"}}}"#
        let out = String(decoding: await h.handle(request(token: token, body: fact), peer: "100.64.0.6").body, as: UTF8.self)
        try expect(out.contains("NEEDS_CONFIRMATION"), out)
        let s = await r.svc.state()
        try eq(s.memories.count, 0, "nicht ausgeführt")
        try eq(s.pendingConfirmations.first?.tool, "remember_fact", "Karte am Mac")
        let add = #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"add_task","arguments":{"title":"Arzttermin Dr. Geheim"}}}"#
        _ = await h.handle(request(token: token, body: add), peer: "100.64.0.6")
        try eq(try r.svc.store.tasks.list().first?.title, "Arzttermin Dr. Geheim")
        await settle()
        let audit = await r.svc.listAudit(limit: 20).filter { $0.actor == RemoteMCP.actor }
        try expect(audit.contains { $0.tool == "add_task" && $0.ok }, "Aufruf protokolliert")
        try expect(audit.contains { $0.tool == "remember_fact" }, "Bestätigung protokolliert")
        try expect(audit.allSatisfy { !$0.summary.contains("Geheim") && !$0.summary.contains("Keller") }, "keine Argumente im Protokoll")
      },

      CheckCase("Netz-MCP: Not-Aus schließt sofort, neuer Schlüssel macht den alten ungültig, Nur-lokal bleibt aus (echter Socket)") {
        let r = try rig()
        let p = port()
        _ = await r.svc.updateSettings(SettingsPatch(connections: ConnectionSettings(remoteMCPEnabled: true, remoteMCPPort: p)), apiKey: nil)
        let server = try expectNotNil(r.svc.remoteMCPServer, "lauscht")
        try eq(server.bindHost, "127.0.0.1", "auf der (gefälschten) Tailscale-Adresse")
        try await Task.sleep(nanoseconds: 300_000_000)
        let url = "http://127.0.0.1:\(p)/mcp"
        let old = try expectNotNil(r.svc.readRemoteMCPToken())
        try eq(await post(url, token: old), 200)
        let initBody = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#
        try eq(await post(url, token: old, body: initBody), 200)
        try eq(await post(url, token: old, body: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#), 202)
        let selfTest = await r.svc.testRemoteMCP()
        try expect(selfTest.hasPrefix("Bereit auf") && selfTest.contains("7 Werkzeuge"), selfTest)
        try expect(r.svc.renewRemoteMCPToken() != nil)
        try eq(await post(url, token: old), 401, "alter Schlüssel sofort ungültig")
        try eq(await post(url, token: r.svc.readRemoteMCPToken()), 200)
        _ = await r.svc.updateSettings(SettingsPatch(connections: ConnectionSettings(remoteMCPEnabled: false, remoteMCPPort: p)), apiKey: nil)
        try expect(r.svc.remoteMCPServer == nil)
        try eq(await post(url, token: r.svc.readRemoteMCPToken()), nil, "Listener zu")
        _ = await r.svc.updateSettings(SettingsPatch(localOnly: true, connections: ConnectionSettings(remoteMCPEnabled: true, remoteMCPPort: p)), apiKey: nil)
        try expect(r.svc.remoteMCPServer == nil, "Nur-lokal: aus")
        try eq(r.svc.currentRemoteMCPStatus().notice, "Im Nur-lokal-Modus bleibt der Netz-Zugang aus.")
        try eq(await post(url, token: r.svc.readRemoteMCPToken()), nil)
      },

      CheckCase("Netz-MCP: ohne Tailscale kein Listener und Hinweis; YAML-Block für Hermes mit URL und Header") {
        let r = try rig(tailscale: false)
        _ = await r.svc.updateSettings(SettingsPatch(connections: ConnectionSettings(remoteMCPEnabled: true)), apiKey: nil)
        try expect(r.svc.remoteMCPServer == nil)
        try eq(r.svc.currentRemoteMCPStatus().notice, "Tailscale ist nicht verbunden.")
        try eq(r.svc.remoteMCPYAML(withToken: true), nil)
        let yaml = HermesConnector.remoteBlock(ip: "100.101.102.103", port: 8741, token: "abc_DEF-1", readOnly: true)
        try expect(yaml.contains(#"url: "http://100.101.102.103:8741/mcp""#), yaml)
        try expect(yaml.contains("headers:") && yaml.contains(#"Authorization: "Bearer abc_DEF-1""#), yaml)
        try expect(yaml.contains("timeout: 60") && yaml.contains("include: [") && yaml.contains("enabled: true") && yaml.hasPrefix("  lumi:\n") && !yaml.contains("mcp_servers:"), yaml)
        let masked = HermesConnector.remoteBlock(ip: "100.101.102.103", port: 8741, token: nil, readOnly: false)
        try expect(!masked.contains("abc_DEF") && !masked.contains("include:"), masked)
        let local = "model: x\nmcp_servers:\n  other:\n    url: y\n  lumi:\n    command: \"/a/lumi-mcp\"\n    args: []\n"
        try eq(HermesConnector.lumiBlockLines(local), ["  lumi:", "    command: \"/a/lumi-mcp\"", "    args: []"])
        try eq(HermesConnector.lumiBlockLines("model: x\n"), [])
      },

      CheckCase("Webhooks: http für Heimnetz und Tailscale erlaubt, öffentlich nur https; Nur-lokal erlaubt private Ziele") {
        for url in ["http://100.88.1.2:5678/webhook/x", "http://n8n.tail1234.ts.net/webhook/x", "http://192.168.1.20:5678/w",
                    "http://localhost:5678/w", "https://n8n.example.com/w"] {
          try eq(WebhookRules.problem(url: url, localOnly: false), nil, url)
        }
        for url in ["http://n8n.example.com/w", "http://8.8.8.8/w", "http://100.128.0.1/w", "ftp://192.168.1.2/x"] {
          try expect(WebhookRules.problem(url: url, localOnly: false) != nil, url)
        }
        try eq(WebhookRules.problem(url: "http://100.88.1.2:5678/w", localOnly: true), nil, "Tailscale im Nur-lokal")
        try expect(WebhookRules.problem(url: "https://n8n.example.com/w", localOnly: true) != nil, "öffentlich im Nur-lokal")
        try eq(WebhookAddress.problem("http://10.0.0.5/w"), nil)
      },

      CheckCase("Einstellungen: alte Verbindungen ohne Netz-MCP-Felder laden mit sicheren Vorgaben") {
        let old = Data(#"{"incomingWebhook":true,"incomingWebhookPort":8737,"webhooks":[]}"#.utf8)
        let c = try JSONDecoder().decode(ConnectionSettings.self, from: old)
        try expect(c.incomingWebhook && !c.remoteMCPEnabled && !c.remoteMCPWrite && !c.incomingWebhookTailscale, "\(c)")
        try eq(c.remoteMCPPort, 8741)
        try eq(ConnectionSettings(remoteMCPPort: 80).remoteMCPPort, 1024, "kein privilegierter Port")
      },
    ]
  }
}
