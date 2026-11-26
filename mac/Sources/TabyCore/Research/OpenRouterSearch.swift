// `web_search` über OpenRouter: eine eigene kleine Modell-Anfrage mit eingeschaltetem Web-Plugin
// (`plugins: [{"id":"web"}]`). OpenRouter sucht (Exa bzw. die Suche des Modells), hängt die Treffer an die Anfrage
// und liefert sie als `url_citation`-Quellen zurück. Kosten laut Doku: 0,007 $ je Suche (bis 10 Treffer) plus Tokens.
// Läuft nur gegen openrouter.ai; bei anderen Anbietern gibt es eine verständliche Meldung statt Raten.
import Foundation

public struct WebHit: Equatable, Sendable {
  public var title: String
  public var url: String
  public var snippet: String
}

public struct WebSearchOutcome: Equatable, Sendable {
  public var hits: [WebHit]
  /// Kurzfassung des Suchmodells (Stichpunkte zu den Treffern).
  public var summary: String
  /// Kosten dieser Suche in Dollar; nil, wenn OpenRouter keine gemeldet hat.
  public var costUsd: Double?
}

public struct OpenRouterSearch: @unchecked Sendable {
  public static let host = "openrouter.ai"
  /// Wenn OpenRouter keine Kosten meldet: Preis der Suche laut Doku (Exa „auto“).
  public static let assumedFeeUsd = 0.007

  let baseUrl: String
  let apiKey: String?
  let model: String
  let maxResults: Int
  let session: URLSession
  let timeout: TimeInterval

  public init(baseUrl: String, apiKey: String?, model: String, maxResults: Int, session: URLSession = .shared,
              timeout: TimeInterval = 60) {
    self.baseUrl = baseUrl; self.apiKey = apiKey; self.model = model; self.maxResults = maxResults
    self.session = session; self.timeout = timeout
  }

  public static func isSupported(baseUrl: String) -> Bool {
    LlmConnection.host(of: baseUrl) == host
  }

  static let systemPrompt = """
    Du bist eine reine Suchhilfe. Nutze die Suchergebnisse und antworte NUR mit kurzen Stichpunkten: \
    pro Fund eine Zeile „Titel – Kernaussage in einem Satz“. Keine Einleitung, keine eigene Meinung, \
    keine Dinge, die nicht in den Ergebnissen stehen. Höchstens 8 Zeilen.
    """

  public func search(_ query: String) async throws -> WebSearchOutcome {
    guard Self.isSupported(baseUrl: baseUrl) else {
      throw LlmError(.unknown, "Die Websuche läuft über OpenRouter. Mit diesem Anbieter ist sie nicht eingerichtet.")
    }
    guard let url = endpointURL(baseUrl: baseUrl, path: "chat/completions") else {
      throw LlmError(.network, LlmMessages.invalidUrl)
    }
    if let key = apiKey, !key.isEmpty, !keyMayBeSent(to: url) { throw LlmError(.unknown, keyInsecureMessage) }

    let body: JSONValue = .object([
      "model": .string(model),
      "messages": .array([
        .object(["role": "system", "content": .string(Self.systemPrompt)]),
        .object(["role": "user", "content": .string(query)]),
      ]),
      "plugins": .array([.object(["id": "web", "max_results": .number(Double(maxResults))])]),
      "usage": .object(["include": .bool(true)]),
    ])
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("https://taby.app", forHTTPHeaderField: "HTTP-Referer")
    request.setValue("Lumi", forHTTPHeaderField: "X-Title")
    if let key = apiKey, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    request.httpBody = Data(body.jsonString().utf8)

    let data: Data
    let response: URLResponse
    do { (data, response) = try await session.data(for: request) } catch { throw mapTransportError(error) }
    guard let http = response as? HTTPURLResponse else { throw LlmError(.badResponse, LlmMessages.badResponse) }
    let text = String(decoding: data, as: UTF8.self)
    guard (200..<300).contains(http.statusCode) else { throw mapHttpError(status: http.statusCode, body: text) }
    guard let json = JSONValue.parse(text) else { throw LlmError(.badResponse, LlmMessages.badResponse) }
    return Self.parse(json)
  }

  static func parse(_ json: JSONValue) -> WebSearchOutcome {
    let message = json["choices"]?.arrayValue?.first?["message"]
    let summary = message?["content"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var hits: [WebHit] = []
    var seen = Set<String>()
    for a in message?["annotations"]?.arrayValue ?? [] {
      guard a["type"]?.stringValue == "url_citation", let c = a["url_citation"], let url = c["url"]?.stringValue,
            !url.isEmpty, seen.insert(url).inserted else { continue }
      let snippet = (c["content"]?.stringValue ?? "").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      hits.append(WebHit(title: c["title"]?.stringValue ?? url, url: url, snippet: String(snippet.prefix(400))))
    }
    return WebSearchOutcome(hits: hits, summary: summary, costUsd: json["usage"]?["cost"]?.numberValue)
  }
}
