// Chat als Markdown (Bauplan O, Paket 6): Kopf mit Titel und Zeitraum, Nachrichten, Werkzeug-Zeilen nur auf Wunsch.
// Reiner Text, nie ausführbar: Fremdtext (Werkzeug-Ergebnisse) steht als Zitat, Skriptblöcke gehen durch `MarkdownVault.defuse`.
import Foundation

enum ChatExport {
  /// Werkzeug-Ergebnisse werden auf so viele Zeichen gekürzt (sie enthalten oft viel Fremdtext).
  static let toolResultChars = 300
  static let maxFileNameChars = 80

  /// Titel für den Kopf: eine Zeile, ohne Zeichen, die den YAML-Kopf brechen.
  static func oneLine(_ s: String) -> String {
    let flat = s.split(whereSeparator: { $0.isNewline || $0.isWhitespace }).joined(separator: " ")
    return flat.replacingOccurrences(of: "---", with: "–")
  }

  static func yamlValue(_ s: String) -> String {
    let t = oneLine(s)
    guard t.contains(":") || t.contains("#") || t.hasPrefix("\"") || t.hasPrefix("'") || t.hasPrefix("-") || t.hasPrefix("[") || t.hasPrefix("{") else { return t }
    return "\"" + t.replacingOccurrences(of: "\\", with: "/").replacingOccurrences(of: "\"", with: "'") + "\""
  }

  /// Kopf (Front matter): wann, von wem, aus welchem Chat; `foreign` = enthält Text aus Mail/Web/Dateien.
  static func frontMatter(created: String, chat: String, foreign: Bool, extra: [String] = []) -> String {
    (["---", "created: \(created)", "source: \(foreign ? "Lumi (enthält fremden Text)" : "Lumi")", "chat: \(yamlValue(chat))"] + extra + ["---", ""])
      .joined(separator: "\n")
  }

  /// Dateiname ohne Endung: nur erlaubte Zeichen, höchstens 80 Zeichen, nie leer; nil, wenn nichts Brauchbares übrig bleibt.
  static func cleanFileName(_ raw: String) -> String? {
    var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.lowercased().hasSuffix(".md") { name = String(name.dropLast(3)) }
    guard name.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
    return String(MarkdownVault.safeFileName(name).prefix(maxFileNameChars)).trimmingCharacters(in: .whitespaces)
  }

  /// Nur das jüngste Dokument je Kette von Fassungen.
  static func latestDocuments(_ docs: [ChatDocument]) -> [ChatDocument] {
    let replaced = Set(docs.compactMap(\.replaces))
    return docs.filter { !replaced.contains($0.id) }
  }

  private static func clock(_ iso: String) -> String { iso.count >= 16 ? String(iso.dropFirst(11).prefix(5)) : iso }
  private static func day(_ iso: String) -> String { String(iso.prefix(10)) }

  private static func stamp(_ at: String, firstDay: String) -> String {
    day(at) == firstDay ? clock(at) : "\(at.dropFirst(8).prefix(2)).\(at.dropFirst(5).prefix(2)). \(clock(at))"
  }

  private static func quoted(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
  }

  struct Rendered { var body: String; var hasToolLines: Bool; var hasForeignDocument: Bool }

  /// Der Text ab der Überschrift (ohne Kopf).
  static func body(title: String, messages: [(at: String, message: ChatMessage)], documents: [ChatDocument], includeTools: Bool) -> Rendered {
    let firstDay = messages.first.map { day($0.at) } ?? ""
    var out = ["# \(oneLine(title))", ""]
    if let first = messages.first, let last = messages.last {
      let span = day(first.at) == day(last.at) ? "\(first.at) bis \(clock(last.at))" : "\(first.at) bis \(last.at)"
      out += ["_Zeitraum: \(span) · \(messages.filter { [.user, .assistant].contains($0.message.role) && !($0.message.content ?? "").isEmpty }.count) Nachrichten_", ""]
    }
    var tools = false
    for (at, m) in messages {
      let text = (m.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      switch m.role {
      case .user, .assistant:
        if !text.isEmpty {
          let who = m.role == .user ? "Du" : "Lumi"
          out.append(text.contains("\n") ? "**\(who)** (\(stamp(at, firstDay: firstDay))):\n\n\(text)" : "**\(who)** (\(stamp(at, firstDay: firstDay))): \(text)")
          out.append("")
        }
        if includeTools, let calls = m.toolCalls, !calls.isEmpty {
          tools = true
          out.append(quoted("Werkzeug: " + calls.map(\.function.name).joined(separator: ", ")))
          out.append("")
        }
      case .tool:
        guard includeTools else { continue }
        tools = true
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let cut = flat.count > toolResultChars ? String(flat.prefix(toolResultChars)) + "…" : flat
        out.append(quoted("Ergebnis (\(m.name ?? "Werkzeug")): \(cut)"))
        out.append("")
      default: break
      }
    }
    var foreignDoc = false
    for d in latestDocuments(documents) {
      let lines = d.content.split(separator: "\n", omittingEmptySubsequences: false).count
      out += ["## Dokument: \(oneLine(d.title)) · \(lines) Zeilen" + (d.version > 1 ? " · Fassung \(d.version)" : ""), "", d.content, ""]
      if d.foreignText { foreignDoc = true }
    }
    while out.last == "" { out.removeLast() }
    return Rendered(body: out.joined(separator: "\n") + "\n", hasToolLines: tools, hasForeignDocument: foreignDoc)
  }
}
