// `web_fetch`: liest eine Webseite und gibt den Text gekürzt zurück.
//
// Sicherheit (die Adresse kommt vom Modell, also von außen):
// - nur http/https, keine Zugangsdaten in der URL;
// - nie an diesen Rechner oder ins eigene Netz (localhost, .local, 10.x, 172.16–31.x, 192.168.x, 169.254.x, IPv6-intern);
//   gilt auch für jede Weiterleitung;
// - höchstens 1,5 MB, nur Text/HTML/JSON (kein PDF, keine Bilder), Gesamtzeitlimit 20 s, gestreamt (Abbruch bei Überschreiten).
// Hostnamen werden vor dem Abruf aufgelöst; zeigt irgendeine Adresse nach innen, wird abgewiesen.
// Grenze: DNS-Rebinding zwischen Prüfung und Abruf ist nicht abgedeckt.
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
  let totalTimeout: TimeInterval

  public init(session: URLSession = .shared, timeout: TimeInterval = 15, totalTimeout: TimeInterval = 20) {
    self.session = session; self.timeout = timeout; self.totalTimeout = totalTimeout
  }

  // MARK: Adresse prüfen

  /// nil = erlaubt, sonst der Grund (deutsch). Rein syntaktisch, ohne Netz (Hostnamen löst `fullRejection` auf).
  public static func rejection(for url: URL) -> String? {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
      return "Nur http- und https-Adressen sind erlaubt."
    }
    guard let host = normalizedHost(url), !host.isEmpty else { return "Die Adresse hat keinen Rechnernamen." }
    if url.user != nil || url.password != nil { return "Adressen mit Zugangsdaten sind nicht erlaubt." }
    if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host.hasSuffix(".internal")
      || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") || !host.contains(".") && !host.contains(":") {
      return "Interne Adressen werden nicht abgerufen."
    }
    if isPrivateAddress(host) { return "Interne Adressen werden nicht abgerufen." }
    return nil
  }

  /// Wie `rejection`, löst aber zusätzlich Hostnamen auf und weist ab, wenn IRGENDEINE Adresse intern ist
  /// (fängt nip.io, localtest.me u. Ä.). Blockiert kurz; nicht auf dem Hauptthread aufrufen.
  // shortcut: DNS-Rebinding zwischen Prüfung und Abruf nicht abgedeckt, upgraden wenn web_fetch mehr als öffentliche Seiten lesen soll
  static func fullRejection(for url: URL) -> String? {
    if let r = rejection(for: url) { return r }
    guard let host = normalizedHost(url), parseIP(host) == nil else { return nil }
    var hints = addrinfo()
    hints.ai_family = AF_UNSPEC
    hints.ai_socktype = SOCK_STREAM
    var res: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return nil }  // nicht auflösbar: der Abruf scheitert selbst
    defer { freeaddrinfo(first) }
    var p: UnsafeMutablePointer<addrinfo>? = first
    while let ai = p {
      defer { p = ai.pointee.ai_next }
      guard let sa = ai.pointee.ai_addr else { continue }
      if ai.pointee.ai_family == AF_INET {
        let v = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
        if isInternalV4(v) { return "Interne Adressen werden nicht abgerufen." }
      } else if ai.pointee.ai_family == AF_INET6 {
        let bytes = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
          withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
        }
        if isInternalV6(bytes) { return "Interne Adressen werden nicht abgerufen." }
      }
    }
    return nil
  }

  static func normalizedHost(_ url: URL) -> String? {
    guard var h = url.host?.lowercased() else { return nil }
    h = h.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    while h.hasSuffix(".") { h.removeLast() }
    return h
  }

  private enum ParsedIP { case v4(UInt32), v6([UInt8]) }

  /// IP-Literal in jeder Schreibweise, die `inet_aton` kennt (127.1, 0177.0.0.1, 0x7f.1, Dezimalzahl) bzw. IPv6.
  private static func parseIP(_ host: String) -> ParsedIP? {
    if host.contains(":") {
      var a6 = in6_addr()
      guard inet_pton(AF_INET6, host, &a6) == 1 else { return .v6([UInt8](repeating: 0, count: 16)) }  // unlesbar = wie intern behandeln
      return .v6(withUnsafeBytes(of: a6) { Array($0) })
    }
    var a4 = in_addr()
    guard inet_aton(host, &a4) != 0 else { return nil }
    return .v4(UInt32(bigEndian: a4.s_addr))
  }

  static func isPrivateAddress(_ host: String) -> Bool {
    let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    switch parseIP(h) {
    case .v4(let v)?: return isInternalV4(v)
    case .v6(let b)?: return isInternalV6(b)
    case nil: return false
    }
  }

  static func isInternalV4(_ v: UInt32) -> Bool {
    let a = Int(v >> 24), b = Int((v >> 16) & 255)
    return a == 0 || a == 10 || a == 127 || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b))
      || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b)) || a >= 224  // Multicast, Broadcast, reserviert
  }

  static func isInternalV6(_ b: [UInt8]) -> Bool {
    guard b.count == 16 else { return true }
    func v4(_ i: Int) -> UInt32 { b[i...(i + 3)].reduce(0) { $0 << 8 | UInt32($1) } }
    let zeros10 = b[0..<10].allSatisfy { $0 == 0 }
    if zeros10 && b[10] == 0xff && b[11] == 0xff { return isInternalV4(v4(12)) }  // IPv4-mapped
    if zeros10 && b[10] == 0 && b[11] == 0 { return isInternalV4(v4(12)) }  // ::, ::1, ::a.b.c.d
    if b[0] == 0, b[1] == 0x64, b[2] == 0xff, b[3] == 0x9b, b[4..<12].allSatisfy({ $0 == 0 }) { return isInternalV4(v4(12)) }  // NAT64
    if b[0] == 0x20, b[1] == 0x02 { return isInternalV4(v4(2)) }  // 6to4
    return b[0] & 0xfe == 0xfc || (b[0] == 0xfe && b[1] & 0xc0 == 0x80) || b[0] == 0xff  // fc00::/7, fe80::/10, Multicast
  }

  // MARK: Abrufen

  private struct FetchFail: Error { let message: String }

  public func fetch(_ urlString: String, maxChars: Int) async -> FetchOutcome {
    func fail(_ message: String) -> FetchOutcome {
      FetchOutcome(ok: false, url: urlString, title: "", text: "", truncated: false, error: message)
    }
    let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed) else { return fail("Die Adresse ist ungültig.") }
    if let reason = await Task.detached(operation: { Self.fullRejection(for: url) }).value { return fail(reason) }

    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("Mozilla/5.0 (compatible; Lumi-Recherche)", forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,text/plain,application/json;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
    request.setValue("de,en;q=0.8", forHTTPHeaderField: "Accept-Language")

    let http: HTTPURLResponse
    let data: Data
    // Hartes Gesamtzeitlimit: ein zweiter Task bricht den Abruf nach `totalTimeout` ab.
    let work = Task { try await self.download(request) }
    let timer = Task { try await Task.sleep(nanoseconds: UInt64(self.totalTimeout * 1_000_000_000)); work.cancel() }
    defer { timer.cancel() }
    do {
      (http, data) = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    } catch let e as FetchFail {
      return fail(e.message)
    } catch is CancellationError {
      return fail("Abgebrochen.")
    } catch {
      return fail(Task.isCancelled || work.isCancelled ? "Die Seite antwortet zu langsam." : "Die Seite ließ sich nicht laden.")
    }
    let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()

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

  /// Streamt die Antwort: Status und Typ werden vor dem Lesen geprüft, beim Überschreiten von `maxBytes` wird abgebrochen.
  private func download(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
    let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard())
    guard let http = response as? HTTPURLResponse else { throw FetchFail(message: "Unerwartete Antwort.") }
    if let finalURL = http.url, let reason = Self.rejection(for: finalURL) { throw FetchFail(message: reason) }
    guard (200..<300).contains(http.statusCode) else {
      throw FetchFail(message: "Die Seite antwortet mit Fehler \(http.statusCode).")
    }
    let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
    guard type.isEmpty || type.contains("text/") || type.contains("json") || type.contains("xml") else {
      throw FetchFail(message: "Dateityp nicht unterstützt (\(type.split(separator: ";").first.map(String.init) ?? type)).")
    }
    let tooBig = FetchFail(message: "Die Seite ist zu groß (über 1,5 MB).")
    if http.expectedContentLength > Int64(Self.maxBytes) { throw tooBig }
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      if data.count > Self.maxBytes { throw tooBig }
    }
    return (http, data)
  }

  /// Prüft jede Weiterleitung noch einmal (auch per Namensauflösung).
  private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
      if let url = request.url, WebFetcher.fullRejection(for: url) == nil { completionHandler(request) } else { completionHandler(nil) }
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
