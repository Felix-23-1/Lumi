// Eingehender Webhook (optional, Standard aus): lauscht NUR auf 127.0.0.1:<Port>.
// Erlaubt ist ausschließlich POST /lumi/hook mit „Authorization: Bearer <Token>“ und
// {"type":"task"|"note"|"notify","title","body"}. Keine Werkzeug-Ausführung von außen.
import Foundation
import Network
import Security

/// Für die Oberfläche: Pfad des eingehenden Webhooks.
public enum IncomingWebhookInfo {
  public static let path = IncomingHook.path
  /// Pfad für die Hinweise des Agententeam-Dashboards (eigener Token).
  public static let teamPath = AgentTeamHook.path
}

enum IncomingHook {
  static let path = "/lumi/hook"
  static let maxBody = 64 * 1024
  static let maxHeader = 16 * 1024
  static let perMinute = 30
  static let tokenAccount = "incoming-webhook-token"

  struct Request {
    var method: String
    var target: String
    var headers: [String: String]  // Namen klein
    var body: Data
  }

  enum Parsed {
    case incomplete
    case request(Request)
    case tooLarge
    case malformed
  }

  struct Response: Equatable {
    var status: Int
    var message: String
    var reason: String {
      switch status {
      case 200: "OK"
      case 400: "Bad Request"
      case 401: "Unauthorized"
      case 404: "Not Found"
      case 405: "Method Not Allowed"
      case 413: "Payload Too Large"
      case 429: "Too Many Requests"
      default: "Error"
      }
    }
  }

  enum Action: Equatable {
    case task(title: String, body: String)
    case note(title: String, body: String)
    case notify(title: String, body: String)
  }

  /// Roh-Bytes → Anfrage. Meldet „zu groß“ schon anhand von Content-Length, ohne den Rumpf abzuwarten.
  static func parse(_ data: Data, maxBody: Int = maxBody) -> Parsed {
    let sep = Data("\r\n\r\n".utf8)
    guard let end = data.range(of: sep) else { return data.count > maxHeader ? .malformed : .incomplete }
    guard end.lowerBound <= maxHeader else { return .malformed }
    let head = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self)
    var lines = head.components(separatedBy: "\r\n")
    let first = lines.removeFirst().split(separator: " ")
    guard first.count == 3 else { return .malformed }
    var headers: [String: String] = [:]
    for l in lines {
      guard let colon = l.firstIndex(of: ":") else { return .malformed }
      headers[l[..<colon].lowercased()] = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    if headers["transfer-encoding"] != nil { return .malformed }
    let length = headers["content-length"].flatMap { Int($0) } ?? 0
    guard length >= 0 else { return .malformed }
    if length > maxBody { return .tooLarge }
    let body = data[end.upperBound...]
    if body.count < length { return .incomplete }
    return .request(Request(method: String(first[0]), target: String(first[1]), headers: headers,
                            body: Data(body.prefix(length))))
  }

  static func action(from body: Data) -> Action? {
    guard let v = JSONValue.parse(String(decoding: body, as: UTF8.self)), v.objectValue != nil,
          let type = v["type"]?.stringValue else { return nil }
    let text = v["body"]?.stringValue?.trimmedText ?? ""
    let title = String((v["title"]?.stringValue?.trimmedText ?? "").prefix(200))
    let cut = String(text.prefix(10_000))
    switch type {
    case "task": return title.isEmpty ? nil : .task(title: title, body: cut)
    case "note": return title.isEmpty ? nil : .note(title: title, body: cut)
    case "notify":
      let t = title.isEmpty ? String(cut.prefix(200)) : title
      return t.isEmpty ? nil : .notify(title: t, body: title.isEmpty ? "" : String(cut.prefix(500)))
    default: return nil
    }
  }

  static func randomToken() -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
      return UUID().uuidString + UUID().uuidString
    }
    return bytes.map { String(format: "%02x", $0) }.joined()
  }

  /// Laufzeit-unabhängiger Vergleich, damit die Antwortzeit nichts über das Token verrät.
  static func sameToken(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    var diff = x.count ^ y.count
    for i in 0..<max(x.count, y.count) { diff |= Int(i < x.count ? x[i] : 0) ^ Int(i < y.count ? y[i] : 0) }
    return diff == 0
  }
}

/// Prüft eine Anfrage der Reihe nach: Pfad, Methode, Token, Größe, Rate, Inhalt. Dann führt `perform` sie aus.
final class IncomingHookHandler: @unchecked Sendable {
  private let token: @Sendable () -> String?
  private let now: @Sendable () -> Date
  private let teamToken: @Sendable () -> String?
  private let onTeamEvent: @Sendable (String) async -> Void
  private let perform: @Sendable (IncomingHook.Action) async -> Void
  private let lock = NSLock()
  private var stamps: [Date] = []
  private var lastTeam: Date?

  /// `teamToken` und `onTeamEvent` gehören dem Pfad /lumi/agentteam (eigener Token, löst nur einen Abruf aus).
  init(token: @escaping @Sendable () -> String?, now: @escaping @Sendable () -> Date,
       teamToken: @escaping @Sendable () -> String? = { nil }, onTeamEvent: @escaping @Sendable (String) async -> Void = { _ in },
       perform: @escaping @Sendable (IncomingHook.Action) async -> Void) {
    self.token = token; self.now = now; self.teamToken = teamToken; self.onTeamEvent = onTeamEvent; self.perform = perform
  }

  private func authorized(_ r: IncomingHook.Request, _ expected: String?) -> Bool {
    let given = r.headers["authorization"] ?? ""
    guard given.hasPrefix("Bearer "), let expected, !expected.isEmpty else { return false }
    return IncomingHook.sameToken(String(given.dropFirst(7)), expected)
  }

  /// Hinweis des Agententeam-Dashboards: nur {"ereignis":"neu","art":…}, kein Inhalt; löst höchstens einen Abruf aus.
  private func handleTeam(_ r: IncomingHook.Request) async -> IncomingHook.Response {
    typealias R = IncomingHook.Response
    guard r.method == "POST" else { return R(status: 405, message: "Nur POST.") }
    guard authorized(r, teamToken()) else { return R(status: 401, message: "Token fehlt oder falsch.") }
    guard r.body.count <= AgentTeamHook.maxBody else { return R(status: 413, message: "Zu groß (höchstens 4 KB).") }
    guard allow(), allowTeam() else { return R(status: 429, message: "Zu viele Anfragen.") }
    guard AgentTeamHook.valid(r.body) else { return R(status: 400, message: "Erwartet {\"ereignis\":\"neu\",\"art\":…}.") }
    await onTeamEvent(JSONValue.parse(String(decoding: r.body, as: UTF8.self))?["art"]?.stringValue ?? "")
    return R(status: 200, message: "")
  }

  private func allowTeam() -> Bool {
    lock.lock(); defer { lock.unlock() }
    let t = now()
    if let last = lastTeam, t.timeIntervalSince(last) < AgentTeamHook.minGap { return false }
    lastTeam = t
    return true
  }

  func handle(_ r: IncomingHook.Request) async -> IncomingHook.Response {
    typealias R = IncomingHook.Response
    if r.target == AgentTeamHook.path { return await handleTeam(r) }
    guard r.target == IncomingHook.path else { return R(status: 404, message: "Nicht gefunden.") }
    guard r.method == "POST" else { return R(status: 405, message: "Nur POST.") }
    guard authorized(r, token()) else { return R(status: 401, message: "Token fehlt oder falsch.") }
    guard r.body.count <= IncomingHook.maxBody else { return R(status: 413, message: "Zu groß (höchstens 64 KB).") }
    guard allow() else { return R(status: 429, message: "Zu viele Anfragen (höchstens 30 pro Minute).") }
    guard let action = IncomingHook.action(from: r.body) else {
      return R(status: 400, message: "Erwartet {\"type\":\"task\"|\"note\"|\"notify\",\"title\",\"body\"}.")
    }
    await perform(action)
    return R(status: 200, message: "ok")
  }

  private func allow() -> Bool {
    lock.lock(); defer { lock.unlock() }
    let t = now()
    stamps.removeAll { t.timeIntervalSince($0) >= 60 }
    guard stamps.count < IncomingHook.perMinute else { return false }
    stamps.append(t)
    return true
  }
}

/// Rohe HTTP-Antwort eines `HTTPListener`.
struct HTTPReply: Equatable {
  var status: Int
  var headers: [String: String] = [:]
  var body = Data()

  static func json(_ status: Int, _ v: JSONValue) -> HTTPReply {
    HTTPReply(status: status, headers: ["Content-Type": "application/json"], body: Data(v.jsonString().utf8))
  }

  init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
    self.status = status; self.headers = headers; self.body = body
  }

  /// Antwort des eingehenden Webhooks: {"ok","message"}.
  init(_ r: IncomingHook.Response) {
    var o: [String: JSONValue] = ["ok": .bool(r.status == 200)]
    if !r.message.isEmpty { o["message"] = .string(r.message) }
    self = .json(r.status, .object(o))
  }

  var reason: String {
    switch status {
    case 202: "Accepted"
    case 403: "Forbidden"
    default: IncomingHook.Response(status: status, message: "").reason
    }
  }
}

/// Kleiner TCP/HTTP-Server (Network.framework) auf genau einer IPv4-Adresse. Je Verbindung eine Anfrage, danach zu.
/// Gegenstellen, die `allowPeer` nicht erlaubt, werden sofort geschlossen.
class HTTPListener: @unchecked Sendable {
  let port: Int
  /// Adresse, auf der gelauscht wird (Standard 127.0.0.1; für Tailscale die eigene 100.x-Adresse).
  let bindHost: String
  private let maxBody: Int
  private let maxConnections: Int
  private let allowPeer: @Sendable (String) -> Bool
  private let respond: @Sendable (IncomingHook.Request, String) async -> HTTPReply
  private let queue = DispatchQueue(label: "lumi.http-listener")
  private var listener: NWListener?
  private var open = 0
  private let ready = DispatchSemaphore(value: 0)
  private var failure: String?
  /// Bis dahin muss der Kopf da sein (Sekunden); danach hat die Antwort noch bis `maxSeconds`.
  static let headerTimeout: Double = 10
  static let maxSeconds: Double = 60

  init(port: Int, bindHost: String = "127.0.0.1", maxBody: Int, maxConnections: Int,
       allowPeer: @escaping @Sendable (String) -> Bool,
       respond: @escaping @Sendable (IncomingHook.Request, String) async -> HTTPReply) {
    self.port = port; self.bindHost = bindHost; self.maxBody = maxBody; self.maxConnections = maxConnections
    self.allowPeer = allowPeer; self.respond = respond
  }

  /// Gebundener Port (bei Port 0 der vom System gewählte).
  var boundPort: Int? { queue.sync { listener?.port.map { Int($0.rawValue) } } }

  /// Blockiert bis zu 3 s (nur für Prüfungen); die App startet über `startAsync`.
  func start() throws {
    let l = try makeListener()
    l.start(queue: queue)
    listener = l
    _ = ready.wait(timeout: .now() + 3)
    if let failure { l.cancel(); listener = nil; throw NSError(domain: "HTTPListener", code: 1, userInfo: [NSLocalizedDescriptionKey: failure]) }
  }

  /// Startet ohne zu warten; `completion` (auf der Server-Queue) meldet einen Fehler, sobald er bekannt ist.
  func startAsync(completion: @escaping @Sendable (String) -> Void) {
    do {
      let l = try makeListener()
      onFailure = { [weak self] msg in self?.listener?.cancel(); self?.listener = nil; completion(msg) }
      l.start(queue: queue)
      listener = l
    } catch { completion("\(error)") }
  }

  private var onFailure: (@Sendable (String) -> Void)?

  private func makeListener() throws -> NWListener {
    guard let address = IPv4Address(bindHost) else {
      throw NSError(domain: "HTTPListener", code: 2, userInfo: [NSLocalizedDescriptionKey: "Ungültige Adresse"])
    }
    let params = NWParameters.tcp
    let p = port == 0 ? NWEndpoint.Port.any : NWEndpoint.Port(rawValue: UInt16(port)) ?? .any
    params.requiredLocalEndpoint = .hostPort(host: .ipv4(address), port: p)
    if address.isLoopback { params.requiredInterfaceType = .loopback }
    let l = try NWListener(using: params)
    l.newConnectionHandler = { [weak self] c in
      guard let self, let peer = Self.peerIPv4(c.endpoint), self.allowPeer(peer) else { c.cancel(); return }
      self.serve(c, peer: peer)
    }
    l.stateUpdateHandler = { [weak self] state in
      switch state {
      case .ready: self?.ready.signal()
      case .failed(let e): self?.failure = "\(e)"; self?.ready.signal(); self?.onFailure?("\(e)")
      default: break
      }
    }
    return l
  }

  /// IPv4 der Gegenstelle als „a.b.c.d“ (ohne Zonen-Anhang); alles andere nil.
  static func peerIPv4(_ e: NWEndpoint) -> String? {
    guard case .hostPort(let host, _) = e else { return nil }
    switch host {
    case .ipv4(let a): return a.rawValue.map(String.init).joined(separator: ".")
    case .ipv6(let a):
      if a.isLoopback { return "127.0.0.1" }
      return a.asIPv4.map { $0.rawValue.map(String.init).joined(separator: ".") }
    default: return nil
    }
  }

  static func isLoopback(_ e: NWEndpoint) -> Bool {
    guard case .hostPort(let host, _) = e else { return false }
    switch host {
    case .ipv4(let a): return a.isLoopback
    case .ipv6(let a): return a.isLoopback
    case .name(let n, _): return n == "localhost"
    @unknown default: return false
    }
  }

  /// Schließt den Listener sofort (Not-Aus); offene Verbindungen enden spätestens nach `maxSeconds`.
  func stop() { queue.sync { listener?.cancel(); listener = nil } }

  private final class Buffer { var data = Data(); var parsed = false }

  private func serve(_ c: NWConnection, peer: String) {
    guard open < maxConnections else { c.cancel(); return }
    open += 1
    c.stateUpdateHandler = { [weak self] s in
      if case .cancelled = s { self?.queue.async { self?.open -= 1 } }
    }
    c.start(queue: queue)
    let buf = Buffer()
    queue.asyncAfter(deadline: .now() + Self.headerTimeout) { if !buf.parsed { c.cancel() } }
    queue.asyncAfter(deadline: .now() + Self.maxSeconds) { c.cancel() }
    let maxBody = self.maxBody
    func receive() {
      c.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, done, err in
        guard let self else { return }
        if let data { buf.data.append(data) }
        if buf.data.count > maxBody + IncomingHook.maxHeader { self.reply(c, .json(413, .object(["ok": false]))); return }
        switch IncomingHook.parse(buf.data, maxBody: maxBody) {
        case .incomplete:
          if done || err != nil { c.cancel() } else { receive() }
        case .request(let r):
          buf.parsed = true
          let respond = self.respond
          Task { self.reply(c, await respond(r, peer)) }
        case .tooLarge:
          buf.parsed = true
          self.reply(c, .json(413, .object(["ok": false, "message": .string("Zu groß.")])))
        case .malformed:
          buf.parsed = true
          self.reply(c, .json(400, .object(["ok": false, "message": .string("Ungültige Anfrage.")])))
        }
      }
    }
    receive()
  }

  private func reply(_ c: NWConnection, _ r: HTTPReply) {
    var head = "HTTP/1.1 \(r.status) \(r.reason)\r\n"
    for (k, v) in r.headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
    head += "Content-Length: \(r.body.count)\r\nConnection: close\r\n\r\n"
    var out = Data(head.utf8)
    out.append(r.body)
    c.send(content: out, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
  }
}

/// Eingehender Webhook: standardmäßig nur 127.0.0.1; mit Tailscale zusätzlich eine zweite Instanz auf der 100.x-Adresse.
final class IncomingWebhookServer: HTTPListener, @unchecked Sendable {
  init(port: Int, handler: IncomingHookHandler, bindHost: String = "127.0.0.1",
       allowPeer: @escaping @Sendable (String) -> Bool = { $0.hasPrefix("127.") }) {
    super.init(port: port, bindHost: bindHost, maxBody: IncomingHook.maxBody, maxConnections: 8, allowPeer: allowPeer,
               respond: { r, _ in HTTPReply(await handler.handle(r)) })
  }
}

extension CoreServices {
  /// Was ein eingehender Webhook darf: Aufgabe, Notiz oder Benachrichtigung. Sonst nichts.
  func applyIncoming(_ action: IncomingHook.Action) {
    switch action {
    case .task(let title, let body):
      _ = try? store.tasks.add(title: title, notes: body.isEmpty ? nil : body)
      audit(actor: AuditActor.webhook, tool: "incoming_task", confirmed: false, ok: true, summary: "Aufgabe über Webhook angelegt")
    case .note(let title, let body):
      _ = try? store.notes.add(title: title, content: body)
      audit(actor: AuditActor.webhook, tool: "incoming_note", confirmed: false, ok: true, summary: "Notiz über Webhook angelegt")
    case .notify(let title, let body):
      modNotifier.send(TabyNotification(title: title, body: body))
      audit(actor: AuditActor.webhook, tool: "incoming_notify", confirmed: false, ok: true, summary: "Benachrichtigung über Webhook")
    }
    changed()
  }

  /// Derselbe Handler für 127.0.0.1 und Tailscale (gemeinsames Rate-Limit).
  func incomingHandler() -> IncomingHookHandler {
    if let h = incomingHookHandler { return h }
    let h = makeIncomingHandler()
    incomingHookHandler = h
    return h
  }

  func makeIncomingHandler() -> IncomingHookHandler {
    let secrets = options.connectionSecrets
    let clock = self.clock
    return IncomingHookHandler(
      token: { (try? secrets(IncomingHook.tokenAccount).get()) ?? nil },
      now: { clock.now() },
      teamToken: { (try? secrets(AgentTeamHook.account).get()) ?? nil },
      onTeamEvent: { [weak self] art in await MainActor.run { self?.teamHookEvent(art) } },
      perform: { [weak self] a in await MainActor.run { self?.applyIncoming(a) } })
  }

  /// Token im Schlüsselbund; beim ersten Einschalten zufällig erzeugt.
  @discardableResult
  func ensureIncomingToken() -> String {
    let store = connectionSecret(IncomingHook.tokenAccount)
    if let t = (try? store.get()) ?? nil, !t.isEmpty { return t }
    let t = IncomingHook.randomToken()
    try? store.set(t)
    return t
  }

  /// Starten/Stoppen nach den Einstellungen. Der Port ist nur offen, solange der Schalter an ist.
  func applyConnections() {
    let c = settings.connections
    if c.incomingWebhook { ensureIncomingToken() }
    applyTailnet()
    guard options.plannerInterval != nil else { return }  // nur die laufende App öffnet Port und Netz
    if c.incomingWebhook {
      if incomingServer?.port != c.incomingWebhookPort {
        incomingServer?.stop(); incomingServer = nil
        let server = IncomingWebhookServer(port: c.incomingWebhookPort, handler: incomingHandler())
        // Asynchron: der MainActor wartet nicht auf den Listener.
        incomingServer = server
        incomingError = nil
        let port = c.incomingWebhookPort
        server.startAsync { [weak self, weak server] msg in
          Task { @MainActor in
            guard let self, let server, self.incomingServer === server else { return }
            self.incomingServer = nil
            self.incomingError = "Port \(port) lässt sich nicht öffnen (vielleicht belegt)."
            TabyLog.error(.core, "Eingehender Webhook nicht gestartet (\(msg.prefix(80)))")
          }
        }
      }
    } else {
      incomingServer?.stop(); incomingServer = nil; incomingError = nil
    }
    applyTelegram()
  }
}

public struct ConnectionsStatus: Equatable, Sendable {
  public var incomingRunning: Bool
  public var incomingPort: Int?
  public var incomingError: String?
  public var telegramPolling: Bool
  public var telegramError: String?
  /// Telegram läuft über den eigenen Server (lumi-relay).
  public var relayActive: Bool = false
  /// Der eigene Server meldet „Lumi unterwegs“ eingerichtet (OpenRouter-Schlüssel da); nil = unbekannt.
  public var relayAssistant: Bool? = nil
}

extension CoreServices {
  /// Eingehender Webhook: das Token zum Kopieren (nil = nie eingeschaltet).
  func readIncomingToken() -> String? {
    let t = (try? connectionSecret(IncomingHook.tokenAccount).get()) ?? nil
    return (t?.isEmpty ?? true) ? nil : t
  }

  /// Neues Token erzeugen; das alte gilt sofort nicht mehr.
  func renewIncomingToken() -> String {
    let t = IncomingHook.randomToken()
    try? connectionSecret(IncomingHook.tokenAccount).set(t)
    return t
  }

  func currentConnectionsStatus() -> ConnectionsStatus {
    ConnectionsStatus(incomingRunning: incomingServer != nil, incomingPort: incomingServer?.port,
                      incomingError: incomingError, telegramPolling: telegramTask != nil, telegramError: telegramError,
                      relayActive: telegramTask != nil && relayHealthy, relayAssistant: relay.assistantReady)
  }
}

public extension TabyServices {
  func incomingWebhookToken() async -> String? { (self as? CoreServices)?.readIncomingToken() }
  func regenerateIncomingWebhookToken() async -> String? { (self as? CoreServices)?.renewIncomingToken() }
  func connectionsStatus() async -> ConnectionsStatus? { (self as? CoreServices)?.currentConnectionsStatus() }
}
