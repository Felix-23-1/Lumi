// Lumi als MCP-Server übers Netz (Streamable HTTP, nur JSON-Antworten) für eigene VMs, z. B. Hermes über Tailscale.
//
// Sicherheit, der Reihe nach:
//   - lauscht NUR auf der eigenen Tailscale-IPv4 (100.64.0.0/10); ohne Tailscale gar nicht
//   - jede Gegenstelle muss selbst in 100.64.0.0/10 liegen, sonst sofort zu
//   - „Authorization: Bearer <Token>“ (32 Zufallsbytes, base64url, Schlüsselbund `remote-mcp-token`), Vergleich in
//     konstanter Zeit; 10 Fehlversuche in 5 min sperren die IP für 15 min; 401 ohne Einzelheiten
//   - Rumpf ≤ 256 KB, Kopf in 10 s, höchstens 4 Verbindungen, 60 Anfragen/min je IP, Anfragen mit Origin abgelehnt
//   - Standard nur lesende Werkzeuge; schreibend nur mit Schalter, Bestätigungs-Werkzeuge erzeugen nur die Karte am Mac
//   - feste Sperrliste (`RemoteMCP.isDenied`), die nie übers Netz geht
//   - jeder Aufruf im Protokoll als „Netz-MCP“ (Werkzeugname, ok/Fehler, nie Argumente)
//   - aus im Nur-lokal-Modus; Ausschalten schließt den Listener sofort; „Schlüssel erneuern“ macht den alten ungültig
import Foundation
import Network
import Security

enum RemoteMCP {
  static let path = "/mcp"
  static let tokenAccount = "remote-mcp-token"
  static let actor = "Netz-MCP"
  static let maxBody = 256 * 1024
  static let maxConnections = 4
  static let perMinute = 60
  static let failLimit = 10
  static let failWindow: TimeInterval = 5 * 60
  static let blockFor: TimeInterval = 15 * 60
  static let recheckSeconds: UInt64 = 60

  /// Gehen NIE übers Netz, egal was die Freigabelisten sagen: Geheimnisse, Dateien, Kurzbefehle, Webhooks, Senden,
  /// Löschen/Archivieren, Skripte und Mods, PIN, Einstellungen.
  static let deniedNames: Set<String> = [
    "find_secret", "find_files", "read_vault_note", "search_vault", "save_vault_note", "run_shortcut", "list_shortcuts",
    "call_webhook", "send_telegram", "send_message", "send_mail", "draft_mail", "create_mod", "create_skill",
    "schedule_job", "add_trigger", "cancel_job", "forget_fact", "web_fetch", "team_send", "team_status", "team_mail_send", "team_decide",
  ]
  static let deniedPrefixes = ["delete_", "archive_", "trash_", "mod_", "run_", "set_", "forget_", "summar"]
  static let deniedParts = ["secret", "file", "shortcut", "webhook", "telegram", "script", "pin", "setting", "password"]

  static func isDenied(_ name: String) -> Bool {
    let n = name.lowercased()
    return deniedNames.contains(n) || deniedPrefixes.contains(where: n.hasPrefix) || deniedParts.contains(where: n.contains)
  }

  /// Lesend (Standard): dieselbe Liste wie Hermes „Nur lesen“.
  static var readTools: [String] { HermesConnector.readOnlyTools.filter { !isDenied($0) } }
  /// Zusätzlich mit „Schreiben“: Anlegen/Abhaken/Verschieben und remember_fact (nur als Karte am Mac).
  static var writeTools: [String] {
    (TabyMCPHost.allowed.filter { !HermesConnector.readOnlyTools.contains($0) } + ["remember_fact"]).filter { !isDenied($0) }
  }

  static func offered(write: Bool) -> [String] { write ? readTools + writeTools : readTools }

  // MARK: Adressen

  /// 100.64.0.0/10 (Tailscale / CGNAT).
  static func inTailscaleRange(_ ip: String) -> Bool {
    let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
    let o = parts.compactMap { $0.count <= 3 && $0.allSatisfy(\.isASCII) ? UInt8($0) : nil }
    guard parts.count == 4, o.count == 4 else { return false }
    return o[0] == 100 && (64...127).contains(o[1])
  }

  /// Eigene Tailscale-Adresse: ein utun-Interface mit IPv4 im erlaubten Bereich.
  static func tailscaleIPv4(_ interfaces: [LocalAddress], inRange: (String) -> Bool = inTailscaleRange) -> String? {
    interfaces.first { $0.interface.hasPrefix("utun") && inRange($0.ip) }?.ip
  }

  // MARK: Schlüssel

  /// 32 Zufallsbytes, base64url ohne Auffüllung (43 Zeichen). Ohne Zufall kein Schlüssel.
  static func randomToken() -> String? {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
    return Data(bytes).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

  /// Werkzeugname fürs Protokoll: nur harmlose Zeichen, gekappt (kommt von außen).
  static func safeName(_ name: String) -> String {
    let ok = name.prefix(64).filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    return ok.isEmpty ? "?" : String(ok)
  }
}

/// Wann der Netz-MCP lauscht (reine Regel, auch für die Anzeige).
enum RemoteMCPState: Equatable {
  case off
  case localOnly
  case noTailscale
  case listen(ip: String)

  static func decide(enabled: Bool, localOnly: Bool, tailscaleIP: String?) -> RemoteMCPState {
    guard enabled else { return .off }
    if localOnly { return .localOnly }
    guard let ip = tailscaleIP else { return .noTailscale }
    return .listen(ip: ip)
  }
}

/// Rate-Limit je IP und Sperre nach Fehlversuchen. Nur im Speicher.
final class RemoteMCPGate: @unchecked Sendable {
  enum Verdict: Equatable { case ok, unauthorized, blocked, rateLimited }

  private let token: @Sendable () -> String?
  private let now: @Sendable () -> Date
  private let lock = NSLock()
  private var requests: [String: [Date]] = [:]
  private var failures: [String: [Date]] = [:]
  private var blockedUntil: [String: Date] = [:]
  /// Meldet eine neue Sperre (fürs Protokoll).
  var onBlock: (@Sendable (String) -> Void)?

  init(token: @escaping @Sendable () -> String?, now: @escaping @Sendable () -> Date) {
    self.token = token; self.now = now
  }

  func check(peer: String, authorization: String?) -> Verdict {
    lock.lock()
    let t = now()
    if let until = blockedUntil[peer] {
      if t < until { lock.unlock(); return .blocked }
      blockedUntil[peer] = nil; failures[peer] = nil
    }
    var stamps = requests[peer, default: []].filter { t.timeIntervalSince($0) < 60 }
    guard stamps.count < RemoteMCP.perMinute else { requests[peer] = stamps; lock.unlock(); return .rateLimited }
    stamps.append(t)
    requests[peer] = stamps
    lock.unlock()

    let given = authorization ?? ""
    if given.hasPrefix("Bearer "), let expected = token(), !expected.isEmpty,
       IncomingHook.sameToken(String(given.dropFirst(7)), expected) {
      return .ok
    }
    lock.lock()
    var fails = failures[peer, default: []].filter { t.timeIntervalSince($0) < RemoteMCP.failWindow }
    fails.append(t)
    var newlyBlocked = false
    if fails.count >= RemoteMCP.failLimit {
      blockedUntil[peer] = t.addingTimeInterval(RemoteMCP.blockFor)
      fails = []
      newlyBlocked = true
    }
    failures[peer] = fails
    lock.unlock()
    if newlyBlocked { onBlock?(peer) }
    return .unauthorized
  }
}

/// Werkzeuge fürs Netz: nur die freigegebene Liste, Sperrliste zuletzt nochmal, Bestätigungen nur als Karte, Protokoll.
final class RemoteMCPHost: MCPToolHost, @unchecked Sendable {
  private let inner: TabyMCPHost
  private let write: @Sendable () -> Bool
  private let confirm: @Sendable (String, JSONValue) async -> JSONValue
  private let audit: @Sendable (String, Bool, String?) -> Void

  /// `audit(tool, ok, summary)`; `confirm` legt die Bestätigungskarte am Mac an (führt nie aus).
  init(store: Store, clock: Clock, calendar: @escaping () -> ToolCalendarAccess, onMutation: @escaping () -> Void,
       write: @escaping @Sendable () -> Bool, confirm: @escaping @Sendable (String, JSONValue) async -> JSONValue,
       audit: @escaping @Sendable (String, Bool, String?) -> Void) {
    self.write = write; self.confirm = confirm; self.audit = audit
    inner = TabyMCPHost(store: store, clock: clock, calendar: calendar, onMutation: onMutation, readOnlyMode: { !write() })
  }

  private func offered() -> [String] { RemoteMCP.offered(write: write()).filter { !RemoteMCP.isDenied($0) } }

  func tools() -> [MCPTool] {
    let names = offered()
    let read = Set(RemoteMCP.readTools)
    return ToolRegistry.definitions.filter { names.contains($0.name) }.map { def in
      MCPTool(name: def.name, title: TabyMCPHost.title(def.name), description: def.description,
              inputSchema: def.parameters, readOnly: read.contains(def.name))
    }
  }

  func call(name: String, arguments: JSONValue) async -> MCPToolResult {
    let tool = RemoteMCP.safeName(name)
    guard !RemoteMCP.isDenied(name), offered().contains(name) else {
      audit(tool, false, "Netz-MCP: Werkzeug nicht freigegeben")
      return MCPToolResult(text: "Werkzeug \"\(tool)\" ist über das Netz nicht freigegeben.", isError: true)
    }
    if ToolRegistry.confirmationRequired.contains(name) {
      // Nie automatisch: nur die Karte in der Insel; ausgeführt wird erst nach dem Klick am Mac.
      let out = await confirm(name, arguments)
      let asked = out["code"]?.stringValue == "NEEDS_CONFIRMATION" || out["needsConfirmation"]?.boolValue == true
      audit(tool, asked, "Netz-MCP: Bestätigung am Mac angefragt")
      return MCPToolResult(text: out.jsonString(), isError: !asked)
    }
    let result = await inner.call(name: name, arguments: arguments)
    audit(tool, !result.isError, nil)
    return result
  }
}

/// `MCPProtocol` ist synchron; diese Brücke wartet auf einem GCD-Thread auf den async Host (wie MCPBridgeServer).
private final class BlockingHostBackend: MCPToolBackend, @unchecked Sendable {
  let host: MCPToolHost
  init(_ host: MCPToolHost) { self.host = host }
  func listTools() throws -> [MCPTool] { host.tools() }
  func call(name: String, arguments: JSONValue) throws -> MCPToolResult {
    final class Box: @unchecked Sendable { var value: MCPToolResult? }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let host = self.host
    Task.detached { box.value = await host.call(name: name, arguments: arguments); done.signal() }
    done.wait()
    return box.value ?? MCPToolResult(text: "Lumi hat kein Ergebnis geliefert.", isError: true)
  }
}

/// HTTP-Seite: Gate, Pfad, Methode, dann JSON-RPC über `MCPProtocol` (gleiche Logik wie lumi-mcp über stdio).
final class RemoteMCPHandler: @unchecked Sendable {
  let gate: RemoteMCPGate
  private let backend: BlockingHostBackend

  init(gate: RemoteMCPGate, host: MCPToolHost) {
    self.gate = gate; backend = BlockingHostBackend(host)
  }

  func handle(_ r: IncomingHook.Request, peer: String) async -> HTTPReply {
    switch gate.check(peer: peer, authorization: r.headers["authorization"]) {
    case .blocked, .rateLimited: return HTTPReply(status: 429, headers: ["Retry-After": "60"])
    case .unauthorized: return HTTPReply(status: 401, headers: ["WWW-Authenticate": "Bearer"])
    case .ok: break
    }
    // Browser schicken Origin mit (DNS-Rebinding); Hermes und andere Agenten nicht.
    if r.headers["origin"] != nil { return HTTPReply(status: 403) }
    let target = r.target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? r.target
    guard target == RemoteMCP.path else { return HTTPReply(status: 404) }
    guard r.method == "POST" else { return HTTPReply(status: 405, headers: ["Allow": "POST"]) }
    guard r.body.count <= RemoteMCP.maxBody else { return HTTPReply(status: 413) }
    let text = String(decoding: r.body, as: UTF8.self)
    let backend = self.backend
    let out: String? = await withCheckedContinuation { c in
      DispatchQueue.global().async { c.resume(returning: MCPProtocol.handle(text, backend: backend, log: { _ in })) }
    }
    guard let out else { return HTTPReply(status: 202) }  // Notification
    return HTTPReply(status: 200, headers: ["Content-Type": "application/json"], body: Data(out.utf8))
  }
}

public struct RemoteMCPStatus: Equatable, Sendable {
  public var enabled: Bool
  public var running: Bool
  public var ip: String?
  public var port: Int
  public var write: Bool
  /// Hinweis auf Deutsch (z. B. „Tailscale ist nicht verbunden“); nil = alles gut.
  public var notice: String?
  public var hasToken: Bool
  public var incomingTailnetURL: String?

  public init(enabled: Bool = false, running: Bool = false, ip: String? = nil, port: Int = 8741, write: Bool = false,
              notice: String? = nil, hasToken: Bool = false, incomingTailnetURL: String? = nil) {
    self.enabled = enabled; self.running = running; self.ip = ip; self.port = port; self.write = write
    self.notice = notice; self.hasToken = hasToken; self.incomingTailnetURL = incomingTailnetURL
  }
}

/// Umgebung für Tailscale; Prüfungen setzen Interfaces und den erlaubten Bereich (dann 127.0.0.1).
public struct TailnetEnvironment: Sendable {
  public var interfaces: @Sendable () -> [LocalAddress] = { SystemNetwork().localAddresses() }
  /// shortcut: nur Prüfungen ändern das (127.0.0.1 statt 100.64/10); die App nutzt immer den Tailscale-Bereich.
  public var inRange: @Sendable (String) -> Bool = { RemoteMCP.inTailscaleRange($0) }
  /// Prüfungen: auch ohne laufende App lauschen.
  public var listenWithoutApp = false
  public init() {}
}

extension CoreServices {
  // MARK: Schlüssel

  func readRemoteMCPToken() -> String? {
    let t = (try? connectionSecret(RemoteMCP.tokenAccount).get()) ?? nil
    return (t?.isEmpty ?? true) ? nil : t
  }

  @discardableResult
  func ensureRemoteMCPToken() -> String? {
    if let t = readRemoteMCPToken() { return t }
    guard let t = RemoteMCP.randomToken() else { return nil }
    try? connectionSecret(RemoteMCP.tokenAccount).set(t)
    return t
  }

  /// Neuer Schlüssel; der alte gilt ab sofort nicht mehr (das Gate liest bei jeder Anfrage aus dem Schlüsselbund).
  @discardableResult
  func renewRemoteMCPToken() -> String? {
    guard let t = RemoteMCP.randomToken() else { return nil }
    try? connectionSecret(RemoteMCP.tokenAccount).set(t)
    audit(actor: RemoteMCP.actor, tool: "remote_mcp_token", confirmed: true, ok: true, summary: "Netz-MCP: Schlüssel erneuert")
    return t
  }

  // MARK: Start/Stopp

  var tailscaleIP: String? {
    RemoteMCP.tailscaleIPv4(options.tailnet.interfaces(), inRange: options.tailnet.inRange)
  }

  func makeRemoteMCPHandler() -> RemoteMCPHandler {
    let secrets = options.connectionSecrets
    let clock = self.clock
    let gate = RemoteMCPGate(token: { (try? secrets(RemoteMCP.tokenAccount).get()) ?? nil }, now: { clock.now() })
    gate.onBlock = { [weak self] ip in
      Task { @MainActor in
        self?.audit(actor: RemoteMCP.actor, tool: "remote_mcp_blocked", confirmed: false, ok: false,
                    summary: "Netz-MCP: \(ip) nach 10 Fehlversuchen für 15 Minuten gesperrt")
      }
    }
    let box = calendarBox
    let writeBox = remoteMCPWriteBox
    let host = RemoteMCPHost(
      store: store, clock: clock, calendar: { box.value },
      onMutation: { [weak self] in Task { @MainActor in self?.changed() } },
      write: { writeBox.value },
      confirm: { [weak self] name, args in
        guard let self else { return ToolJSON.failure(code: "ERROR", error: "Lumi beendet.") }
        return await self.requestConfirmation(name: name, argumentsJSON: args.jsonString())
      },
      audit: { [weak self] tool, ok, summary in
        Task { @MainActor in self?.audit(actor: RemoteMCP.actor, tool: tool, confirmed: false, ok: ok, summary: summary) }
      })
    return RemoteMCPHandler(gate: gate, host: host)
  }

  /// Netz-MCP und eingehenden Webhook auf Tailscale nach Einstellungen und aktueller Tailscale-Adresse (neu) binden.
  func applyTailnet() {
    let c = settings.connections
    remoteMCPWriteBox.value = c.remoteMCPWrite
    let canListen = options.plannerInterval != nil || options.tailnet.listenWithoutApp
    let ip = (c.remoteMCPEnabled || (c.incomingWebhook && c.incomingWebhookTailscale)) && !settings.localOnly ? tailscaleIP : nil
    let inRange = options.tailnet.inRange

    // Netz-MCP
    let state = RemoteMCPState.decide(enabled: c.remoteMCPEnabled, localOnly: settings.localOnly, tailscaleIP: ip)
    if case .listen = state { ensureRemoteMCPToken() }
    if case .listen(let addr) = state, canListen {
      if remoteMCPServer?.bindHost != addr || remoteMCPServer?.port != c.remoteMCPPort {
        remoteMCPServer?.stop()
        let handler = makeRemoteMCPHandler()
        let server = HTTPListener(port: c.remoteMCPPort, bindHost: addr, maxBody: RemoteMCP.maxBody,
                                  maxConnections: RemoteMCP.maxConnections, allowPeer: { inRange($0) },
                                  respond: { r, peer in await handler.handle(r, peer: peer) })
        remoteMCPServer = server
        remoteMCPError = nil
        let port = c.remoteMCPPort
        server.startAsync { [weak self, weak server] msg in
          Task { @MainActor in
            guard let self, let server, self.remoteMCPServer === server else { return }
            self.remoteMCPServer = nil
            self.remoteMCPError = "Port \(port) lässt sich nicht öffnen (vielleicht belegt)."
            TabyLog.error(.core, "Netz-MCP nicht gestartet (\(msg.prefix(80)))")
          }
        }
      }
    } else {
      remoteMCPServer?.stop(); remoteMCPServer = nil; remoteMCPError = nil
    }

    // Eingehender Webhook zusätzlich auf Tailscale (gleiches Token, gleiche Grenzen); Gegenstelle 100.64/10 oder Loopback.
    if c.incomingWebhook, c.incomingWebhookTailscale, !settings.localOnly, let addr = ip, canListen {
      if incomingTailnetServer?.bindHost != addr || incomingTailnetServer?.port != c.incomingWebhookPort {
        incomingTailnetServer?.stop()
        let server = IncomingWebhookServer(port: c.incomingWebhookPort, handler: incomingHandler(),
                                           bindHost: addr, allowPeer: { inRange($0) || $0.hasPrefix("127.") })
        incomingTailnetServer = server
        server.startAsync { [weak self, weak server] msg in
          Task { @MainActor in
            guard let self, let server, self.incomingTailnetServer === server else { return }
            self.incomingTailnetServer = nil
            TabyLog.error(.core, "Eingehender Webhook auf Tailscale nicht gestartet (\(msg.prefix(80)))")
          }
        }
      }
    } else {
      incomingTailnetServer?.stop(); incomingTailnetServer = nil
    }
    startTailnetWatch(needed: canListen && (c.remoteMCPEnabled || (c.incomingWebhook && c.incomingWebhookTailscale)) && !settings.localOnly)
  }

  /// Alle 60 s und bei Netzwechsel prüfen, ob sich die Tailscale-Adresse geändert hat (billig: nur getifaddrs).
  private func startTailnetWatch(needed: Bool) {
    guard needed else {
      tailnetWatch?.cancel(); tailnetWatch = nil
      tailnetMonitor?.cancel(); tailnetMonitor = nil
      return
    }
    guard tailnetWatch == nil else { return }
    tailnetWatch = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: RemoteMCP.recheckSeconds * 1_000_000_000)
        guard !Task.isCancelled else { break }
        self?.recheckTailnet()
      }
    }
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.recheckTailnet() } }
    monitor.start(queue: DispatchQueue(label: "lumi.tailnet.path"))
    tailnetMonitor = monitor
  }

  func recheckTailnet() {
    let ip = tailscaleIP
    let bound = remoteMCPServer?.bindHost ?? incomingTailnetServer?.bindHost
    if ip != bound { applyTailnet() }
  }

  // MARK: Anzeige, Kopieren, Test

  func currentRemoteMCPStatus() -> RemoteMCPStatus {
    let c = settings.connections
    let ip = tailscaleIP
    let state = RemoteMCPState.decide(enabled: c.remoteMCPEnabled, localOnly: settings.localOnly, tailscaleIP: ip)
    let notice: String?
    switch state {
    case .off: notice = nil
    case .localOnly: notice = "Im Nur-lokal-Modus bleibt der Netz-Zugang aus."
    case .noTailscale: notice = "Tailscale ist nicht verbunden."
    case .listen: notice = remoteMCPError
    }
    var hook: String?
    if c.incomingWebhook, c.incomingWebhookTailscale, let ip, !settings.localOnly {
      hook = "http://\(ip):\(c.incomingWebhookPort)\(IncomingHook.path)"
    }
    return RemoteMCPStatus(enabled: c.remoteMCPEnabled, running: remoteMCPServer != nil, ip: ip, port: c.remoteMCPPort,
                           write: c.remoteMCPWrite, notice: notice, hasToken: readRemoteMCPToken() != nil,
                           incomingTailnetURL: hook)
  }

  /// Block für Hermes auf der VM. `withToken` false = Schlüssel als Platzhalter (für die Anzeige).
  func remoteMCPYAML(withToken: Bool) -> String? {
    let c = settings.connections
    // Über das Relay: ein Eintrag mit der Relay-Adresse (gleicher Schlüssel); die Tailscale-Adresse braucht Hermes dann nicht.
    let relayURL = c.hermesViaRelay ? RelayAssistantRules.relayMCPURL(c.relayURL) : nil
    guard let ip = tailscaleIP ?? (relayURL == nil ? nil : "") else { return nil }
    return HermesConnector.remoteBlock(ip: ip, port: c.remoteMCPPort, token: withToken ? ensureRemoteMCPToken() : nil,
                                       readOnly: !c.remoteMCPWrite, url: relayURL)
  }

  /// Kopiert den Block samt Schlüssel verborgen in die Zwischenablage und leert sie nach 60 s (wie die Geheimnis-Suche).
  func copyRemoteMCPYAML() -> Bool {
    guard let yaml = remoteMCPYAML(withToken: true) else { return false }
    let clipboard = options.secretClipboard
    let recorded = clipboard.copySecret(yaml)
    Task.detached {
      try? await Task.sleep(nanoseconds: CoreServices.secretClipboardSeconds * 1_000_000_000)
      clipboard.clearIfOwned(recorded)
    }
    return true
  }

  /// Prüft Listener, Schlüssel und Werkzeugliste ohne Netz-Umweg: Die Tailscale-App auf dem Mac leitet Anfragen
  /// an die eigene 100.x-Adresse in den Tunnel und nicht zurück, eine Selbstanfrage scheitert also immer (000).
  func testRemoteMCP() async -> String {
    guard let server = remoteMCPServer, let token = readRemoteMCPToken() else {
      return currentRemoteMCPStatus().notice ?? "Der Netz-Zugang ist aus."
    }
    guard let port = server.boundPort else { return "Lumi hört noch nicht auf \(server.bindHost)." }
    let handler = makeRemoteMCPHandler()
    func post(_ body: String) async -> HTTPReply {
      await handler.handle(IncomingHook.Request(method: "POST", target: RemoteMCP.path,
                                                headers: ["authorization": "Bearer \(token)", "content-type": "application/json"],
                                                body: Data(body.utf8)), peer: "selbsttest")
    }
    let r1 = await post(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"lumi-selbsttest","version":"1"}}}"#)
    guard r1.status == 200 else { return "Antwort \(r1.status) beim Verbinden." }
    let r2 = await post(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
    guard r2.status == 200, let tools = JSONValue.parse(String(decoding: r2.body, as: UTF8.self))?["result"]?["tools"]?.arrayValue
    else { return "Werkzeugliste nicht erhalten." }
    return "Bereit auf \(server.bindHost):\(port), \(tools.count) Werkzeuge. Von außen (z. B. der VM) testen; vom Mac selbst geht es über Tailscale nicht."
  }
}

public extension TabyServices {
  func remoteMCPStatus() async -> RemoteMCPStatus? { (self as? CoreServices)?.currentRemoteMCPStatus() }
  /// Block für die Anzeige (Schlüssel als Platzhalter); nil ohne Tailscale.
  func remoteMCPConfigPreview() async -> String? { (self as? CoreServices)?.remoteMCPYAML(withToken: false) }
  /// Block mit Schlüssel in die Zwischenablage (wird nach 60 s geleert).
  func copyRemoteMCPConfig() async -> Bool { (self as? CoreServices)?.copyRemoteMCPYAML() ?? false }
  func renewRemoteMCPKey() async -> Bool { (self as? CoreServices)?.renewRemoteMCPToken() != nil }
  func testRemoteMCPConnection() async -> String { await (self as? CoreServices)?.testRemoteMCP() ?? "Nicht verfügbar." }
}
