// Eigener Relay-Server (lumi-relay, Ordner `relay/`): holt Telegram ab und sendet Erinnerungen, auch wenn der Mac schläft.
// Telegram erlaubt nur EINEN getUpdates-Abrufer je Bot: Ist das Relay an und erreichbar, holt nur das Relay ab, Lumi zieht
// die Nachrichten per Long-Poll vom Relay und gibt sie in denselben Weg (`handleTelegramMessage`: Freigabe, Lesen, PIN,
// Bestätigungen unverändert). Ist das Relay länger als 2 Minuten nicht erreichbar, holt Lumi selbst ab; ist es wieder da,
// übergibt Lumi zurück. Jede Anfrage ist mit HMAC-SHA256 signiert (Schlüssel nur im Schlüsselbund `relay-key`).
// Das Bot-Token geht nie an das Relay (nur in die Einrichtungsdatei, die der Nutzer selbst auf seinen Server kopiert).
import CryptoKit
import Foundation

enum RelayRules {
  static let keyAccount = "relay-key"
  /// Zeitplan für heute bis übermorgen (wie `reminderWindowEvents`).
  static let windowDays = 3
  static let downAfter: TimeInterval = 120
  static let heartbeatEvery: TimeInterval = 60
  static let pushEvery: TimeInterval = 600
  static let inboxWait = 25

  /// base64(HMAC-SHA256(key, method + "\n" + path + "\n" + time + "\n" + body)); `path` mit Query, wie gesendet.
  static func signature(key: Data, method: String, path: String, time: Int, body: Data) -> String {
    var msg = Data("\(method)\n\(path)\n\(time)\n".utf8)
    msg.append(body)
    return Data(HMAC<SHA256>.authenticationCode(for: msg, using: SymmetricKey(data: key))).base64EncodedString()
  }

  /// 32 zufällige Bytes, Base64.
  static func newKey() -> String { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString() }

  /// nil = Adresse in Ordnung. http nur für Heimnetz, Loopback, Tailscale und `.local`/`.ts.net`; sonst https.
  static func problem(_ raw: String) -> String? {
    guard let u = URLComponents(string: raw.trimmedText), let scheme = u.scheme?.lowercased(),
          let host = u.host?.lowercased(), !host.isEmpty else { return "Keine gültige Adresse." }
    guard u.user == nil, u.password == nil else { return "Bitte ohne Zugangsdaten in der Adresse." }
    switch scheme {
    case "https": return nil
    case "http": return isPrivateHost(host) ? nil : "http nur im Heimnetz oder über Tailscale, sonst https."
    default: return "Nur http oder https."
    }
  }

  static func isPrivateHost(_ raw: String) -> Bool {
    let h = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".ts.net") { return true }
    if h.contains(":") {
      // IPv6: Loopback, ULA fc00::/7 (auch Tailscale fd7a:…), Link-local fe80::/10.
      return h == "::1" || h.hasPrefix("fc") || h.hasPrefix("fd") || h.hasPrefix("fe8") || h.hasPrefix("fe9")
        || h.hasPrefix("fea") || h.hasPrefix("feb")
    }
    let parts = h.split(separator: ".", omittingEmptySubsequences: false)
    let octets = parts.compactMap { $0.allSatisfy(\.isASCII) ? UInt8($0) : nil }
    guard parts.count == 4, octets.count == 4 else { return false }
    switch (octets[0], octets[1]) {
    case (10, _), (127, _), (192, 168), (169, 254): return true
    case (172, 16...31): return true
    case (100, 64...127): return true  // Tailscale / CGNAT 100.64.0.0/10
    default: return false
    }
  }

  /// Zeitplan für das Relay: gleiche Regeln und gleicher Text wie Lumis eigene Erinnerungen.
  static func schedule(_ events: [CalendarEvent], _ s: TabySettings, now: Date, sent: [String: String],
                       chats: [Int]) -> [RelayReminder] {
    guard s.connections.telegramReminders, !chats.isEmpty else { return [] }
    let lead = TelegramReminderRules.lead(s)
    var out: [RelayReminder] = []
    for e in events.sorted(by: { $0.start < $1.start }) where !TelegramReminderRules.skips(e, s) {
      let key = TelegramReminderRules.eventKey(e)
      guard sent[key] == nil, let start = LocalTime.parse(e.start) else { continue }
      let until = start.timeIntervalSince(now)
      guard until >= -TelegramReminderRules.grace else { continue }
      let fire = max(start.addingTimeInterval(-lead), now)
      let minutes = max(0, Int((start.timeIntervalSince(fire) / 60).rounded(.up)))
      out.append(RelayReminder(key: key, fireAt: Int(fire.timeIntervalSince1970), chatIds: chats,
                               text: TelegramReminderRules.message(line: TelegramReminderRules.line(e), minutes: minutes)))
    }
    return out
  }

  /// Inhalt der `.env` für das Relay: genau Token, Chats, Schlüssel (und die Zeitzone, kein Geheimnis).
  /// Kurze, nicht umkehrbare Kennung des Schlüssels (wie der Server sie meldet): zum Vergleichen, nie der Schlüssel.
  static func keyId(_ key: Data) -> String { SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined().prefix(8).description }

  /// Ältere Server kennen weder „Lumi unterwegs“ noch Hermes und nennen keinen Grund für eine Ablehnung.
  static let minimumServerVersion = "1.1.0"

  static func isOlder(_ version: String, than minimum: String) -> Bool {
    let a = version.split(separator: ".").map { Int($0) ?? 0 }, b = minimum.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(a.count, b.count) {
      let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
      if x != y { return x < y }
    }
    return false
  }

  /// Klartext zur Ablehnung (401): nennt Schlüssel-Kennungen oder die Zeitabweichung, damit man sieht, was nicht passt.
  static func authProblem(_ json: JSONValue?, lumiKeyId: String, now: Int) -> String {
    switch json?["reason"]?.stringValue {
    case "key":
      let server = json?["key_id"]?.stringValue ?? "?"
      return "Der Schlüssel passt nicht: Server \(server), Lumi \(lumiKeyId). Einrichtungsdatei neu sichern und die Zeile RELAY_KEY auf dem Server ersetzen, dann den Server neu erstellen."
    case "clock":
      let minutes = abs(now - (json?["server_time"]?.intValue ?? now)) / 60
      return "Die Uhr von Server und Mac weicht um etwa \(minutes) Min. ab. Auf dem Server die Zeit stellen (z. B. sudo timedatectl set-ntp true)."
    default:
      return "Server erreichbar, aber der Schlüssel passt nicht (oder die Uhr geht falsch). Schlüssel-Kennung in Lumi: \(lumiKeyId)."
    }
  }

  static func envFile(token: String, chats: [String], key: String, timeZone: String) -> String {
    let id = Data(base64Encoded: key).map(keyId) ?? "?"
    return """
    # lumi-relay – ENTHÄLT GEHEIMNISSE. Auf den Server kopieren (als .env, chmod 600), dann hier löschen.
    # Schlüssel-Kennung \(id): muss mit „key …“ in der Startzeile des Server-Logs übereinstimmen.
    TELEGRAM_BOT_TOKEN=\(token)
    ALLOWED_CHAT_IDS=\(chats.joined(separator: ","))
    RELAY_KEY=\(key)
    TZ=\(timeZone)
    # Lumi unterwegs (optional): Server antwortet selbst, wenn der Mac schläft. Eigener OpenRouter-Schlüssel mit Ausgabelimit.
    # OPENROUTER_API_KEY=
    # OPENROUTER_MODEL=
    # ASSISTANT_DAILY_CALLS=60

    """
  }


  /// Schreibt mit Rechten 0600 (nie erst lesbar für andere); eine alte Datei oder ein Link an der Stelle wird ersetzt.
  static func writePrivate(_ text: String, to path: String) -> Bool {
    unlink(path)
    let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    guard fchmod(fd, 0o600) == 0 else { return false }
    let bytes = Array(text.utf8)
    return bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == bytes.count
  }
}

struct RelayReminder: Codable, Equatable {
  var key: String
  var fireAt: Int
  var chatIds: [Int]
  var text: String
  enum CodingKeys: String, CodingKey { case key, fireAt = "fire_at", chatIds = "chat_ids", text }
}

/// Nur im Speicher: nach einem Neustart fragt Lumi das Relay einfach neu.
struct RelayState {
  var failingSince: Date?
  /// Relay zu lange nicht erreichbar: Lumi holt Telegram selbst ab und sendet selbst.
  var fallback = false
  var lastHeartbeat: Date?
  var lastPush: Date?
  var lastPushed: [RelayReminder]?
  // Lumi unterwegs (RelayAssistant.swift)
  var lastSnapshot: Date?
  /// Fingerabdruck der letzten Kopie; "off" = Server hat die Kopie gelöscht.
  var lastSnapshotKey: String?
  var lastJournal: Date?
  /// Der Server meldet einen OpenRouter-Schlüssel (nil = noch nicht gefragt).
  var assistantReady: Bool?
}

extension CoreServices {
  var relayKey: Data? {
    let raw = ((try? connectionSecret(RelayRules.keyAccount).get()) ?? nil)?.trimmedText ?? ""
    guard let d = Data(base64Encoded: raw), d.count >= 32 else { return nil }
    return d
  }

  func relayConfigured(_ s: TabySettings) -> Bool {
    s.connections.relayEnabled && !s.localOnly && RelayRules.problem(s.connections.relayURL) == nil && relayKey != nil
  }

  /// Relay an und erreichbar (oder noch keine 2 Minuten weg): dann holt und sendet nur das Relay.
  var relayHealthy: Bool { !relay.fallback && relayConfigured(settings) }

  /// Eine signierte Anfrage ohne Folgen für den Zustand. nil = Netzfehler.
  func relaySend(base: String, _ method: String, _ path: String, body: Data? = nil,
                 timeout: TimeInterval = 15) async -> (status: Int, json: JSONValue?)? {
    guard let key = relayKey else { return nil }
    // Zufälliges `n`: zwei gleiche Anfragen in derselben Sekunde sind sonst für das Relay eine Wiederholung.
    let sep = path.contains("?") ? "&" : "?"
    let target = path + sep + "n=" + UUID().uuidString.lowercased()
    var b = base.trimmedText
    while b.hasSuffix("/") { b.removeLast() }
    guard let url = URL(string: b + target), let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    let signed = comps.percentEncodedPath + (comps.percentEncodedQuery.map { "?\($0)" } ?? "")
    let payload = body ?? Data()
    let time = Int(clock.now().timeIntervalSince1970)
    var req = URLRequest(url: url, timeoutInterval: timeout)
    req.httpMethod = method
    if body != nil {
      req.httpBody = payload
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    req.setValue(String(time), forHTTPHeaderField: "X-Lumi-Time")
    req.setValue(RelayRules.signature(key: key, method: method, path: signed, time: time, body: payload), forHTTPHeaderField: "X-Lumi-Sig")
    guard let (data, resp) = try? await urlSession.data(for: req) else { return nil }
    return ((resp as? HTTPURLResponse)?.statusCode ?? 0, JSONValue.parse(String(decoding: data, as: UTF8.self)))
  }

  /// Signierte Anfrage an das eingestellte Relay; merkt Erreichbarkeit für den Rückfall. nil = nicht ok.
  func relayRequest(_ method: String, _ path: String, body: Data? = nil, timeout: TimeInterval = 15) async -> JSONValue? {
    let r = await relaySend(base: settings.connections.relayURL, method, path, body: body, timeout: timeout)
    let ok = r?.status == 200
    relayMark(ok: ok)
    // Nicht `nil` schreiben: JSONValue ist ExpressibleByNilLiteral, das wäre `.null` (= Erfolg).
    guard ok else { return Optional<JSONValue>.none }
    return r?.json ?? JSONValue.null
  }

  func relayMark(ok: Bool) {
    let now = clock.now()
    if ok {
      relay.failingSince = nil
      if relay.fallback {
        relay.fallback = false
        audit(actor: AuditActor.telegram, tool: "relay_back", confirmed: false, ok: true, summary: "Relay wieder erreichbar: es holt Telegram ab")
      }
      return
    }
    let since = relay.failingSince ?? now
    relay.failingSince = since
    if !relay.fallback && now.timeIntervalSince(since) > RelayRules.downAfter {
      relay.fallback = true
      relay.lastPushed = nil
      audit(actor: AuditActor.telegram, tool: "relay_down", confirmed: false, ok: false,
            summary: "Relay nicht erreichbar: Lumi holt Telegram selbst ab")
    }
  }

  /// Im 30-s-Takt (aus `telegramReminderTick`): Zeitplan bei Änderung und alle 10 Min, sonst Heartbeat alle 60 s.
  func relaySync(_ events: [CalendarEvent], _ s: TabySettings) async {
    let now = clock.now()
    let hadGap = relay.lastHeartbeat.map { now.timeIntervalSince($0) > RelayAssistantRules.gap } ?? true
    let items = RelayRules.schedule(events, s, now: now, sent: prunedSent(now), chats: telegramReminderChats.compactMap { Int($0) })
    let stale = relay.lastPush.map { now.timeIntervalSince($0) >= RelayRules.pushEvery } ?? true
    if items != relay.lastPushed || stale {
      let enc = JSONEncoder()
      enc.outputFormatting = .sortedKeys
      guard let body = try? enc.encode(items) else { return }
      if let r = await relayRequest("PUT", "/v1/schedule", body: body) {
        relay.lastPushed = items; relay.lastPush = now; relay.lastHeartbeat = now
        mergeSentReminders(r["sent"]?.arrayValue?.compactMap(\.stringValue) ?? [])
      }
    } else if relay.lastHeartbeat.map({ now.timeIntervalSince($0) >= RelayRules.heartbeatEvery }) ?? true {
      if let r = await relayRequest("POST", "/v1/heartbeat") {
        relay.lastHeartbeat = now
        relay.assistantReady = r["assistant"]?.boolValue
        mergeSentReminders(r["sent"]?.arrayValue?.compactMap(\.stringValue) ?? [])
      }
    }
    // Nur nach erfolgreichem Kontakt in diesem Takt: Snapshot für „Lumi unterwegs“ und das Journal.
    if !relay.fallback && relay.lastHeartbeat == now { await relayAssistantSync(events, s, hadGap: hadGap) }
  }

  /// Ein Long-Poll am Relay. Jede Nachricht wird vor der Verarbeitung quittiert (wie der Telegram-Offset): sie läuft nie zweimal.
  @discardableResult
  func relayPullOnce(wait: Int = RelayRules.inboxWait) async -> Bool {
    guard let r = await relayRequest("GET", "/v1/inbox?wait=\(wait)", timeout: TimeInterval(wait + 15)) else { return false }
    for m in r.arrayValue ?? [] {
      guard let uid = m["update_id"]?.intValue, let cid = m["chat_id"]?.intValue else { continue }
      guard await relayRequest("POST", "/v1/inbox/ack", body: Data(#"{"up_to":\#(uid)}"#.utf8)) != nil else { return false }
      await handleTelegramMessage(chat: String(cid), name: "", text: m["text"]?.stringValue ?? "",
                                  forwarded: m["forwarded"]?.boolValue ?? false, messageId: m["message_id"]?.intValue)
    }
    return true
  }

  /// Ein Durchlauf der Telegram-Schleife: Relay gesund → vom Relay ziehen; sonst selbst abholen und das Relay anklopfen
  /// (antwortet es, übergibt Lumi im nächsten Durchlauf zurück). Rückgabe: ok.
  func telegramLoopStep() async -> Bool {
    let s = settings
    guard relayConfigured(s) else {
      let r = await telegramPollOnce(timeout: TelegramRules.longPoll)
      telegramError = r.error
      return r.error == nil
    }
    if !relay.fallback {
      let ok = await relayPullOnce()
      telegramError = ok ? nil : (relay.fallback ? "Eigener Server nicht erreichbar, Lumi holt selbst ab." : nil)
      return ok
    }
    let r = await telegramPollOnce(timeout: TelegramRules.longPoll)
    telegramError = r.error ?? "Eigener Server nicht erreichbar, Lumi holt selbst ab."
    _ = await relayRequest("POST", "/v1/heartbeat")
    return r.error == nil
  }

  // MARK: Für die Einstellungsseite

  func storeNewRelayKey() -> Bool { (try? connectionSecret(RelayRules.keyAccount).set(RelayRules.newKey())) != nil }

  /// „Verbindung testen“: /v1/health (ohne Anmeldung), dann ein signierter Heartbeat.
  func runRelayTest(url: String) async -> ToolResult<String> {
    if let p = RelayRules.problem(url) { return .failure(code: "URL", error: p) }
    guard relayKey != nil else { return .failure(code: "NO_KEY", error: "Erst einen Schlüssel erzeugen.") }
    var b = url.trimmedText
    while b.hasSuffix("/") { b.removeLast() }
    guard let health = URL(string: b + "/v1/health") else { return .failure(code: "URL", error: "Keine gültige Adresse.") }
    guard let (data, resp) = try? await urlSession.data(for: URLRequest(url: health, timeoutInterval: 8)),
          (resp as? HTTPURLResponse)?.statusCode == 200,
          let v = JSONValue.parse(String(decoding: data, as: UTF8.self)), v["ok"]?.boolValue == true else {
      return .failure(code: "UNREACHABLE", error: "Server nicht erreichbar.")
    }
    let version = v["version"]?.stringValue ?? "?"
    guard let hb = await relaySend(base: b, "POST", "/v1/heartbeat", timeout: 8) else {
      return .failure(code: "UNREACHABLE", error: "Server nicht erreichbar.")
    }
    let old = RelayRules.isOlder(version, than: RelayRules.minimumServerVersion)
      ? " Der Server hat Version \(version) und ist veraltet: bitte den Ordner relay/ neu auf den Server kopieren und mit docker compose up -d --build neu bauen." : ""
    if hb.status == 401 {
      let id = relayKey.map(RelayRules.keyId) ?? "?"
      return .failure(code: "AUTH", error: RelayRules.authProblem(hb.json, lumiKeyId: id, now: Int(clock.now().timeIntervalSince1970)) + old)
    }
    guard hb.status == 200 else { return .failure(code: "RELAY", error: "Server antwortet unerwartet (\(hb.status)).") }
    relay.assistantReady = hb.json?["assistant"]?.boolValue
    return .ok("Verbunden mit lumi-relay \(version)" + (relay.assistantReady == true ? " · Unterwegs bereit" : "") + old)
  }

  /// „Einrichtungsdatei sichern …“: `.env` mit Token, Chats und Schlüssel, Rechte 0600. Ohne Schlüssel wird einer erzeugt.
  func writeRelaySetupFile(to url: URL) -> ToolResult<Empty> {
    guard let token = telegramToken else { return .failure(code: "NO_TOKEN", error: "Erst das Bot-Token hinterlegen.") }
    let chats = telegramReminderChats.filter { Int($0) != nil }
    guard !chats.isEmpty else { return .failure(code: "NO_CHAT", error: "Erst einen Chat freigeben.") }
    if relayKey == nil, !storeNewRelayKey() { return .failure(code: "KEYCHAIN", error: "Schlüssel nicht im Schlüsselbund gespeichert.") }
    guard let key = ((try? connectionSecret(RelayRules.keyAccount).get()) ?? nil)?.trimmedText else {
      return .failure(code: "KEYCHAIN", error: "Schlüssel nicht lesbar.")
    }
    let text = RelayRules.envFile(token: token, chats: chats, key: key, timeZone: TimeZone.current.identifier)
    guard RelayRules.writePrivate(text, to: url.path) else { return .failure(code: "WRITE", error: "Datei nicht gespeichert.") }
    audit(actor: AuditActor.telegram, tool: "relay_setup_file", confirmed: true, ok: true, summary: "Einrichtungsdatei für den eigenen Server gesichert")
    return .ok(Empty())
  }
}

public extension TabyServices {
  /// nil = Relay-Adresse in Ordnung, sonst der Grund.
  func relayAddressProblem(_ url: String) -> String? { RelayRules.problem(url) }
  func hasRelayKey() async -> Bool { (self as? CoreServices)?.relayKey != nil }
  /// Neuer zufälliger Schlüssel im Schlüsselbund; der alte gilt sofort nicht mehr.
  func generateRelayKey() async -> Bool { (self as? CoreServices)?.storeNewRelayKey() ?? false }
  func testRelay(url: String) async -> ToolResult<String> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return await core.runRelayTest(url: url)
  }
  func saveRelaySetupFile(to url: URL) async -> ToolResult<Empty> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return core.writeRelaySetupFile(to: url)
  }
}
