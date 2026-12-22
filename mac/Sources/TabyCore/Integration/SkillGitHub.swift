// GitHub-Abruf für Skills (Plan V, E9/T7/T8): nur auf Klick, nur https, genau zwei feste Hosts.
// Die Adresse des Nutzers wird streng zerlegt (Host exakt `github.com`, keine Zugangsdaten, kein Port, keine
// Anfrage, Muster `[A-Za-z0-9._-]`). Abgerufen wird nur von `api.github.com` (Ordnerlisten) und
// `raw.githubusercontent.com` (SKILL.md). Weiterleitungen nur auf dieselbe Liste. Gestreamt mit Abbruch am
// Byte-Limit, 15 s, ohne Cookies, Token oder Nutzerdaten.
import Foundation

enum SkillGitHub {
  static let apiHost = "api.github.com"
  static let rawHost = "raw.githubusercontent.com"
  static let allowedHosts: Set<String> = [apiHost, rawHost]
  static let maxSkillBytes = SkillLimits.maxSkillFileBytes
  static let maxListBytes = 256_000
  static let maxChoices = 30
  /// Gesamtzeit je Abruf (Sekunden); die Prüfungen setzen sie kurz.
  nonisolated(unsafe) static var overallTimeout: TimeInterval = 15

  struct Ref: Equatable {
    var owner: String
    var repo: String
    /// nil = Standardzweig (`HEAD`).
    var ref: String?
    /// Ordner im Repository ohne Anfang und Ende; leer = Wurzel.
    var dir: String
    /// Adresse zeigte direkt auf eine SKILL.md.
    var explicitFile: Bool
  }

  private static let part = "^[A-Za-z0-9._-]+$"
  private static func okPart(_ s: String) -> Bool {
    s != "." && s != ".." && s.range(of: part, options: .regularExpression) != nil
  }

  // MARK: Adresse

  /// „github.com/o/r“, „https://github.com/o/r/tree/<ref>/<ordner>“ und „…/blob/<ref>/<ordner>/SKILL.md“.
  static func parse(_ input: String) throws -> Ref {
    var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    func fail(_ msg: String) -> SkillImportError { SkillImportError("BAD_ADDRESS", msg) }
    guard !text.isEmpty else { throw fail("Gib die Adresse eines GitHub-Ordners ein, zum Beispiel github.com/anthropics/skills.") }
    if text.lowercased().hasPrefix("github.com/") { text = "https://" + text }
    guard text.lowercased().hasPrefix("https://") else {
      throw fail("Nur https-Adressen von github.com sind erlaubt.")
    }
    guard let c = URLComponents(string: text), c.scheme?.lowercased() == "https" else { throw fail("Die Adresse ist nicht lesbar.") }
    guard c.host?.lowercased() == "github.com", c.user == nil, c.password == nil, c.port == nil else {
      throw fail("Nur Adressen von github.com sind erlaubt (ohne Zugangsdaten und Port).")
    }
    guard c.query == nil else { throw fail("Die Adresse darf keine Parameter (?…) enthalten.") }
    // `percentEncodedPath`, damit „%2e%2e“ nicht als „..“ durchrutscht: Prozentzeichen sind im Muster nicht erlaubt.
    let parts = c.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard parts.count >= 2, parts.allSatisfy(okPart) else {
      throw fail("Die Adresse muss die Form github.com/besitzer/repository haben.")
    }
    let owner = parts[0]
    var repo = parts[1]
    if repo.hasSuffix(".git") { repo = String(repo.dropLast(4)) }
    guard !repo.isEmpty else { throw fail("Die Adresse muss die Form github.com/besitzer/repository haben.") }
    if parts.count == 2 { return Ref(owner: owner, repo: repo, ref: nil, dir: "", explicitFile: false) }
    guard parts.count >= 4, parts[2] == "tree" || parts[2] == "blob" else {
      throw fail("Erlaubt sind github.com/besitzer/repository, …/tree/<Zweig>/<Ordner> und …/blob/<Zweig>/<Ordner>/SKILL.md.")
    }
    var rest = Array(parts[4...])
    if parts[2] == "blob" {
      guard rest.last == "SKILL.md" else { throw fail("Die Adresse muss auf einen Ordner oder auf eine SKILL.md zeigen.") }
      rest.removeLast()
    }
    return Ref(owner: owner, repo: repo, ref: parts[3], dir: rest.joined(separator: "/"), explicitFile: parts[2] == "blob")
  }

  /// Kurzform für die Anzeige und das Protokoll: „github.com/anthropics/skills · pdf“.
  static func label(_ r: Ref) -> String {
    "github.com/\(r.owner)/\(r.repo)" + (r.dir.isEmpty ? "" : " · " + (r.dir.split(separator: "/").last.map(String.init) ?? r.dir))
  }

  private static func rawURL(_ r: Ref, dir: String) -> URL? {
    let path = [r.owner, r.repo, r.ref ?? "HEAD"] + dir.split(separator: "/").map(String.init) + ["SKILL.md"]
    return URL(string: "https://\(rawHost)/" + path.joined(separator: "/"))
  }

  private static func listURL(_ r: Ref, dir: String) -> URL? {
    let tail = dir.isEmpty ? "" : "/" + dir
    return URL(string: "https://\(apiHost)/repos/\(r.owner)/\(r.repo)/contents\(tail)?ref=\(r.ref ?? "HEAD")")
  }

  // MARK: Ablauf

  struct Fetched: Sendable {
    var skillMd: Data
    var folderName: String
    var skipped: [String]
    var label: String
  }

  static func fetch(_ r: Ref, session: URLSession) async throws -> Fetched {
    let label = label(r)
    func found(_ dir: String, _ md: Data) async -> Fetched {
      // Weitere Dateien im Ordner nur nennen (best effort, ein Abruf der Ordnerliste).
      var skipped: [String] = []
      if let url = listURL(r, dir: dir), let list = try? await get(url, max: maxListBytes, session: session),
         let items = JSONValue.parse(String(decoding: list, as: UTF8.self))?.arrayValue {
        skipped = items.compactMap { item -> String? in
          guard let n = item["name"]?.stringValue, n != "SKILL.md" else { return nil }
          return item["type"]?.stringValue == "dir" ? n + "/" : n
        }.sorted()
      } else {
        skipped = ["(weitere Dateien im Ordner wurden nicht abgefragt)"]
      }
      let folder = dir.split(separator: "/").last.map(String.init) ?? r.repo
      return Fetched(skillMd: md, folderName: folder, skipped: skipped, label: label)
    }
    guard let first = rawURL(r, dir: r.dir) else { throw SkillImportError("BAD_ADDRESS", "Die Adresse ist nicht lesbar.") }
    do {
      let md = try await get(first, max: maxSkillBytes, session: session)
      return await found(r.dir, md)
    } catch let e as SkillImportError where e.code == "NOT_FOUND" && !r.explicitFile {
      // Keine SKILL.md hier: Ordner darunter anbieten (Wurzel: „skills/“).
      let look = r.dir.isEmpty ? "skills" : r.dir
      guard let url = listURL(r, dir: look) else { throw e }
      let list: Data
      do { list = try await get(url, max: maxListBytes, session: session) } catch let inner as SkillImportError where inner.code == "NOT_FOUND" {
        throw SkillImportError("NOT_FOUND", "Dort liegt keine SKILL.md und kein Ordner „skills“. Nimm die Adresse eines Skill-Ordners (…/tree/<Zweig>/<Ordner>).")
      }
      let dirs = (JSONValue.parse(String(decoding: list, as: UTF8.self))?.arrayValue ?? [])
        .filter { $0["type"]?.stringValue == "dir" }.compactMap { $0["name"]?.stringValue }.filter(okPart).sorted()
      guard !dirs.isEmpty else {
        throw SkillImportError("NOT_FOUND", "Dort liegt keine SKILL.md. Nimm die Adresse eines Skill-Ordners (…/tree/<Zweig>/<Ordner>).")
      }
      let base = "https://github.com/\(r.owner)/\(r.repo)/tree/\(r.ref ?? "HEAD")/\(look)/"
      let shown = dirs.prefix(maxChoices).map { "• " + base + $0 }.joined(separator: "\n")
      throw SkillImportError("SKILL_CHOICE", "Hier liegen mehrere Ordner (nicht alle sind Skills). Gib die Adresse eines einzelnen Skills an:\n\(shown)\(dirs.count > maxChoices ? "\n… und \(dirs.count - maxChoices) weitere" : "")")
    }
  }

  // MARK: HTTP

  /// Hält Weiterleitungen auf die zwei festen Hosts (https, exakter Host, ohne Zugangsdaten und Port).
  final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var blockedFlag = false
    var blocked: Bool { lock.withLock { blockedFlag } }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
      guard let u = request.url, u.scheme == "https", let h = u.host?.lowercased(), SkillGitHub.allowedHosts.contains(h),
            u.user == nil, u.password == nil, u.port == nil else {
        lock.withLock { blockedFlag = true }
        return nil
      }
      return request
    }
  }

  static func get(_ url: URL, max: Int, session: URLSession) async throws -> Data {
    guard url.scheme == "https", let h = url.host?.lowercased(), allowedHosts.contains(h) else {
      throw SkillImportError("BAD_ADDRESS", "Diese Adresse ruft Lumi nicht ab.")
    }
    return try await withThrowingTaskGroup(of: Data.self) { group in
      group.addTask { try await download(url, max: max, session: session) }
      group.addTask {
        try await Task.sleep(nanoseconds: UInt64(overallTimeout * 1_000_000_000))
        throw SkillImportError("TIMEOUT", "GitHub antwortet nicht (Zeitüberschreitung). Versuche es später noch einmal.")
      }
      defer { group.cancelAll() }
      guard let data = try await group.next() else { throw SkillImportError("NETWORK", "Der Abruf ist fehlgeschlagen.") }
      return data
    }
  }

  private static func download(_ url: URL, max: Int, session: URLSession) async throws -> Data {
    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: overallTimeout)
    req.httpMethod = "GET"
    req.httpShouldHandleCookies = false
    req.setValue("Lumi-Skill-Import", forHTTPHeaderField: "User-Agent")
    req.setValue(url.host == apiHost ? "application/vnd.github+json" : "text/plain", forHTTPHeaderField: "Accept")
    let guardDelegate = RedirectGuard()
    do {
      let (bytes, response) = try await session.bytes(for: req, delegate: guardDelegate)
      guard let http = response as? HTTPURLResponse else { throw SkillImportError("NETWORK", "Der Abruf ist fehlgeschlagen.") }
      if guardDelegate.blocked || (300..<400).contains(http.statusCode) {
        throw SkillImportError("REDIRECT_BLOCKED", "GitHub leitet auf eine nicht erlaubte Adresse weiter. Der Abruf wurde abgebrochen.")
      }
      if http.statusCode != 200 {
        var body = Data()
        for try await b in bytes { body.append(b); if body.count >= 4_096 { break } }
        throw status(http.statusCode, body: body)
      }
      if http.expectedContentLength > Int64(max) {
        throw SkillImportError("TOO_LARGE", "Die Datei bei GitHub ist größer als erlaubt und wird nicht geladen.")
      }
      var data = Data()
      for try await b in bytes {
        data.append(b)
        if data.count > max {
          throw SkillImportError("TOO_LARGE", "Die Datei bei GitHub ist größer als erlaubt und wird nicht geladen.")
        }
      }
      return data
    } catch let e as SkillImportError {
      throw e
    } catch let e as URLError {
      switch e.code {
      case .timedOut: throw SkillImportError("TIMEOUT", "GitHub antwortet nicht (Zeitüberschreitung). Versuche es später noch einmal.")
      case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
        throw SkillImportError("NO_NETWORK", "Kein Netz: GitHub ist nicht erreichbar.")
      case .cancelled: throw CancellationError()
      default: throw SkillImportError("NETWORK", "Der Abruf bei GitHub ist fehlgeschlagen.")
      }
    }
  }

  static func status(_ code: Int, body: Data) -> SkillImportError {
    let text = String(decoding: body, as: UTF8.self).lowercased()
    switch code {
    case 404: return SkillImportError("NOT_FOUND", "Dort liegt keine SKILL.md (oder das Repository ist nicht öffentlich).")
    case 429, 403 where text.contains("rate limit"):
      return SkillImportError("RATE_LIMIT", "GitHub erlaubt ohne Anmeldung nur etwa 60 Abrufe pro Stunde, das Limit ist erreicht. Versuche es später noch einmal oder wähle den Skill als Ordner oder Datei.")
    case 403: return SkillImportError("FORBIDDEN", "GitHub verweigert den Zugriff (das Repository ist nicht öffentlich).")
    default: return SkillImportError("GITHUB_ERROR", "GitHub antwortet mit einem Fehler (\(code)). Versuche es später noch einmal.")
    }
  }
}
