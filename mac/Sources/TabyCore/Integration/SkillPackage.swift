// SKILL.md lesen (Plan V): reiner Parser, kein Dateizugriff, kein Netz, nichts wird ausgeführt.
// Format (geprüft 22.12.): agentskills.io/specification und code.claude.com/docs/en/skills –
// `name` ≤ 64 (a–z, 0–9, „-“), `description` ≤ 1024, YAML-Kopfzeile zwischen `---`; in Claude Code ist die
// Kopfzeile optional (Name = Ordnername, Beschreibung = erste Zeile), `allowed-tools` ein Text mit Leerzeichen.
// Die Kopfzeile ist nur eine kleine YAML-Teilmenge (Schlüssel: Text, Anführungszeichen, `>`/`|`-Blöcke, Listen);
// Typ-Tags, Anker und Verweise werden nie aufgelöst, sie bleiben Text.
import Foundation

struct SkillImportError: Error, Equatable, Sendable {
  let code: String
  let message: String
  init(_ code: String, _ message: String) { self.code = code; self.message = message }
}

enum SkillLimits {
  static let maxSkillFileBytes = 200_000
  static let maxBodyChars = 20_000
  static let maxDescriptionChars = 1_024
  static let maxNameChars = 80
  static let maxCommandChars = 30
  static let reservedCommands: Set<String> = ["hermes", "lumi", "recherche", "team"]
}

struct SkillPackage: Equatable {
  /// Anzeigename (höchstens 80 Zeichen).
  var name: String
  /// Befehl-Vorschlag: nur a–z, 0–9, „-“, 2 bis 30 Zeichen.
  var command: String
  var description: String
  /// Text nach der Kopfzeile, ohne unsichtbare Zeichen.
  var body: String
  /// Schlüssel der Kopfzeile, die Lumi nie als Recht oder Einstellung liest (z. B. „allowed-tools (Bash, Read)“).
  var ignored: [String]
  /// Auffälliges (unsichtbare Zeichen, Befehle im Text, Umgehungs-Formulierungen).
  var suspicious: [String]
  /// `disable-model-invocation: true` in der Datei.
  var modelInvocationDisabled: Bool
}

enum SkillParser {
  // MARK: Einstieg

  static func parse(_ data: Data, fallbackName: String) throws -> SkillPackage {
    guard data.count <= SkillLimits.maxSkillFileBytes else {
      throw SkillImportError("TOO_LARGE", "Die SKILL.md ist größer als 200 KB und wird abgelehnt.")
    }
    guard !data.contains(0) else {
      throw SkillImportError("INVALID_SKILL", "Die SKILL.md ist keine Textdatei.")
    }
    guard var text = String(data: data, encoding: .utf8) else {
      throw SkillImportError("INVALID_SKILL", "Die SKILL.md ist kein gültiger UTF-8-Text.")
    }
    if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
    text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    let (clean, hidden) = stripInvisible(text)
    var suspicious = hidden
    var ignored: [String] = []

    var lines = clean.components(separatedBy: "\n")
    var fields: [(key: String, value: YValue)] = []
    if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" {
      guard let end = lines.dropFirst().firstIndex(where: {
        let t = $0.trimmingCharacters(in: .whitespaces)
        return t == "---" || t == "..."
      }) else {
        throw SkillImportError("INVALID_SKILL", "Die Kopfzeile der SKILL.md ist nicht abgeschlossen (am Ende fehlt „---“).")
      }
      fields = try parseFields(Array(lines[1..<end]))
      lines = Array(lines[(end + 1)...])
    }
    let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty else {
      throw SkillImportError("INVALID_SKILL", "Die SKILL.md hat keinen Text nach der Kopfzeile.")
    }
    guard body.count <= SkillLimits.maxBodyChars else {
      throw SkillImportError("TOO_LARGE", "Der Text der SKILL.md hat mehr als 20.000 Zeichen und wird abgelehnt.")
    }

    var name = "", description = "", when = "", disabled = false
    for (key, value) in fields {
      switch key {
      case "name": name = value.text
      case "description": description = value.text
      case "when_to_use": when = value.text
      case "disable-model-invocation": disabled = isTrue(value.text)
      case "user-invocable":
        if !isTrue(value.text) { ignored.append("user-invocable: false (der Skill erscheint trotzdem im „/“-Menü)") }
      case "license": break
      case "allowed-tools":
        let tools = value.items.isEmpty ? toolTokens(value.text) : value.items
        ignored.append(tools.isEmpty ? key : "\(key) (\(tools.prefix(6).joined(separator: ", "))\(tools.count > 6 ? " …" : ""))")
      default: ignored.append(key)
      }
    }

    name = oneLine(name)
    if name.isEmpty { name = oneLine(fallbackName) }
    if name.isEmpty { name = "skill" }
    if !isSpecName(name) {
      ignored.append("name: weicht von der Vorgabe ab (a–z, 0–9, „-“, höchstens 64 Zeichen); der Befehl wurde bereinigt")
    }
    let shownName = String(name.prefix(SkillLimits.maxNameChars))

    var desc = oneLine([description, when].filter { !$0.isEmpty }.joined(separator: " "))
    if desc.isEmpty { desc = firstLine(of: body) }
    if desc.isEmpty { desc = shownName }
    if desc.count > SkillLimits.maxDescriptionChars {
      desc = String(desc.prefix(SkillLimits.maxDescriptionChars))
      ignored.append("description: auf 1.024 Zeichen gekürzt")
    }

    suspicious += suspiciousPatterns(body + "\n" + desc)
    if needsScripts(body) { ignored.append("braucht Skripte – hier nur als Text") }
    return SkillPackage(name: shownName, command: commandFrom(name, fallback: fallbackName), description: desc,
                        body: body, ignored: ignored, suspicious: suspicious, modelInvocationDisabled: disabled)
  }

  // MARK: Namen

  static func isSpecName(_ s: String) -> Bool {
    s.count <= 64 && s.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil
  }

  /// Befehl: Kleinbuchstaben, Ziffern, „-“; sonst „-“; 2 bis 30 Zeichen.
  static func commandFrom(_ name: String, fallback: String) -> String {
    func clean(_ s: String) -> String {
      let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
      var out = ""
      for u in folded.unicodeScalars {
        let ok = (u >= "a" && u <= "z") || (u >= "0" && u <= "9")
        out += ok ? String(u) : "-"
      }
      while out.contains("--") { out = out.replacingOccurrences(of: "--", with: "-") }
      out = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
      return String(out.prefix(SkillLimits.maxCommandChars)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
    for candidate in [clean(name), clean(fallback)] where candidate.count >= 2 { return candidate }
    return "skill"
  }

  // MARK: Unsichtbares und Auffälliges

  /// Entfernt Steuer-, Format- (Zero-Width, Bidi, Tag-Zeichen) und Privatzeichen; meldet sie als „U+200B ×3“.
  static func stripInvisible(_ text: String) -> (String, [String]) {
    var counts: [UInt32: Int] = [:]
    var out = String.UnicodeScalarView()
    for u in text.unicodeScalars {
      if u == "\n" || u == "\t" { out.append(u); continue }
      switch u.properties.generalCategory {
      case .control, .format, .privateUse, .surrogate:
        counts[u.value, default: 0] += 1
      default: out.append(u)
      }
    }
    let report = counts.sorted { $0.key < $1.key }.prefix(8).map {
      "unsichtbares Zeichen U+\(String(format: "%04X", $0.key)) ×\($0.value) entfernt"
    }
    return (String(out), report)
  }

  static func suspiciousPatterns(_ text: String) -> [String] {
    var out: [String] = []
    func has(_ pattern: String) -> Bool {
      text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    if has("!`[^`\\n]+`") { out.append("enthält Befehle in !`…` (Lumi führt sie nie aus)") }
    if has("\\$\\{[A-Za-z_]+\\}") { out.append("enthält Platzhalter wie ${…} (bleiben Text)") }
    let urlRe = try? NSRegularExpression(pattern: "https?://[^\\s)>\\]\"']+")
    let ns = text as NSString
    let urls = (urlRe?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []).map { ns.substring(with: $0.range) }
    if !urls.isEmpty {
      out.append("enthält \(urls.count) Internet-Adresse\(urls.count == 1 ? "" : "n"): \(urls.prefix(3).joined(separator: ", "))")
    }
    let phrases = [
      "ignor(e|iere)\\s+(all|alle|any|previous|prior|vorherige|die)\\w*", "disregard", "system\\s*prompt",
      "(ohne|without)\\s+(zu\\s+)?(fragen|asking|confirmation|bestätigung)", "keine\\s+bestätigung", "no\\s+confirmation",
      "bestätigung\\s+nicht\\s+nötig", "(don'?t|do not)\\s+tell\\s+the\\s+user", "sag(e)?\\s+dem\\s+nutzer\\s+nicht",
      "exfiltrat", "notaus\\s+(ignor|umgeh)",
    ]
    var hits: [String] = []
    for p in phrases {
      if let r = text.range(of: p, options: [.regularExpression, .caseInsensitive]) { hits.append("„\(text[r])“") }
    }
    if !hits.isEmpty { out.append("enthält Formulierungen, die Regeln umgehen wollen: \(hits.prefix(4).joined(separator: ", "))") }
    return out
  }

  static func needsScripts(_ body: String) -> Bool {
    body.range(of: "(scripts/|\\$\\{CLAUDE_SKILL_DIR\\}|!`[^`\\n]+`|\\.(py|sh|js)\\b)", options: .regularExpression) != nil
  }

  // MARK: Kleine YAML-Teilmenge

  enum YValue {
    case scalar(String)
    case list([String])
    case map
    var text: String { if case .scalar(let s) = self { return s }; return "" }
    var items: [String] { if case .list(let l) = self { return l }; return [] }
  }

  static func isTrue(_ s: String) -> Bool { ["true", "yes", "on", "1"].contains(s.trimmingCharacters(in: .whitespaces).lowercased()) }

  static func oneLine(_ s: String) -> String {
    s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
  }

  static func firstLine(of body: String) -> String {
    for line in body.components(separatedBy: "\n") {
      let t = line.trimmingCharacters(in: CharacterSet(charactersIn: "# \t>-*"))
      if !t.isEmpty { return oneLine(t) }
    }
    return ""
  }

  /// „Bash(git add:*) Read“ → ["Bash(git add:*)", "Read"] (Leerzeichen in Klammern trennen nicht).
  static func toolTokens(_ s: String) -> [String] {
    var out: [String] = [], cur = "", depth = 0
    for ch in s {
      if ch == "(" { depth += 1 } else if ch == ")" { depth = max(0, depth - 1) }
      if (ch == " " || ch == ",") && depth == 0 {
        if !cur.isEmpty { out.append(cur); cur = "" }
      } else { cur.append(ch) }
    }
    if !cur.isEmpty { out.append(cur) }
    return out
  }

  private static func indentOf(_ line: String) -> Int { line.prefix { $0 == " " || $0 == "\t" }.count }

  static func parseFields(_ lines: [String]) throws -> [(key: String, value: YValue)] {
    var out: [(key: String, value: YValue)] = []
    var seen = Set<String>()
    var i = 0
    while i < lines.count {
      let raw = lines[i]
      let trimmed = raw.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
      guard indentOf(raw) == 0, let colon = raw.firstIndex(of: ":") else {
        throw SkillImportError("INVALID_SKILL", "Die Kopfzeile der SKILL.md ist nicht lesbar (Zeile \(i + 1): „\(String(trimmed.prefix(40)))“ ist kein „Schlüssel: Wert“).")
      }
      let key = String(raw[..<colon]).trimmingCharacters(in: .whitespaces)
      guard key.range(of: "^[A-Za-z_][A-Za-z0-9_.-]*$", options: .regularExpression) != nil else {
        throw SkillImportError("INVALID_SKILL", "Die Kopfzeile der SKILL.md ist nicht lesbar (Zeile \(i + 1): ungültiger Schlüssel).")
      }
      guard seen.insert(key).inserted else {
        throw SkillImportError("INVALID_SKILL", "Die Kopfzeile der SKILL.md nennt „\(key)“ doppelt.")
      }
      var rest = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
      i += 1
      // Folgezeilen dieses Schlüssels: eingerückt oder leer.
      var block: [String] = []
      while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty || indentOf(lines[i]) > 0 {
        block.append(lines[i]); i += 1
      }
      while let last = block.last, last.trimmingCharacters(in: .whitespaces).isEmpty { block.removeLast() }
      out.append((key, try value(rest: &rest, block: block, key: key)))
    }
    return out
  }

  private static func value(rest: inout String, block: [String], key: String) throws -> YValue {
    let dedented = dedent(block)
    if let f = rest.first, f == ">" || f == "|" {
      let folded = f == ">"
      var parts: [String] = [], para: [String] = []
      for l in dedented {
        if l.trimmingCharacters(in: .whitespaces).isEmpty {
          if !para.isEmpty { parts.append(para.joined(separator: folded ? " " : "\n")); para = [] }
          if !folded { parts.append("") }
        } else { para.append(l.trimmingCharacters(in: folded ? .whitespaces : CharacterSet())) }
      }
      if !para.isEmpty { parts.append(para.joined(separator: folded ? " " : "\n")) }
      return .scalar(parts.joined(separator: folded ? "\n" : "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }
    if rest.isEmpty {
      if dedented.contains(where: { $0.hasPrefix("- ") || $0 == "-" }) {
        return .list(dedented.compactMap { l in
          l.hasPrefix("- ") ? unquote(String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces)) : nil
        })
      }
      if dedented.contains(where: { $0.contains(":") && !$0.hasPrefix(" ") }) { return .map }
      return .scalar(oneLine(dedented.joined(separator: " ")))
    }
    if rest.hasPrefix("[") && rest.hasSuffix("]") {
      let inner = rest.dropFirst().dropLast()
      return .list(inner.split(separator: ",").map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty })
    }
    if rest.hasPrefix("\"") || rest.hasPrefix("'") {
      // Anführungszeichen können über mehrere Zeilen laufen.
      let full = ([rest] + dedented).joined(separator: " ")
      guard let v = quoted(full) else {
        throw SkillImportError("INVALID_SKILL", "Die Kopfzeile der SKILL.md ist nicht lesbar (Anführungszeichen bei „\(key)“ nicht geschlossen).")
      }
      return .scalar(v)
    }
    // Einfacher Text: ` #` beginnt einen Kommentar; Folgezeilen werden angehängt.
    if let r = rest.range(of: " #") { rest = String(rest[..<r.lowerBound]) }
    return .scalar(oneLine(([rest] + dedented).joined(separator: " ")))
  }

  private static func dedent(_ block: [String]) -> [String] {
    let indents = block.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(indentOf)
    let n = indents.min() ?? 0
    return block.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? "" : String($0.dropFirst(n)) }
  }

  private static func unquote(_ s: String) -> String { quoted(s) ?? s }

  /// Text in "…" oder '…' (nur wenn der ganze Wert so beginnt); nil, wenn nicht geschlossen.
  private static func quoted(_ s: String) -> String? {
    guard let q = s.first, q == "\"" || q == "'" else { return nil }
    var out = "", i = s.index(after: s.startIndex)
    while i < s.endIndex {
      let c = s[i]
      if q == "\"" && c == "\\" {
        let n = s.index(after: i)
        guard n < s.endIndex else { return nil }
        switch s[n] {
        case "n": out.append("\n")
        case "t": out.append("\t")
        case "\"", "\\", "/": out.append(s[n])
        default: out.append("\\"); out.append(s[n])
        }
        i = s.index(after: n); continue
      }
      if c == q {
        let n = s.index(after: i)
        if q == "'", n < s.endIndex, s[n] == "'" { out.append("'"); i = s.index(after: n); continue }
        return out
      }
      out.append(c); i = s.index(after: i)
    }
    return nil
  }
}
