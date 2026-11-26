// `web_fetch`: liest eine Webseite und gibt den Text gekürzt zurück.
//
// Sicherheit (die Adresse kommt vom Modell, also von außen):
// - nur http/https, keine Zugangsdaten in der URL;
// - nie an diesen Rechner oder ins eigene Netz (localhost, .local, 10.x, 172.16–31.x, 192.168.x, 169.254.x, IPv6-intern);
//   gilt auch für jede Weiterleitung;
// - höchstens 1,5 MB, nur Text/HTML/JSON (kein PDF, keine Bilder), Zeitlimit 15 s.
// Grenze: Ein Name, der erst per DNS auf eine interne Adresse zeigt, wird hier nicht erkannt.
import Foundation

public struct FetchOutcome: Equatable, Sendable {
  public var ok: Bool
  public var url: String
  public var title: String
  public var text: String
  public var truncated: Bool
  public var error: String?
}

public struct WebFetcher: @unchecked Sendable {
  public static let maxBytes = 1_500_000
  let session: URLSession
  let timeout: TimeInterval

  public init(session: URLSession = .shared, timeout: TimeInterval = 15) {
    self.session = session; self.timeout = timeout
  }

  // MARK: Adresse prüfen

  /// nil = erlaubt, sonst der Grund (deutsch).
  public static func rejection(for url: URL) -> String? {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
      return "Nur http- und https-Adressen sind erlaubt."
    }
    guard let host = url.host?.lowercased(), !host.isEmpty else { return "Die Adresse hat keinen Rechnernamen." }
    if url.user != nil || url.password != nil { return "Adressen mit Zugangsdaten sind nicht erlaubt." }
    if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host.hasSuffix(".internal")
      || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") || !host.contains(".") && !host.contains(":") {
      return "Interne Adressen werden nicht abgerufen."
    }
    if isPrivateAddress(host) { return "Interne Adressen werden nicht abgerufen." }
    return nil
  }

  static func isPrivateAddress(_ host: String) -> Bool {
    let h = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    if h.contains(":") {  // IPv6
      let l = h.lowercased()
      return l == "::1" || l == "::" || l.hasPrefix("fc") || l.hasPrefix("fd") || l.hasPrefix("fe8") || l.hasPrefix("fe9")
        || l.hasPrefix("fea") || l.hasPrefix("feb") || l.hasPrefix("::ffff:")
    }
    let parts = h.split(separator: ".").compactMap { Int($0) }
    guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else {
      // Zahlen-Schreibweisen wie 2130706433 oder 0x7f.1 fangen wir sicherheitshalber ab.
      return h.allSatisfy { $0.isNumber } || h.lowercased().hasPrefix("0x")
    }
    let (a, b) = (parts[0], parts[1])
    return a == 10 || a == 127 || a == 0 || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b))
      || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b))
  }

  // MARK: Abrufen

  public func fetch(_ urlString: String, maxChars: Int) async -> FetchOutcome {
    func fail(_ message: String) -> FetchOutcome {
      FetchOutcome(ok: false, url: urlString, title: "", text: "", truncated: false, error: message)
    }
    let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed), let reason = Optional(Self.rejection(for: url)) else {
      return fail("Die Adresse ist ungültig.")
    }
    if let reason { return fail(reason) }

    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("Mozilla/5.0 (compatible; Lumi-Recherche)", forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,text/plain,application/json;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
    request.setValue("de,en;q=0.8", forHTTPHeaderField: "Accept-Language")

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request, delegate: RedirectGuard())
    } catch is CancellationError {
      return fail("Abgebrochen.")
    } catch {
      return fail("Die Seite ließ sich nicht laden.")
    }
    guard let http = response as? HTTPURLResponse else { return fail("Unerwartete Antwort.") }
    if let finalURL = http.url, let reason = Self.rejection(for: finalURL) { return fail(reason) }
    guard (200..<300).contains(http.statusCode) else { return fail("Die Seite antwortet mit Fehler \(http.statusCode).") }
    let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
    guard type.isEmpty || type.contains("text/") || type.contains("json") || type.contains("xml") else {
      return fail("Dateityp nicht unterstützt (\(type.split(separator: ";").first.map(String.init) ?? type)).")
    }
    guard data.count <= Self.maxBytes else { return fail("Die Seite ist zu groß (über 1,5 MB).") }

    let raw = String(decoding: data, as: UTF8.self)
    let isHtml = type.contains("html") || raw.lowercased().contains("<html")
    let (title, body) = isHtml ? Self.htmlToText(raw) : ("", raw)
    var text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    var truncated = false
    if text.count > maxChars {
      text = String(text.prefix(maxChars)); truncated = true
    }
    return FetchOutcome(ok: true, url: http.url?.absoluteString ?? trimmed, title: title, text: text,
                        truncated: truncated, error: nil)
  }

  /// Prüft jede Weiterleitung noch einmal.
  private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
      if let url = request.url, WebFetcher.rejection(for: url) == nil { completionHandler(request) } else { completionHandler(nil) }
    }
  }

  // MARK: HTML → Text

  static func htmlToText(_ html: String) -> (title: String, text: String) {
    var s = html
    func strip(_ pattern: String) {
      s = s.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
    }
    var title = ""
    if let r = s.range(of: "<title[^>]*>(.*?)</title>", options: [.regularExpression, .caseInsensitive]) {
      title = decodeEntities(String(s[r]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    for tag in ["script", "style", "noscript", "svg", "nav", "header", "footer", "form", "iframe", "template"] {
      strip("<\(tag)\\b[^>]*>.*?</\(tag)>")
    }
    strip("<!--.*?-->")
    s = s.replacingOccurrences(of: "<(br|/p|/div|/li|/tr|/h[1-6]|/section|/article|/table)[^>]*>", with: "\n",
                               options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    s = decodeEntities(s)
    s = s.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression)
    s = s.replacingOccurrences(of: " ?\\n ?", with: "\n", options: .regularExpression)
    s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
    return (title, s)
  }

  static func decodeEntities(_ text: String) -> String {
    var s = text
    let named = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                 "&auml;": "ä", "&ouml;": "ö", "&uuml;": "ü", "&Auml;": "Ä", "&Ouml;": "Ö", "&Uuml;": "Ü", "&szlig;": "ß",
                 "&euro;": "€", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&laquo;": "«", "&raquo;": "»"]
    for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
    // Zahlen-Entitäten: &#228; und &#xE4;
    let rx = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]{1,6});")
    let ns = s as NSString
    var out = ""
    var last = 0
    for m in rx?.matches(in: s, range: NSRange(location: 0, length: ns.length)) ?? [] {
      out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
      let isHex = ns.substring(with: m.range(at: 1)) == "x"
      if let code = UInt32(ns.substring(with: m.range(at: 2)), radix: isHex ? 16 : 10), let u = Unicode.Scalar(code) {
        out += String(Character(u))
      }
      last = m.range.location + m.range.length
    }
    out += ns.substring(from: last)
    return out
  }
}
