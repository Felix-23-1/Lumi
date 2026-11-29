// Ausgehende Webhooks (n8n, Zapier, Make) und die gemeinsamen Verbindungs-Werkzeuge.
// `call_webhook` und `send_telegram` laufen NIE ohne Bestätigung in der Insel.
import Foundation

enum ConnectionTools {
  static let names: Set<String> = ["call_webhook", "send_telegram"]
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
    guard telegramReady else { return fail("NOT_ALLOWED", "Telegram ist aus oder ohne Token.") }
    let chat = args["chat"]?.stringValue?.trimmedText ?? ""
    let text = args["text"]?.stringValue?.trimmedText ?? ""
    guard settings.connections.telegramAllowedChats.contains(chat) else { return fail("NOT_ALLOWED", "Dieser Chat ist nicht freigegeben.") }
    guard !text.isEmpty else { return fail("INVALID_ARGS", "Der Text fehlt.") }
    return ("Telegram an Chat \(chat): „\(text.prefix(300))“", nil)
  }

  /// Nach der Bestätigung durch den Nutzer in der Insel.
  func confirmedConnectionTool(_ name: String, _ args: JSONValue) async -> ToolResult<Empty> {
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

  func hasWebhookSecret(_ id: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.webhookSecretExists(id)
  }
}
