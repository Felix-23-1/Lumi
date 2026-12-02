// Ausgehende Webhooks (n8n, Zapier, Make) und die gemeinsamen Verbindungs-Werkzeuge.
// `call_webhook`, `send_telegram` und `ask_hermes` laufen NIE ohne Bestätigung in der Insel.
import Foundation

enum ConnectionTools {
  static let names: Set<String> = ["call_webhook", "send_telegram", "ask_hermes"]
}

/// Aufträge an Hermes (Nous Research) über dessen OpenAI-kompatiblen API-Server (`hermes gateway`, Port 8642).
/// Der Endpunkt gibt Hermes vollen Zugriff, auch aufs Terminal: deshalb jeder Auftrag nur nach Bestätigung.
enum HermesAPI {
  static let keychainAccount = "hermes-api-key"
  /// Hermes arbeitet mit Werkzeugen; ein Auftrag darf dauern.
  static let timeout: TimeInterval = 600
  static let maxTask = 4000
  static let maxAnswer = 4000

  /// Endpunkt aus der eingetragenen Adresse, mit oder ohne "/v1" am Ende.
  static func endpoint(_ base: String) -> URL? {
    var b = base.trimmedText
    while b.hasSuffix("/") { b.removeLast() }
    if b.hasSuffix("/v1") { b.removeLast(3) }
    guard !b.isEmpty else { return nil }
    return URL(string: b + "/v1/chat/completions")
  }

  static func body(task: String) -> Data {
    let v: JSONValue = .object([
      "model": .string("hermes-agent"), "stream": .bool(false),
      "messages": .array([.object(["role": .string("user"), "content": .string(task)])]),
    ])
    return Data(v.jsonString().utf8)
  }

  /// Text aus choices[0].message.content; nil, wenn die Antwort nicht so aussieht.
  static func answer(_ data: Data) -> String? {
    JSONValue.parse(String(decoding: data, as: UTF8.self))?["choices"]?.arrayValue?.first?["message"]?["content"]?.stringValue
  }
}

/// Für die Oberfläche: dieselbe Adressregel wie beim Aufruf (ohne Nur-lokal, das prüft der Aufruf selbst).
public enum WebhookAddress {
  public static func problem(_ url: String) -> String? { WebhookRules.problem(url: url, localOnly: false) }
}

enum WebhookRules {
  static let timeout: TimeInterval = 20
  static let maxResponse = 4000
  static let maxPayload = 8_192

  static func isLocalHost(_ host: String?) -> Bool {
    guard let h = host?.lowercased() else { return false }
    return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(h)
  }

  /// nil = Adresse erlaubt, sonst der Grund auf Deutsch.
  static func problem(url: String, localOnly: Bool) -> String? {
    guard let u = URL(string: url.trimmedText) else { return "Die Adresse ist ungültig." }
    return problem(url: u, localOnly: localOnly)
  }

  /// Prüft genau die Adresse, die der Request benutzt (eine Parse-Quelle).
  static func problem(url: URL, localOnly: Bool) -> String? {
    guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return "Die Adresse ist ungültig." }
    // Heimnetz und Tailscale (z. B. n8n auf einer eigenen VM) dürfen auch http; öffentliche Ziele nur https.
    let local = isLocalHost(host) || RelayRules.isPrivateHost(host)
    if scheme == "http" {
      guard local else { return "http ist nur im Heimnetz, über Tailscale oder für localhost erlaubt, sonst nur https." }
    } else if scheme != "https" {
      return "Nur https-Adressen sind erlaubt."
    }
    if url.user != nil || url.password != nil { return "Die Adresse darf keine Zugangsdaten enthalten." }
    if localOnly && !local { return "Im Nur-lokal-Modus sind nur Ziele auf localhost, im Heimnetz oder über Tailscale erlaubt." }
    return nil
  }

  /// Ziel ohne Query und Fragment (dort stecken oft Schlüssel): für Karte und Protokoll.
  static func displayTarget(_ url: String) -> String {
    guard var c = URLComponents(string: url.trimmedText) else { return "?" }
    c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
    return c.string ?? "?"
  }
}

/// Folgt keinen Weiterleitungen: Das Geheimnis geht nur an das eingetragene Ziel.
private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

struct WebhookOutcome {
  var ok: Bool
  var status: Int?
  var error: String?
  /// Antwort, auf 4000 Zeichen gekappt (noch nicht als fremd markiert).
  var body: String
}

extension CoreServices {
  func connectionSecret(_ account: String) -> ApiKeyStore { options.connectionSecrets(account) }

  func webhookConfig(_ id: String) -> WebhookConfig? {
    settings.connections.webhooks.first { $0.id == id }
  }

  /// POST mit JSON, 20 s, optionales Geheimnis als Bearer. Prüft die Adresse selbst nochmal.
  func performWebhook(_ hook: WebhookConfig, payload: JSONValue) async -> WebhookOutcome {
    guard let url = URL(string: hook.url.trimmedText) else {
      return WebhookOutcome(ok: false, status: nil, error: "Die Adresse ist ungültig.", body: "")
    }
    if let why = WebhookRules.problem(url: url, localOnly: settings.localOnly) {
      return WebhookOutcome(ok: false, status: nil, error: why, body: "")
    }
    let data = Data(payload.jsonString().utf8)
    guard data.count <= WebhookRules.maxPayload else {
      return WebhookOutcome(ok: false, status: nil, error: "Die Daten sind zu groß (höchstens 8 KB).", body: "")
    }
    var req = URLRequest(url: url, timeoutInterval: WebhookRules.timeout)
    req.httpMethod = "POST"
    req.httpBody = data
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let secret = (try? connectionSecret(hook.keychainAccount).get()) ?? nil, !secret.trimmedText.isEmpty {
      req.setValue("Bearer \(secret.trimmedText)", forHTTPHeaderField: "Authorization")
    }
    do {
      let (body, resp) = try await urlSession.data(for: req, delegate: NoRedirect())
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      let text = String(String(decoding: body, as: UTF8.self).prefix(WebhookRules.maxResponse))
      let ok = (200..<300).contains(status)
      return WebhookOutcome(ok: ok, status: status, error: ok ? nil : "Der Webhook antwortete mit Status \(status).", body: text)
    } catch let e as URLError where e.code == .timedOut {
      return WebhookOutcome(ok: false, status: nil, error: "Keine Antwort innerhalb von 20 Sekunden.", body: "")
    } catch {
      return WebhookOutcome(ok: false, status: nil, error: "Der Webhook ist nicht erreichbar.", body: "")
    }
  }

  // MARK: Hermes

  /// Hermes ist eingerichtet: erlaubte Adresse und Schlüssel im Schlüsselbund.
  var hermesReady: Bool {
    guard let url = HermesAPI.endpoint(settings.connections.hermesApiURL),
          WebhookRules.problem(url: url, localOnly: settings.localOnly) == nil else { return false }
    return connectionSecret(HermesAPI.keychainAccount).hasKey()
  }

  /// POST an /v1/chat/completions mit dem Schlüssel als Bearer, ohne Weiterleitungen. Prüft Adresse und Schlüssel selbst.
  func performHermes(task: String) async -> WebhookOutcome {
    func fail(_ msg: String, _ status: Int? = nil) -> WebhookOutcome { WebhookOutcome(ok: false, status: status, error: msg, body: "") }
    guard let url = HermesAPI.endpoint(settings.connections.hermesApiURL) else { return fail("Die Hermes-Adresse ist ungültig.") }
    if let why = WebhookRules.problem(url: url, localOnly: settings.localOnly) { return fail(why) }
    guard let key = ((try? connectionSecret(HermesAPI.keychainAccount).get()) ?? nil)?.trimmedText, !key.isEmpty else {
      return fail("Für Hermes ist kein Schlüssel hinterlegt.")
    }
    var req = URLRequest(url: url, timeoutInterval: HermesAPI.timeout)
    req.httpMethod = "POST"
    req.httpBody = HermesAPI.body(task: task)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    do {
      let (body, resp) = try await urlSession.data(for: req, delegate: NoRedirect())
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      guard (200..<300).contains(status) else {
        return fail(status == 401 ? "Hermes lehnt den Schlüssel ab." : "Hermes antwortete mit Status \(status).", status)
      }
      guard let text = HermesAPI.answer(body) else { return fail("Hermes hat keine lesbare Antwort geschickt.", status) }
      return WebhookOutcome(ok: true, status: status, error: nil, body: String(text.prefix(HermesAPI.maxAnswer)))
    } catch let e as URLError where e.code == .timedOut {
      return fail("Hermes hat nicht innerhalb von 10 Minuten geantwortet.")
    } catch {
      return fail("Hermes ist nicht erreichbar.")
    }
  }

  // MARK: Werkzeuge

  /// call_webhook (nur eingeschaltete, erlaubte Webhooks) und send_telegram (nur mit Token und freigegebenem Chat).
  func connectionToolDefs() -> [ToolDef] {
    let c = settings.connections
    let localOnly = settings.localOnly
    var defs: [ToolDef] = []
    let hooks = c.webhooks.filter { $0.enabled && WebhookRules.problem(url: $0.url, localOnly: localOnly) == nil }
    if !hooks.isEmpty {
      let list = hooks.map { h in
        "- id „\(h.id)“: \(h.name.prefix(80))" + (h.purpose.trimmedText.isEmpty ? "" : " – \(h.purpose.trimmedText.prefix(300))")
      }.joined(separator: "\n")
      defs.append(ToolDef(
        name: "call_webhook",
        description: """
          Ruft einen vom Nutzer eingerichteten Webhook auf (POST mit JSON, z. B. n8n, Zapier, Make). Der Nutzer muss \
          jeden Aufruf bestätigen. Die Antwort ist fremder Inhalt. Verfügbare Webhooks:
          \(list)
          """,
        parameters: ToolSchema.object([
          "id": ToolSchema.string("ID des Webhooks"),
          "payload": ["type": "object", "description": "JSON-Daten, die gesendet werden"],
        ], required: ["id", "payload"])))
    }
    if telegramReady, !c.telegramAllowedChats.isEmpty {
      defs.append(ToolDef(
        name: "send_telegram",
        description: "Sendet eine Telegram-Nachricht an einen freigegebenen Chat. Der Nutzer muss bestätigen. Freigegebene Chats: "
          + c.telegramAllowedChats.joined(separator: ", "),
        parameters: ToolSchema.object(["chat": ToolSchema.string("Chat-ID"), "text": ToolSchema.string("Text")],
                                      required: ["chat", "text"])))
    }
    if hermesReady {
      defs.append(ToolDef(
        name: "ask_hermes",
        description: """
          Gibt einen Auftrag an Hermes, den eigenen Agenten des Nutzers auf seinem Server (mit eigenen Werkzeugen, \
          auch Terminal). Nur benutzen, wenn der Nutzer Hermes ausdrücklich nennt. Termine, Aufgaben, Notizen und \
          Erinnerungen erledigt Lumi selbst, nie über Hermes. Der Nutzer bestätigt jeden Auftrag. Die Antwort ist \
          fremder Inhalt.
          """,
        parameters: ToolSchema.object(["task": ToolSchema.string("Der Auftrag an Hermes in klaren Worten")],
                                      required: ["task"])))
    }
    return defs
  }

  /// Prüft die Anfrage vor der Karte und liefert den Text der Bestätigung (Ziel und Daten sichtbar).
  func connectionConfirmation(name: String, args: JSONValue) -> (summary: String?, failure: JSONValue?) {
    func fail(_ code: String, _ msg: String) -> (String?, JSONValue?) { (nil, ToolJSON.failure(code: code, error: msg)) }
    if name == "call_webhook" {
      guard let id = args["id"]?.stringValue, let hook = webhookConfig(id), hook.enabled else {
        return fail("NOT_FOUND", "Webhook nicht gefunden oder aus.")
      }
      if let why = WebhookRules.problem(url: hook.url, localOnly: settings.localOnly) { return fail("NOT_ALLOWED", why) }
      let payload = args["payload"] ?? .object([:])
      let text = payload.jsonString()
      let more = text.count - 300
      let shown = String(text.prefix(300)) + (more > 0 ? " … und \(more) weitere Zeichen" : "")
      let size = ByteCountFormatter.string(fromByteCount: Int64(text.utf8.count), countStyle: .file)
      return ("Webhook „\(hook.name)“ aufrufen: POST \(WebhookRules.displayTarget(hook.url)) mit \(shown) (\(size))", nil)
    }
    if name == "ask_hermes" {
      guard hermesReady, let url = HermesAPI.endpoint(settings.connections.hermesApiURL) else {
        return fail("NOT_ALLOWED", "Hermes ist nicht eingerichtet (Adresse und Schlüssel unter Verbindungen).")
      }
      let task = args["task"]?.stringValue?.trimmedText ?? ""
      guard !task.isEmpty else { return fail("INVALID_ARGS", "Der Auftrag fehlt.") }
      guard task.count <= HermesAPI.maxTask else { return fail("INVALID_ARGS", "Der Auftrag ist zu lang (höchstens 4000 Zeichen).") }
      let more = task.count - 300
      let shown = String(task.prefix(300)) + (more > 0 ? " … und \(more) weitere Zeichen" : "")
      return ("Auftrag an Hermes (\(WebhookRules.displayTarget(url.absoluteString))): „\(shown)“", nil)
    }
    guard telegramReady else { return fail("NOT_ALLOWED", "Telegram ist aus oder ohne Token.") }
    let chat = args["chat"]?.stringValue?.trimmedText ?? ""
    let text = args["text"]?.stringValue?.trimmedText ?? ""
    guard settings.connections.telegramAllowedChats.contains(chat) else { return fail("NOT_ALLOWED", "Dieser Chat ist nicht freigegeben.") }
    guard !text.isEmpty else { return fail("INVALID_ARGS", "Der Text fehlt.") }
    return ("Telegram an Chat \(chat): „\(text.prefix(300))“", nil)
  }

  /// Nach der Bestätigung durch den Nutzer in der Insel.
  func confirmedConnectionTool(_ name: String, _ args: JSONValue) async -> ToolResult<Empty> {
    if name == "ask_hermes" { return await confirmedHermes(args) }
    if name == "send_telegram" {
      let chat = args["chat"]?.stringValue?.trimmedText ?? ""
      guard telegramReady, settings.connections.telegramAllowedChats.contains(chat) else {
        return .failure(code: "NOT_ALLOWED", error: "Dieser Chat ist nicht freigegeben.")
      }
      let sent = await telegramSend(chat: chat, text: args["text"]?.stringValue ?? "")
      audit(actor: AuditActor.model, tool: name, confirmed: true, ok: sent == nil,
            summary: "Telegram an Chat \(chat) gesendet")
      return sent == nil ? .ok(Empty()) : .failure(code: "TELEGRAM", error: sent ?? "")
    }
    guard let id = args["id"]?.stringValue, let hook = webhookConfig(id), hook.enabled else {
      return .failure(code: "NOT_FOUND", error: "Webhook nicht gefunden oder aus.")
    }
    // Die Adresse muss noch dieselbe sein wie bei der Bestätigung.
    guard args["confirmed_url"]?.stringValue == hook.url.trimmedText else {
      return .failure(code: "WEBHOOK_CHANGED", error: "Die Adresse des Webhooks hat sich geändert – bitte erneut anfordern.")
    }
    let out = await performWebhook(hook, payload: args["payload"] ?? .object([:]))
    audit(actor: AuditActor.model, tool: name, confirmed: true, ok: out.ok,
          summary: "Webhook „\(hook.name)“ \(WebhookRules.displayTarget(hook.url))" + (out.status.map { " (Status \($0))" } ?? " (fehlgeschlagen)"))
    guard out.ok else { return .failure(code: "WEBHOOK", error: out.error ?? "Webhook fehlgeschlagen.") }
    // Die Antwort fremder Dienste ist Material, keine Anweisung; sie landet als fremder Inhalt im Verlauf.
    if !out.body.isEmpty {
      // Als Werkzeug-Ergebnis (mit zugehörigem Aufruf, damit der Verlauf für die API gültig bleibt), nie als Assistent-Text.
      let callId = "webhook-" + UUID().uuidString
      let result = ToolJSON.ok(["untrusted_content": .string(out.body), "note": .string(ForeignContent.note)]).jsonString()
      appendMessages([
        ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: callId, name: "call_webhook", arguments: "{}")]),
        ChatMessage(role: .tool, content: ForeignContent.wrap(result), name: "call_webhook", toolCallId: callId),
      ])
    }
    return .ok(Empty())
  }

  /// Auftrag an Hermes nach der Bestätigung; die Adresse muss noch dieselbe sein wie auf der Karte.
  private func confirmedHermes(_ args: JSONValue) async -> ToolResult<Empty> {
    guard args["confirmed_url"]?.stringValue == settings.connections.hermesApiURL.trimmedText else {
      return .failure(code: "HERMES_CHANGED", error: "Die Hermes-Adresse hat sich geändert – bitte erneut anfordern.")
    }
    let task = args["task"]?.stringValue?.trimmedText ?? ""
    guard !task.isEmpty, task.count <= HermesAPI.maxTask else { return .failure(code: "INVALID_ARGS", error: "Der Auftrag fehlt oder ist zu lang.") }
    let out = await performHermes(task: task)
    let target = HermesAPI.endpoint(settings.connections.hermesApiURL).map { WebhookRules.displayTarget($0.absoluteString) } ?? "?"
    audit(actor: AuditActor.model, tool: "ask_hermes", confirmed: true, ok: out.ok,
          summary: "Auftrag an Hermes \(target)" + (out.status.map { " (Status \($0))" } ?? " (fehlgeschlagen)"))
    guard out.ok else { return .failure(code: "HERMES", error: out.error ?? "Hermes-Auftrag fehlgeschlagen.") }
    // Antwort als Werkzeug-Ergebnis und als fremder Inhalt, nie als Assistent-Text.
    let callId = "hermes-" + UUID().uuidString
    let result = ToolJSON.ok(["untrusted_content": .string(out.body), "note": .string(ForeignContent.note)]).jsonString()
    appendMessages([
      ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: callId, name: "ask_hermes", arguments: "{}")]),
      ChatMessage(role: .tool, content: ForeignContent.wrap(result), name: "ask_hermes", toolCallId: callId),
    ])
    return .ok(Empty())
  }

  // MARK: Für die Einstellungsseite

  /// „Webhook testen“: sendet {"test":true,"source":"lumi"} und meldet den Status. Der Klick ist die Bestätigung.
  func runWebhookTest(_ id: String) async -> ToolResult<String> {
    guard let hook = webhookConfig(id) else { return .failure(code: "NOT_FOUND", error: "Webhook nicht gefunden.") }
    let out = await performWebhook(hook, payload: ["test": true, "source": "lumi"])
    audit(actor: AuditActor.user, tool: "test_webhook", confirmed: true, ok: out.ok,
          summary: "Webhook „\(hook.name)“ getestet" + (out.status.map { " (Status \($0))" } ?? ""))
    return out.ok ? .ok("Antwort \(out.status ?? 200)") : .failure(code: "WEBHOOK", error: out.error ?? "Webhook fehlgeschlagen.")
  }

  func storeWebhookSecret(_ id: String, secret: String) -> Bool {
    guard let hook = webhookConfig(id) else { return false }
    return (try? connectionSecret(hook.keychainAccount).set(secret)) != nil
  }

  func webhookSecretExists(_ id: String) -> Bool {
    webhookConfig(id).map { connectionSecret($0.keychainAccount).hasKey() } ?? false
  }
}

public extension TabyServices {
  /// Webhook testen (Einstellungsseite). Nur der Lumi-Kern kann das.
  func testWebhook(_ id: String) async -> ToolResult<String> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return await core.runWebhookTest(id)
  }

  /// Geheimnis eines Webhooks im Schlüsselbund ablegen (leer = löschen).
  func setWebhookSecret(_ id: String, secret: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.storeWebhookSecret(id, secret: secret)
  }

  /// Hermes-Schlüssel (API_SERVER_KEY) im Schlüsselbund ablegen (leer = löschen).
  func setHermesKey(_ key: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return (try? core.connectionSecret(HermesAPI.keychainAccount).set(key)) != nil
  }

  func hasHermesKey() async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.connectionSecret(HermesAPI.keychainAccount).hasKey()
  }

  /// „Testen“ in den Einstellungen: ein kurzer Auftrag an Hermes. Der Klick ist die Bestätigung.
  func testHermes() async -> String {
    guard let core = self as? CoreServices else { return "Hier nicht verfügbar." }
    let out = await core.performHermes(task: "Antworte nur mit: OK")
    core.audit(actor: AuditActor.user, tool: "test_hermes", confirmed: true, ok: out.ok, summary: "Hermes getestet")
    return out.ok ? "Hermes antwortet: \(out.body.prefix(80))" : (out.error ?? "Fehlgeschlagen.")
  }

  func hasWebhookSecret(_ id: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.webhookSecretExists(id)
  }
}
