// Lokaler Suchindex für den Obsidian-Vault (siehe docs/design-team/M-vault-suche-bauplan.md).
// Textabschnitte (nach Überschriften und Absätzen) liegen in der App-Datenbank, durchsucht per FTS5-Trigramm
// über gefaltetem Text (Kleinschreibung, ohne Umlaut-Striche, ß = s). Das findet Beugung („Zahnärzte“ ↔ „Zahnarzt“)
// und Wortteile („Termin“ in „Zahnarzttermin“) ohne Sprachmodell und ohne Netz. Es gibt keine Vektoren:
// NLEmbedding hat für Deutsch kein Modell auf dem Prüfgerät (siehe Bauplan).
// Indexiert werden nur die freigegebenen Ordner (`scope`), nie Symlinks, nie Verstecktes; der Index ist abgeleitet
// und wird bei Wurzel- oder Ordnerwechsel verworfen. Kein Dateiwächter: der Aufrufer stößt `sync` an.
import CryptoKit
import Foundation

public struct VaultHit: Equatable, Sendable {
  public let path: String
  public let title: String
  public let heading: String
  public let snippet: String
}

public final class VaultIndex: @unchecked Sendable {
  public static let maxChunksPerFile = 80
  static let chunkChars = 900
  static let batchFiles = 50
  /// So lange (ms) werden Dateien für einen Stapel gelesen und zerlegt (ohne Datenbank), und so lange (ms) darf eine
  /// Schreib-Transaktion höchstens offen bleiben. Beides schützt andere Schreiber der Datei vor langem Warten.
  static let prepareBudgetMs = 40.0
  static let writeBudgetMs = 25.0
  static let snippetChars = 240
  static let candidateRows = 60
  /// So lange gilt ein Abgleich als frisch (Sekunden, nach der injizierten Uhr).
  static let freshSeconds: TimeInterval = 30

  public struct Report: Equatable, Sendable {
    public var indexed = 0, removed = 0, unchanged = 0
    /// Der Ordner wurde vollständig gelesen (nur dann wird gelöscht).
    public var complete = false
    public var stopped = false
    public var busy = false
    /// Messung: Zahl der Schreib-Transaktionen und die längste (ms), also wie lange der Index die Datenbank höchstens am Stück hielt.
    public var transactions = 0
    public var longestTransactionMs = 0.0
  }

  let db: Database
  private let lock = NSLock()
  private let runLock = NSLock()
  private var lastSync: Date?
  private var lastKey = ""

  public init(db: Database) { self.db = db }

  // MARK: Ordner

  /// Die freigegebenen Ordner: Notizen-Ordner (leer = ganzer Vault, wie beim Modell-Zugriff) und Lumi-Ordner.
  public static func scope(notes: String, lumi: String) -> [String] {
    let n = notes.trimmingCharacters(in: .whitespacesAndNewlines), l = lumi.trimmingCharacters(in: .whitespacesAndNewlines)
    if n.isEmpty { return [""] }
    var out: [String] = []
    for f in [n, l] where !f.isEmpty && MarkdownVault.isSafeFolder(f) && !out.contains(f)
      && !out.contains(where: { f.hasPrefix($0 + "/") }) { out.append(f) }
    return out
  }

  static func allowed(_ rel: String, _ folders: [String]) -> Bool {
    folders.contains { $0.isEmpty || rel.hasPrefix($0 + "/") }
  }

  private static func key(_ root: String, _ folders: [String]) -> String {
    MarkdownVault.normalizedRoot(root) + "\n" + folders.sorted().joined(separator: "|")
  }

  public func isFresh(root: String, folders: [String], now: Date) -> Bool {
    lock.lock(); defer { lock.unlock() }
    guard let last = lastSync, lastKey == Self.key(root, folders) else { return false }
    return abs(now.timeIntervalSince(last)) < Self.freshSeconds
  }

  // MARK: Text

  private static let stopwords: Set<String> = [
    "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines", "und", "oder", "aber", "ist", "sind",
    "war", "waren", "bin", "bist", "wird", "werden", "wurde", "hat", "haben", "hatte", "nicht", "mit", "von", "zum", "zur", "fur",
    "auf", "aus", "bei", "wie", "was", "wer", "wann", "wen", "wem", "mein", "meine", "meinen", "meinem", "meiner", "dein", "deine",
    "ich", "du", "er", "sie", "es", "wir", "ihr", "mir", "mich", "dir", "dich", "uns", "auch", "noch", "schon", "mal", "nur", "kann",
    "soll", "muss", "hallo", "danke", "bitte", "ja", "nein", "ok", "dass", "wenn", "als", "nach", "vor", "uber", "unter", "ob", "da",
    "hier", "dort", "gibt", "gab", "habe", "hast", "doch", "kein", "keine", "heute", "morgen", "kannst", "willst", "will", "mach", "mache",
  ]

  /// Kleinschreibung, Akzente und Umlaut-Striche weg, ß = s. Zeichen für Zeichen, damit Ausschnitte ausgerichtet bleiben.
  static func foldChar(_ c: Character) -> Character {
    // Schneller Weg für ASCII (fast aller Text): nur Großbuchstaben ändern sich. Ein einzelnes Zeichen wie „\r\n“ bleibt, wie es ist.
    if let a = c.asciiValue { return a >= 0x41 && a <= 0x5A ? Character(UnicodeScalar(a + 32)) : c }
    return foldCharSlow(c)
  }

  /// Der allgemeine Weg (Umlaute, Akzente, ß); Bezugspunkt für die Gegenprobe in den Prüfungen.
  static func foldCharSlow(_ c: Character) -> Character {
    if c == "ß" { return "s" }
    let s = String(c).lowercased().decomposedStringWithCanonicalMapping
    let base = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }))
    return base.first ?? c
  }

  /// Gefaltet, dazu für jedes Zeichen die Stelle im Original (für Ausschnitte). „ss“ und „ß“ werden beide zu „s“.
  static func foldMapped(_ s: String) -> (chars: [Character], origin: [Int]) {
    var chars: [Character] = [], origin: [Int] = []
    var prevS = false
    for (i, c) in s.enumerated() {
      let f = foldChar(c)
      if f == "s", prevS, chars.last == "s" { prevS = false; continue }
      prevS = f == "s"
      chars.append(f); origin.append(i)
    }
    return (chars, origin)
  }

  static func fold(_ s: String) -> String { String(foldMapped(s).chars) }

  /// Suchwörter: gefaltet, ohne Füllwörter, leicht gestutzt (Beugungsendung weg), mindestens 3 Zeichen, höchstens 8.
  static func terms(_ query: String) -> [String] {
    var out: [String] = []
    for w in fold(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
      var t = String(w)
      if stopwords.contains(t) { continue }
      for suffix in ["ern", "en", "er", "es", "em", "e", "n", "s"] where t.hasSuffix(suffix) && t.count - suffix.count >= 4 {
        t.removeLast(suffix.count); break
      }
      if t.count >= 3, !out.contains(t) { out.append(t) }
    }
    return Array(out.prefix(8))
  }

  /// Zerlegt eine Notiz nach Überschriften und Absätzen in Abschnitte von etwa `chunkChars` Zeichen.
  static func chunks(_ raw: String, fallbackTitle: String) -> (title: String, chunks: [(heading: String, text: String)]) {
    var lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
       let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) { lines.removeSubrange(0...end) }
    var title = "", heading = "", buffer = ""
    var out: [(heading: String, text: String)] = []
    func flush() {
      let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
      buffer = ""
      guard !t.isEmpty else { return }
      var rest = Substring(t)
      while rest.count > chunkChars * 3 / 2 {
        let cut = rest.prefix(chunkChars).lastIndex(of: " ") ?? rest.index(rest.startIndex, offsetBy: chunkChars)
        out.append((heading, String(rest[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)))
        rest = rest[cut...]
      }
      out.append((heading, String(rest).trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    for line in lines {
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("#") {
        flush()
        heading = String(t.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
        if title.isEmpty, t.hasPrefix("# ") { title = heading }
      } else if t.isEmpty {
        if buffer.count >= chunkChars { flush() }
        else if !buffer.isEmpty { buffer += "\n" }
      } else {
        buffer += (buffer.isEmpty || buffer.hasSuffix("\n") ? "" : " ") + t
      }
    }
    flush()
    let finalTitle = title.isEmpty ? fallbackTitle : title
    if out.isEmpty { out = [(finalTitle, finalTitle)] }
    return (finalTitle, Array(out.prefix(maxChunksPerFile)))
  }

  // MARK: Abgleich

  @Sendable public static func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

  struct Candidate { let url: URL; let mtime: Int; let size: Int }

  /// Alle .md-Dateien der freigegebenen Ordner; `complete` nur, wenn nichts abgeschnitten wurde.
  private static func candidates(root: String, folders: [String]) -> (files: [String: Candidate], complete: Bool)? {
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true).resolvingSymlinksInPath()
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else { return nil }
    var files: [String: Candidate] = [:]
    var complete = true
    let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
    for folder in folders {
      var start = rootURL
      var blocked = false
      for part in folder.split(separator: "/") {
        start = start.appendingPathComponent(String(part), isDirectory: true)
        let type = (try? FileManager.default.attributesOfItem(atPath: start.path))?[.type] as? FileAttributeType
        if type == .typeSymbolicLink { blocked = true; break }
      }
      var d: ObjCBool = false
      guard !blocked, FileManager.default.fileExists(atPath: start.path, isDirectory: &d), d.boolValue else { continue }
      guard let en = FileManager.default.enumerator(at: start, includingPropertiesForKeys: keys,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { complete = false; continue }
      for case let url as URL in en {
        if files.count >= MarkdownVault.maxFiles { complete = false; break }
        guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true, v.isRegularFile == true,
              url.pathExtension.lowercased() == "md", url.path.hasPrefix(rootURL.path + "/") else { continue }
        let rel = String(url.path.dropFirst(rootURL.path.count + 1))
        files[rel] = Candidate(url: url, mtime: Int((v.contentModificationDate ?? .distantPast).timeIntervalSince1970 * 1000),
                               size: v.fileSize ?? 0)
      }
    }
    return (files, complete)
  }

  private func meta(_ key: String) -> String? {
    (try? db.query("SELECT value FROM vault_meta WHERE key = ?", [.text(key)]))?.first?.string("value")
  }

  private func setMeta(_ key: String, _ value: String) throws {
    try db.run("INSERT INTO vault_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(key), .text(value)])
  }

  /// Verwirft den ganzen Index (Vault getrennt, Ordner gewechselt).
  public func clear() {
    lock.lock(); lastSync = nil; lastKey = ""; lock.unlock()
    try? db.transaction {
      try db.execute("DELETE FROM vault_fts; DELETE FROM vault_chunks; DELETE FROM vault_files; DELETE FROM vault_meta;")
    }
  }

  private func removeFile(_ path: String) throws {
    try db.run("DELETE FROM vault_fts WHERE rowid IN (SELECT id FROM vault_chunks WHERE path = ?)", [.text(path)])
    try db.run("DELETE FROM vault_chunks WHERE path = ?", [.text(path)])
    try db.run("DELETE FROM vault_files WHERE path = ?", [.text(path)])
  }

  /// Eine Datei, fertig zum Schreiben: Abschnitte samt gefaltetem Text, damit die Transaktion nur noch einfügt.
  private struct Prepared {
    enum Kind { case remove, touch, store(hash: String, parts: Parts) }
    let path: String
    let candidate: Candidate
    let kind: Kind
  }

  struct Parts {
    let title: String
    let chunks: [(heading: String, text: String, folded: String)]
  }

  /// Zerlegt eine Notiz und faltet jeden Abschnitt (die teure Arbeit, bewusst außerhalb der Transaktion).
  static func split(_ path: String, _ text: String) -> Parts {
    let fallback = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    let parts = chunks(text, fallbackTitle: fallback)
    return Parts(title: parts.title, chunks: parts.chunks.map {
      ($0.heading, $0.text, fold([fallback, parts.title, $0.heading, $0.text].joined(separator: " ")))
    })
  }

  private func store(_ path: String, _ c: Candidate, hash: String, parts: Parts) throws {
    try removeFile(path)
    for chunk in parts.chunks {
      let rows = try db.query("INSERT INTO vault_chunks (path, title, heading, text) VALUES (?, ?, ?, ?) RETURNING id",
                              [.text(path), .text(parts.title), .text(chunk.heading), .text(chunk.text)])
      guard let id = rows.first?.int("id") else { continue }
      try db.run("INSERT INTO vault_fts (rowid, folded) VALUES (?, ?)", [.int(id), .text(chunk.folded)])
    }
    try db.run("INSERT INTO vault_files (path, mtime, size, hash) VALUES (?, ?, ?, ?)",
               [.text(path), .of(c.mtime), .of(c.size), .text(hash)])
  }

  private static func read(_ url: URL) -> Data? {
    guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? h.close() }
    return try? h.read(upToCount: MarkdownVault.maxFileBytes)
  }

  /// Gleicht den Index mit den freigegebenen Ordnern ab: neue und geänderte Dateien lesen (Änderungszeit, dann Hash),
  /// verschwundene entfernen. Gelöscht wird nur nach einem vollständigen Durchlauf. `isStopped` (Notaus) wird je Datei
  /// geprüft. Blockierend: nicht auf dem Hauptakteur aufrufen. Läuft schon ein Abgleich, wartet der Aufruf (`wait: false`: kehrt sofort mit `busy` zurück).
  @discardableResult
  public func sync(root: String, folders: [String], now: Date, wait: Bool = true, isStopped: () -> Bool = { false },
                   nowMs: () -> Double = VaultIndex.nowMs) -> Report {
    // Ein Abgleich zur Zeit: wer nicht warten will, bekommt `busy`; wer wartet, macht danach einen frischen Durchlauf.
    if wait { runLock.lock() } else if !runLock.try() { var busy = Report(); busy.busy = true; return busy }
    defer { runLock.unlock() }
    return syncOnce(root: root, folders: folders, now: now, isStopped: isStopped, nowMs: nowMs)
  }

  private func syncOnce(root: String, folders: [String], now: Date, isStopped: () -> Bool, nowMs: () -> Double) -> Report {
    var report = Report()
    if root.isEmpty || folders.isEmpty { clear(); report.complete = true; return report }
    let key = Self.key(root, folders)
    if meta("key") != key {
      clear()
      try? setMeta("key", key)
    }
    guard let found = Self.candidates(root: root, folders: folders) else { return report }  // Laufwerk fehlt: nichts löschen
    let known = Dictionary(uniqueKeysWithValues: ((try? db.query("SELECT path, mtime, size, hash FROM vault_files")) ?? []).map {
      ($0.text("path"), (mtime: Int($0.int("mtime") ?? 0), size: Int($0.int("size") ?? 0), hash: $0.text("hash")))
    })
    let todo = found.files.keys.sorted().filter { p in
      guard let k = known[p], let c = found.files[p] else { return true }
      return k.mtime != c.mtime || k.size != c.size
    }
    report.unchanged = found.files.count - todo.count
    var next = 0
    while next < todo.count {
      if isStopped() { report.stopped = true; return report }
      // 1. Vorbereiten ohne Datenbank: lesen, hashen, zerlegen, falten, bis das Zeitbudget oder die Stapelgröße erreicht ist.
      var batch: [Prepared] = []
      let prepStart = nowMs()
      while next < todo.count, batch.count < Self.batchFiles, batch.isEmpty || nowMs() - prepStart < Self.prepareBudgetMs {
        let path = todo[next]
        next += 1
        guard let c = found.files[path] else { continue }
        // Zweite Sperre gegen Ausbruch: aufgelöster Pfad muss in der Wurzel liegen und eine echte Datei sein.
        guard MarkdownVault.resolve(root: root, path: path) != nil, let data = Self.read(c.url) else {
          batch.append(Prepared(path: path, candidate: c, kind: .remove)); continue
        }
        let hash = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        if known[path]?.hash == hash {
          batch.append(Prepared(path: path, candidate: c, kind: .touch))
        } else {
          batch.append(Prepared(path: path, candidate: c, kind: .store(hash: hash, parts: Self.split(path, String(decoding: data, as: UTF8.self)))))
        }
      }
      // 2. Schreiben in kurzen Transaktionen: nach `writeBudgetMs` wird abgeschlossen und neu angefangen.
      var written = 0
      while written < batch.count {
        do {
          let began = nowMs()
          defer { report.transactions += 1; report.longestTransactionMs = max(report.longestTransactionMs, nowMs() - began) }
          try db.transaction {
            repeat {
              let p = batch[written]
              written += 1
              switch p.kind {
              case .remove: try removeFile(p.path)
              case .touch:
                try db.run("UPDATE vault_files SET mtime = ?, size = ? WHERE path = ?", [.of(p.candidate.mtime), .of(p.candidate.size), .text(p.path)])
              case .store(let hash, let parts):
                try store(p.path, p.candidate, hash: hash, parts: parts)
                report.indexed += 1
              }
            } while written < batch.count && nowMs() - began < Self.writeBudgetMs
          }
        } catch {
          TabyLog.error(.core, "vault-index: Stapel fehlgeschlagen (\(TabyLog.code(error)))")
          return report
        }
      }
    }
    report.complete = found.complete
    if found.complete, !isStopped(), !(found.files.isEmpty && !known.isEmpty) {
      for gone in known.keys where found.files[gone] == nil {
        if (try? db.transaction { try removeFile(gone) }) != nil { report.removed += 1 }
      }
    }
    lock.lock(); lastSync = now; lastKey = key; lock.unlock()
    return report
  }

  // MARK: Suche

  /// Beste Abschnitte je Notiz, bester zuerst. `automatic`: strengere Relevanzschwelle (mehrere Suchwörter müssen
  /// zusammen vorkommen), damit eine Begrüßung keine Zufallsnotizen holt. Liest nur, was `sync` für genau diese
  /// Wurzel und Ordner angelegt hat; Treffer außerhalb der Ordner oder ohne Datei fallen weg.
  public func search(query: String, limit: Int, root: String, folders: [String], automatic: Bool = false) -> [VaultHit] {
    let terms = Self.terms(query)
    guard !terms.isEmpty, limit > 0, !root.isEmpty, meta("key") == Self.key(root, folders) else { return [] }
    let match = terms.map { "\"" + $0.replacingOccurrences(of: "\"", with: "") + "\"" }.joined(separator: " OR ")
    guard let rows = try? db.query("""
      SELECT c.path, c.title, c.heading, c.text, vault_fts.folded AS folded FROM vault_fts JOIN vault_chunks c ON c.id = vault_fts.rowid
      WHERE vault_fts MATCH ? ORDER BY vault_fts.rank LIMIT ?
      """, [.text(match), .of(Self.candidateRows)]) else { return [] }
    let need = terms.count == 1 || !automatic ? 1 : min(3, max(2, (terms.count + 1) / 2))
    let rootURL = URL(fileURLWithPath: MarkdownVault.normalizedRoot(root), isDirectory: true)
    var scored: [(score: Int, order: Int, row: SQLRow)] = []
    for (order, r) in rows.enumerated() {
      let path = r.text("path")
      guard Self.allowed(path, folders) else { continue }
      // `folded` ist im Index schon gefaltet (Dateiname, Titel, Überschrift und Text); Verzeichnisnamen stehen nur im Pfad.
      let body = r.text("folded"), head = Self.fold(r.text("title") + " " + r.text("heading") + " " + path)
      let inBody = terms.filter { body.contains($0) || head.contains($0) }.count
      guard inBody >= need else { continue }
      scored.append((inBody * 10 + terms.filter { head.contains($0) }.count * 3, order, r))
    }
    scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
    var seen = Set<String>(), out: [VaultHit] = []
    for s in scored where seen.insert(s.row.text("path")).inserted {
      let path = s.row.text("path")
      guard FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(path).path) else { continue }
      // Der Ausschnitt entsteht nur für die gelieferten Treffer, nicht für alle Kandidaten.
      out.append(VaultHit(path: path, title: s.row.text("title"), heading: s.row.text("heading"),
                          snippet: Self.snippet(s.row.text("text"), terms: terms)))
      if out.count >= limit { break }
    }
    return out
  }

  /// Etwa `snippetChars` Zeichen um das erste Suchwort, Zeilenumbrüche als Leerzeichen.
  static func snippet(_ text: String, terms: [String]) -> String {
    let chars = Array(text), (folded, origin) = foldMapped(text)
    var at = 0
    for t in terms {
      let needle = Array(t)
      if let i = (0..<max(0, folded.count - needle.count + 1)).first(where: { folded[$0..<$0 + needle.count].elementsEqual(needle) }) {
        at = origin[i]; break
      }
    }
    let lo = max(0, at - snippetChars / 4), hi = min(chars.count, lo + snippetChars)
    var s = String(chars[lo..<hi]).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    if lo > 0 { s = "…" + s }
    if hi < chars.count { s += "…" }
    return s
  }
}
