// Bausteine des Agenten-Verlaufs wie in Claude Code: Markdown für Agententext, Werkzeug-Schritte zum Aufklappen
// (Befehl mit Ausgabe, Diff), Mitlaufen am Ende des Verlaufs und die Ausgaben (geänderte Dateien) eines Laufs.
import AppKit
import SwiftUI
import TabyCore

// MARK: - Markdown

enum AgentMarkdown {
  enum Block: Equatable {
    case heading(Int, String)
    case paragraph(String)
    case code(String)
    case list([String], ordered: Bool)
    /// „★ Insight ─────“ … „─────“ aus dem erklärenden Stil von Claude Code.
    case insight(String, String)
    /// Nur im Chat (`rich`): Trennlinie, Liste mit Einrückung, Tabelle.
    case rule
    case outline([OutlineItem])
    case table(Table)
  }

  /// Eine Zeile einer Liste mit Tiefe (0 = oberste Ebene) und Zeichen davor („•“ oder „3.“).
  struct OutlineItem: Equatable {
    var text: String
    var depth: Int
    var marker: String
  }

  struct Table: Equatable {
    var header: [String]
    var rows: [[String]]
    /// Spalte rechtsbündig (Zahlen).
    var right: [Bool]
  }

  /// Sprache hinter dem öffnenden Zaun je Code-Block, in der Reihenfolge der Blöcke ("" ohne Angabe; nur Buchstaben, Ziffern, + # -, höchstens 12).
  /// Spiegelt die Zaun-Regel von `blocks` (bei `streaming` zählt die unfertige letzte Zeile nicht).
  static func fenceLanguages(_ text: String, streaming: Bool = false) -> [String] {
    let lines = text.components(separatedBy: "\n")
    var out: [String] = []
    var inCode = false
    for (i, raw) in lines.enumerated() {
      if streaming && i == lines.count - 1 { break }
      let t = raw.trimmingCharacters(in: .whitespaces)
      guard t.hasPrefix("```") else { continue }
      if inCode { inCode = false; continue }
      inCode = true
      let lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
      out.append(String(lang.filter { $0.isLetter || $0.isNumber || "+#-".contains($0) }.prefix(12)))
    }
    return out
  }

  /// Zerlegt Agententext in Blöcke; Inline-Formatierung macht `inline` (AttributedString).
  /// `rich` (Chat): Trennlinie, Tabellen und verschachtelte Listen. `streaming`: die letzte Zeile ist noch nicht
  /// zu Ende geschrieben und bleibt Fließtext (offene Auszeichnung still geschlossen), bis der Zeilenumbruch kommt.
  static func blocks(_ text: String, rich: Bool = false, streaming: Bool = false) -> [Block] {
    let lines = text.components(separatedBy: "\n")
    let tailIndex = streaming ? lines.count - 1 : -1
    var out: [Block] = [], para: [String] = [], items: [String] = [], ordered = false
    var outline: [OutlineItem] = [], indents: [Int] = [], outlineOrdered = false
    func flushPara() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] } }
    func flushList() {
      if !items.isEmpty { out.append(.list(items, ordered: ordered)); items = [] }
      if !outline.isEmpty { out.append(.outline(outline)); outline = []; indents = [] }
    }
    var i = 0
    while i < lines.count {
      let raw = lines[i], t = raw.trimmingCharacters(in: .whitespaces)
      let bare = t.trimmingCharacters(in: CharacterSet(charactersIn: "`")).trimmingCharacters(in: .whitespaces)
      let isTail = i == tailIndex
      i += 1
      if isTail {
        // Unfertige Zeile: nie als Block deuten (kein Zaun, keine Tabelle, keine Liste), nur Fließtext.
        if t.isEmpty || t.hasPrefix("```") { flushPara(); flushList(); continue }
        if raw.first == " " || raw.first == "\t", !items.isEmpty || !outline.isEmpty {
          if !outline.isEmpty { outline[outline.count - 1].text += "\n" + closeOpenMarks(t) } else { items[items.count - 1] += "\n" + closeOpenMarks(t) }
          continue
        }
        flushList()
        para.append(closeOpenMarks(t))
        continue
      }
      if t.hasPrefix("```") {
        flushPara(); flushList()
        var code: [String] = []
        while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(lines[i]); i += 1 }
        i += 1  // schließender Zaun (oder Ende)
        out.append(.code(code.joined(separator: "\n")))
        continue
      }
      if bare.contains("★"), bare.contains("──") {
        flushPara(); flushList()
        let title = bare.replacingOccurrences(of: "★", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "─ "))
        var body: [String] = []
        while i < lines.count {
          let b = lines[i].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "`")).trimmingCharacters(in: .whitespaces)
          i += 1
          if isRule(b) { break }
          body.append(lines[i - 1])
        }
        out.append(.insight(title.isEmpty ? "Insight" : title, body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
        continue
      }
      if isRule(bare) { flushPara(); flushList(); if rich { out.append(.rule) }; continue }
      if t.isEmpty { flushPara(); if !rich { flushList() }; continue }  // Chat: eine Leerzeile trennt Listenpunkte nicht
      if let h = heading(t) { flushPara(); flushList(); out.append(.heading(h.0, h.1)); continue }
      if rich, t.contains("|"), i < lines.count, i != tailIndex, let header = splitRow(t), isSeparatorRow(lines[i], columns: header.count) {
        flushPara(); flushList()
        let aligns = separatorAlignments(lines[i], columns: header.count)
        i += 1
        var rows: [[String]] = []
        while i < lines.count, i != tailIndex, lines[i].contains("|"), let cells = splitRow(lines[i].trimmingCharacters(in: .whitespaces)) {
          rows.append(Array((cells + Array(repeating: "", count: max(0, header.count - cells.count))).prefix(header.count)))
          i += 1
        }
        let right = (0..<header.count).map { c in aligns[c] || (!rows.isEmpty && rows.allSatisfy { isNumeric($0[c]) }) }
        out.append(.table(Table(header: header, rows: rows, right: right)))
        continue
      }
      if let item = listItem(t) {
        flushPara()
        if rich {
          let indent = columns(of: raw)
          while let last = indents.last, last > indent { indents.removeLast() }
          if indents.last.map({ $0 < indent }) ?? true { indents.append(indent) }
          var depth = indents.count - 1
          if depth == 0, !outline.isEmpty, item.ordered != outlineOrdered { flushList(); indents = [indent]; depth = 0 }
          if depth == 0 { outlineOrdered = item.ordered }
          outline.append(OutlineItem(text: item.text, depth: depth, marker: item.ordered ? (orderedNumber(t) ?? "1") + "." : "•"))
          continue
        }
        if !items.isEmpty, item.ordered != ordered { flushList() }
        ordered = item.ordered
        items.append(item.text)
        continue
      }
      if !outline.isEmpty, raw.first == " " || raw.first == "\t" {
        outline[outline.count - 1].text += "\n" + t
        continue
      }
      if !items.isEmpty, raw.first == " " || raw.first == "\t" {
        items[items.count - 1] += "\n" + t
        continue
      }
      flushList()
      para.append(t)
    }
    flushPara(); flushList()
    return out
  }

  /// Einrückung in Spalten (Tabulator = 4).
  static func columns(of line: String) -> Int {
    var n = 0
    for c in line { if c == " " { n += 1 } else if c == "\t" { n += 4 } else { break } }
    return n
  }

  /// Ziffern vor dem Punkt einer nummerierten Zeile („3. Text“ → „3“).
  static func orderedNumber(_ t: String) -> String? {
    let digits = t.prefix { $0.isNumber }
    return digits.isEmpty ? nil : String(digits)
  }

  // MARK: Tabellen

  /// Zellen einer Tabellenzeile (äußere Striche weg, „\|“ bleibt Text); nil, wenn die Zeile keine Zelle trennt.
  static func splitRow(_ line: String) -> [String]? {
    var t = line.trimmingCharacters(in: .whitespaces)
    guard t.contains("|") else { return nil }
    if t.hasPrefix("|") { t.removeFirst() }
    if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
    var cells: [String] = [], cur = ""
    let chars = Array(t)
    var i = 0
    while i < chars.count {
      if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "|" { cur.append("|"); i += 2; continue }
      if chars[i] == "|" { cells.append(cur); cur = "" } else { cur.append(chars[i]) }
      i += 1
    }
    cells.append(cur)
    return cells.map { $0.trimmingCharacters(in: .whitespaces) }
  }

  /// „|---|:--:|---:|“ mit genau `columns` Zellen.
  static func isSeparatorRow(_ line: String, columns: Int) -> Bool {
    guard let cells = splitRow(line.trimmingCharacters(in: .whitespaces)), cells.count == columns else { return false }
    return cells.allSatisfy { c in
      let core = c.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
      return !core.isEmpty && core.allSatisfy { $0 == "-" } && c.filter({ $0 == ":" }).count <= 2
    }
  }

  static func separatorAlignments(_ line: String, columns: Int) -> [Bool] {
    let cells = splitRow(line.trimmingCharacters(in: .whitespaces)) ?? []
    return (0..<columns).map { $0 < cells.count && cells[$0].hasSuffix(":") && !cells[$0].hasPrefix(":") }
  }

  /// Zahl, Betrag, Prozent oder Uhrzeit: rechtsbündig mit Tabellenziffern.
  static func isNumeric(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "*_ "))
    return !t.isEmpty && t.contains(where: \.isNumber) && t.allSatisfy { $0.isNumber || ",.€$%+-−:  ".contains($0) }
  }

  // MARK: Streaming

  /// Schließt offene `**`, `*` und `` ` `` am Ende einer unfertigen Zeile still (nie rohe Sternchen sehen);
  /// ein Zeichen ohne Text dahinter fällt weg, eine halbe Verknüpfung „[Text](htt“ zeigt nur den Text.
  static func closeOpenMarks(_ s: String) -> String {
    var chars = Array(s)
    // Halbe Verknüpfung am Ende.
    if let open = chars.lastIndex(of: "["), !chars[open...].contains("\n") {
      let rest = String(chars[open...])
      if let mid = rest.range(of: "]("), !rest[mid.upperBound...].contains(")") {
        chars = Array(String(chars[..<open]) + String(rest[rest.index(after: rest.startIndex)..<mid.lowerBound]))
      } else if !rest.contains("]") {
        chars = Array(String(chars[..<open]) + String(rest.dropFirst()))
      }
    }
    // Öffnende Zeichen merken; ein Zeichen vor Leerraum („2 * 3“, „* Punkt“) öffnet nichts.
    var stack: [(mark: String, at: Int)] = []
    var drop: [Range<Int>] = []
    var i = 0, inCode = false
    func blankAfter(_ k: Int) -> Bool { chars[min(chars.count, k)...].allSatisfy(\.isWhitespace) }
    while i < chars.count {
      if chars[i] == "`" {
        if inCode, let k = stack.lastIndex(where: { $0.mark == "`" }) { stack.remove(at: k); inCode = false } else if blankAfter(i + 1) { drop.append(i..<i + 1) } else { stack.append(("`", i)); inCode = true }
        i += 1; continue
      }
      if inCode { i += 1; continue }
      if chars[i] == "*" {
        let mark = i + 1 < chars.count && chars[i + 1] == "*" ? "**" : "*"
        let after = i + mark.count
        if let k = stack.lastIndex(where: { $0.mark == mark }) { stack.remove(at: k) }
        else if blankAfter(after) { drop.append(i..<after) }
        else if !chars[after].isWhitespace { stack.append((mark, i)) }
        i = after; continue
      }
      i += 1
    }
    for (mark, at) in stack where blankAfter(at + mark.count) { drop.append(at..<at + mark.count) }
    var closers = ""
    for (mark, at) in stack.reversed() where !blankAfter(at + mark.count) { closers += mark }
    for r in drop.sorted(by: { $0.lowerBound > $1.lowerBound }) { chars.removeSubrange(r) }
    return String(chars) + closers
  }

  /// Linie aus ─, -, *, _ oder ═ (mindestens drei Zeichen).
  static func isRule(_ s: String) -> Bool {
    s.count >= 3 && s.allSatisfy { "─━═-—_*".contains($0) }
  }

  static func heading(_ t: String) -> (Int, String)? {
    let hashes = t.prefix { $0 == "#" }.count
    guard (1...6).contains(hashes), t.dropFirst(hashes).first == " " else { return nil }
    return (hashes, t.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces))
  }

  static func listItem(_ t: String) -> (text: String, ordered: Bool)? {
    for m in ["- ", "* ", "+ "] where t.hasPrefix(m) { return (String(t.dropFirst(2)), false) }
    let digits = t.prefix { $0.isNumber }
    guard !digits.isEmpty, digits.count <= 3 else { return nil }
    let rest = t.dropFirst(digits.count)
    guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
    return (String(rest.dropFirst(2)), true)
  }

  /// Listenzeilen im Hinweis als „•“ statt „-“.
  static func bulleted(_ s: String) -> String {
    s.components(separatedBy: "\n").map { line in
      let t = line.trimmingCharacters(in: .whitespaces)
      guard let item = listItem(t), !item.ordered else { return line }
      return "• " + item.text
    }.joined(separator: "\n")
  }

  /// Fett, kursiv, Inline-Code und Links; bei kaputtem Markdown der reine Text.
  /// Verknüpfungen bleiben nur bei http/https (alles andere – `file:`, eigene Schemata – wird zu reinem Text).
  static func inline(_ s: String) -> AttributedString {
    let parsed = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    return safeLinks(parsed)
  }

  /// Nur http/https mit Rechnername darf geöffnet werden.
  static func isSafeLink(_ url: URL) -> Bool {
    ["http", "https"].contains(url.scheme?.lowercased() ?? "") && !(url.host ?? "").isEmpty
  }

  static func safeLinks(_ a: AttributedString) -> AttributedString {
    var out = a
    for run in a.runs {
      if let url = run.link, !isSafeLink(url) { out[run.range].link = nil }
    }
    return out
  }

  /// Anzahl der Zeilen, die ein Block beim Einklappen zählt (nur Listen; Tabellen und Text zählen nicht).
  static func listRows(_ b: Block) -> Int {
    switch b {
    case .list(let items, _): items.count
    case .outline(let items): items.count
    default: 0
    }
  }
}

/// Einklappen langer Listen: ab `threshold` Zeilen bleiben die ersten `show` sichtbar, der Rest folgt auf Klick.
/// Zeilen in `always` (Konflikte) bleiben immer sichtbar.
enum ChatCollapse {
  static let markdownThreshold = 10, markdownShown = 8
  static let eventThreshold = 9, eventShown = 7
  static let taskThreshold = 8, taskShown = 6

  /// Indizes der sichtbaren Zeilen (aufsteigend). Unter der Schwelle: alle.
  static func visible(count: Int, threshold: Int, shown: Int, always: Set<Int> = []) -> [Int] {
    guard count >= threshold else { return Array(0..<count) }
    return (0..<count).filter { $0 < shown || always.contains($0) }
  }

  static func moreLabel(hidden: Int) -> String { "+\(hidden) weitere anzeigen" }
  static let lessLabel = "Weniger anzeigen"
}

/// Agententext als Markdown; `streaming` hängt einen blinkenden Cursor an.
/// `rich` (Chat): Tabellen, Trennlinie, verschachtelte Listen, Einklappen langer Listen, Streaming-Regeln.
struct AgentMarkdownView: View {
  let text: String
  var size: CGFloat = 13
  var color: Color = Theme.text
  var streaming = false
  var rich = false
  var lineSpacing: CGFloat = 0
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Großes Chat-Fenster: Code-Block mit Kopfzeile (Sprache, Kopieren), Kommentarzeilen in t3.
  @Environment(\.tabyReadingWidth) private var readingWidth
  @State private var copiedCode: Int?

  var body: some View {
    let blocks = AgentMarkdown.blocks(text, rich: rich, streaming: streaming)
    let langs = readingWidth != nil ? AgentMarkdown.fenceLanguages(text, streaming: streaming) : []
    // Nummer des Code-Blocks je Block (für Sprache und „Kopiert“).
    let codeNumbers: [Int] = blocks.reduce(into: (list: [Int](), n: 0)) { acc, b in
      if case .code = b { acc.list.append(acc.n); acc.n += 1 } else { acc.list.append(-1) }
    }.list
    VStack(alignment: .leading, spacing: readingWidth != nil ? 10 : 8) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
        blockView(block, last: index == blocks.count - 1, codeNumber: codeNumbers[index], language: langs.indices.contains(codeNumbers[index]) ? langs[codeNumbers[index]] : "")
      }
      if streaming, !(blocks.last.map(isParagraph) ?? false) { caret(Text("")) }
    }
    .textSelection(.enabled)
    .tint(Theme.accent)
    .fixedSize(horizontal: false, vertical: true)
    // Verknüpfungen: nur http/https öffnen auf Klick, alles andere wird verworfen (auch ohne Anzeige-Filter).
    .environment(\.openURL, OpenURLAction { AgentMarkdown.isSafeLink($0) ? .systemAction : .discarded })
  }

  private func isParagraph(_ b: AgentMarkdown.Block) -> Bool { if case .paragraph = b { true } else { false } }

  @ViewBuilder private func blockView(_ block: AgentMarkdown.Block, last: Bool, codeNumber: Int = -1, language: String = "") -> some View {
    switch block {
    case .heading(let level, let t):
      Text(AgentMarkdown.inline(t))
        .font(.system(size: level == 1 ? size + 3 : (level == 2 ? size + 2 : size), weight: .semibold))
        .foregroundStyle(color)
        .padding(.top, rich ? 4 : 0)
        .accessibilityAddTraits(.isHeader)
    case .paragraph(let t):
      if streaming && last { caret(Text(AgentMarkdown.inline(t))) } else {
        Text(AgentMarkdown.inline(t)).font(.system(size: size)).foregroundStyle(color).lineSpacing(lineSpacing)
      }
    case .code(let code):
      if readingWidth != nil { windowCodeBlock(code, number: codeNumber, language: language) } else { codeBlock(code) }
    case .list(let items, let ordered):
      VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(items.enumerated()), id: \.offset) { n, item in
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(ordered ? "\(n + 1)." : "•").font(.system(size: size).monospacedDigit()).foregroundStyle(Theme.tertiary)
            Text(AgentMarkdown.inline(item)).font(.system(size: size)).foregroundStyle(color)
          }
        }
      }
    case .insight(let title, let body):
      VStack(alignment: .leading, spacing: 4) {
        Label(title, systemImage: "sparkle")
          .font(.system(size: size - 1, weight: .semibold))
          .foregroundStyle(Theme.secondary)
        Text(AgentMarkdown.inline(AgentMarkdown.bulleted(body))).font(.system(size: size - 1)).foregroundStyle(Theme.secondary)
      }
      .padding(.leading, 10)
      .overlay(alignment: .leading) { Capsule().fill(Theme.hairline).frame(width: 2) }
    case .rule:
      Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4).accessibilityHidden(true)
    case .outline(let items):
      ChatOutlineView(items: items, size: size, color: color, lineSpacing: lineSpacing)
    case .table(let table):
      ChatTableView(table: table, size: size, color: color)
    }
  }

  @ViewBuilder private func codeBlock(_ code: String) -> some View {
    let text = Text(code).font(.system(size: size - 1, design: .monospaced)).foregroundStyle(color).padding(10)
    Group {
      if snapshot {
        text.frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ScrollView(.horizontal, showsIndicators: false) { text.fixedSize(horizontal: true, vertical: false) }
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
  }

  /// Code im großen Chat-Fenster: s2, Radius 8, Kopfzeile mit Sprache (`cap`) und „Kopieren“ (`link`), Mono 12/19, Kommentarzeilen t3.
  @ViewBuilder private func windowCodeBlock(_ code: String, number: Int, language: String) -> some View {
    let lines = code.components(separatedBy: "\n")
    let body = VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
        let comment = l.trimmingCharacters(in: .whitespaces).hasPrefix("//") || l.trimmingCharacters(in: .whitespaces).hasPrefix("#")
        Text(l.isEmpty ? " " : l).font(.system(size: 12, design: .monospaced)).lineSpacing(0)
          .frame(height: 19, alignment: .leading)
          .foregroundStyle(comment ? Theme.tertiary : color)
      }
    }
    .padding(.horizontal, 12).padding(.bottom, 10)
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(language.isEmpty ? "Code" : language).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5)
          .foregroundStyle(Theme.tertiary)
        Spacer(minLength: 8)
        if !streaming {
          Button(copiedCode == number ? "Kopiert" : "Kopieren") { copyCode(code, number: number) }
            .buttonStyle(RuhigLinkStyle(muted: copiedCode == number))
        }
      }
      .padding(.leading, 12).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 2)
      if snapshot { body.frame(maxWidth: .infinity, alignment: .leading) }
      else { ScrollView(.horizontal, showsIndicators: false) { body.fixedSize(horizontal: true, vertical: false) }.frame(maxWidth: .infinity, alignment: .leading) }
    }
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: "Code kopieren") { copyCode(code, number: number) }
  }

  private func copyCode(_ code: String, number: Int) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(code, forType: .string)
    withAnimation(Theme.snappy) { copiedCode = number }
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 1_600_000_000)
      withAnimation(Theme.snappy) { if copiedCode == number { copiedCode = nil } }
    }
  }

  /// Cursor am Ende; bei reduzierter Bewegung (und im Bild) ohne Blinken.
  @ViewBuilder private func caret(_ base: Text) -> some View {
    if snapshot || reduceMotion {
      (base + Text("▍").foregroundColor(Theme.accent)).font(.system(size: size)).foregroundStyle(color).lineSpacing(lineSpacing)
    } else {
      TimelineView(.periodic(from: .now, by: 0.55)) { ctx in
        let on = Int(ctx.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
        (base + Text("▍").foregroundColor(on ? Theme.accent : .clear)).font(.system(size: size)).foregroundStyle(color).lineSpacing(lineSpacing)
      }
    }
  }
}

/// Liste mit Tiefe im Chat: t3-Zeichen davor, Zeilen ab 10 eingeklappt („+N weitere anzeigen“).
struct ChatOutlineView: View {
  let items: [AgentMarkdown.OutlineItem]
  let size: CGFloat
  let color: Color
  var lineSpacing: CGFloat = 0
  @State private var expanded = false
  @Environment(\.chatAnswerPreview) private var preview

  var body: some View {
    let open = expanded || preview.expanded
    let shown = open ? Array(0..<items.count)
      : ChatCollapse.visible(count: items.count, threshold: ChatCollapse.markdownThreshold, shown: ChatCollapse.markdownShown)
    let hidden = items.count - shown.count
    VStack(alignment: .leading, spacing: 3) {
      ForEach(shown, id: \.self) { n in
        let item = items[n]
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(item.marker).font(.system(size: size).monospacedDigit()).foregroundStyle(Theme.tertiary)
            .frame(minWidth: 12, alignment: .trailing).accessibilityHidden(item.marker == "•")
          Text(AgentMarkdown.inline(item.text)).font(.system(size: size)).foregroundStyle(color).lineSpacing(lineSpacing)
        }
        .padding(.leading, CGFloat(item.depth) * 18)
        .accessibilityElement(children: .combine)
      }
      if hidden > 0 || (open && items.count >= ChatCollapse.markdownThreshold) {
        Button(open ? ChatCollapse.lessLabel : ChatCollapse.moreLabel(hidden: hidden)) { withAnimation(Theme.snappy) { expanded.toggle() } }
          .buttonStyle(RuhigLinkStyle())
          .padding(.leading, 20)
      }
    }
  }
}

/// Tabelle im Chat: ohne Rahmen, Kopf wie `cap`, Zeilen durch Haarlinie, Zahlen rechtsbündig; schmal scrollt sie waagerecht.
struct ChatTableView: View {
  let table: AgentMarkdown.Table
  let size: CGFloat
  let color: Color
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let grid = Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 0) {
      GridRow {
        ForEach(Array(table.header.enumerated()), id: \.offset) { c, h in
          Text(AgentMarkdown.inline(h)).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5)
            .foregroundStyle(Theme.tertiary).gridColumnAlignment(table.right[c] ? .trailing : .leading)
            .padding(.bottom, 6)
        }
      }
      ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
        Rectangle().fill(Theme.hairline).frame(height: 1).gridCellColumns(table.header.count)
        GridRow {
          ForEach(Array(row.enumerated()), id: \.offset) { c, cell in
            Text(AgentMarkdown.inline(cell)).font(.system(size: size).monospacedDigit(table.right[c]))
              .foregroundStyle(table.right[c] ? Theme.secondary : color)
              .padding(.vertical, 7)
          }
        }
      }
    }
    if snapshot {
      grid.frame(maxWidth: .infinity, alignment: .leading)
    } else {
      ScrollView(.horizontal, showsIndicators: false) { grid.fixedSize(horizontal: true, vertical: false) }
    }
  }
}

private extension Font {
  func monospacedDigit(_ on: Bool) -> Font { on ? monospacedDigit() : self }
}

// MARK: - Mitlaufen

/// Folgt dem Ende des Verlaufs, bis der Nutzer nach oben scrollt; dann erscheint „Nach unten ↓“.
struct AgentFollow: Equatable {
  var following = true
  private var lastOffset: CGFloat?
  static let tolerance: CGFloat = 24

  static func atBottom(offset: CGFloat, viewport: CGFloat, content: CGFloat) -> Bool {
    content - (offset + viewport) <= tolerance
  }

  /// Nur eine Bewegung des Ausschnitts ändert den Zustand; wächst nur der Inhalt, bleibt er.
  mutating func update(offset: CGFloat, viewport: CGFloat, content: CGFloat) {
    defer { lastOffset = offset }
    guard let last = lastOffset, abs(last - offset) > 0.5 else { return }
    following = Self.atBottom(offset: offset, viewport: viewport, content: content)
  }

  mutating func jumped() { following = true }
  mutating func leave() { following = false }
  var showsJumpPill: Bool { !following }
}

// MARK: - Schritte

enum AgentStepLogic {
  static let maxLines = 40

  static func symbol(_ name: String) -> String {
    switch name {
    case "Read": "doc.text"
    case "Write", "Edit", "MultiEdit", "NotebookEdit": "square.and.pencil"
    case "Bash": "terminal"
    case "Grep", "Glob": "magnifyingglass"
    case "WebFetch", "WebSearch": "globe"
    case "Task", "Agent": "person.2"
    case "TodoWrite": "checklist"
    default: "wrench.and.screwdriver"
    }
  }

  /// Zeilen der aufgeklappten Ansicht: Befehl und Ausgabe (Bash), Diff (Edit/Write) oder nur die Ausgabe.
  static func bodyLines(_ d: AgentToolDetail) -> [String] {
    var lines: [String] = []
    if d.name == "Bash", let c = d.input { lines += c.components(separatedBy: "\n").enumerated().map { ($0.offset == 0 ? "$ " : "  ") + $0.element } }
    else if let i = d.input { lines += i.components(separatedBy: "\n") }
    if let o = d.output, d.name == "Bash" || d.input == nil || d.failed {
      if !lines.isEmpty { lines.append("") }
      lines += o.components(separatedBy: "\n")
    }
    return lines
  }

  /// Die ersten `maxLines` Zeilen und wie viele dahinter warten.
  static func visible(_ lines: [String], showAll: Bool) -> (lines: [String], hidden: Int) {
    showAll || lines.count <= maxLines ? (lines, 0) : (Array(lines.prefix(maxLines)), lines.count - maxLines)
  }

  enum Tint { case added, removed, plain }
  static func tint(_ line: String, diff: Bool) -> Tint {
    guard diff else { return .plain }
    if line.hasPrefix("+ ") { return .added }
    if line.hasPrefix("- ") { return .removed }
    return .plain
  }
}

/// Eine leise Zeile pro Werkzeug: Symbol, Kurztext, Spinner solange es läuft; Klick klappt Details auf.
struct AgentStepRow: View {
  let message: AgentMessage
  let detail: AgentToolDetail
  let runRunning: Bool
  @Binding var expanded: Bool
  @State private var showAll = false
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let lines = AgentStepLogic.bodyLines(detail)
    let active = runRunning && detail.running
    VStack(alignment: .leading, spacing: 6) {
      Button {
        withAnimation(Theme.ease(0.2)) { expanded.toggle() }
      } label: {
        HStack(spacing: 6) {
          Image(systemName: AgentStepLogic.symbol(detail.name))
            .font(.system(size: 11))
            .foregroundStyle(detail.failed ? Theme.warn : Theme.tertiary)
            .frame(width: 14)
          Text(message.text)
            .font(.system(size: 12))
            .foregroundStyle(detail.failed ? Theme.warn : Theme.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
          if active {
            if snapshot { Image(systemName: "circle.dotted").font(.system(size: 10)).foregroundStyle(Theme.tertiary) }
            else { ProgressView().controlSize(.mini) }
          }
          Spacer(minLength: 0)
          if !lines.isEmpty {
            Image(systemName: "chevron.right")
              .font(.system(size: 9, weight: .semibold))
              .foregroundStyle(Theme.tertiary)
              .rotationEffect(.degrees(expanded ? 90 : 0))
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(lines.isEmpty)
      .help(detail.target ?? message.text)
      .accessibilityLabel(message.text + (active ? ", läuft" : ""))
      .accessibilityHint(lines.isEmpty ? "" : (expanded ? "Details ausblenden" : "Details zeigen"))
      if expanded, !lines.isEmpty { details(lines).padding(.leading, 20) }
    }
    .padding(.leading, 32)
  }

  private func details(_ lines: [String]) -> some View {
    let diff = detail.input != nil && ["Edit", "MultiEdit", "Write"].contains(detail.name)
    let shown = AgentStepLogic.visible(lines, showAll: showAll)
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(shown.lines.enumerated()), id: \.offset) { _, line in
        let tint = AgentStepLogic.tint(line, diff: diff)
        Text(line.isEmpty ? " " : line)
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(tint == .added ? Theme.accent : (tint == .removed ? Theme.warn : Theme.secondary))
          .lineLimit(3)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 8)
          .background(tint == .added ? Theme.accent.opacity(0.12) : (tint == .removed ? Theme.warn.opacity(0.12) : Color.clear))
      }
      if shown.hidden > 0 {
        Button("… \(shown.hidden) Zeilen mehr") { showAll = true }
          .buttonStyle(RuhigLinkStyle(muted: true))
          .padding(.horizontal, 8).padding(.top, 4)
      }
    }
    .padding(.vertical, 6)
    .textSelection(.enabled)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

// MARK: - Ausgaben

/// Dateien, die ein Lauf angelegt oder geändert hat, und die Summe der Änderungen.
enum AgentOutputs {
  struct File: Identifiable, Equatable {
    var id: String { relative }
    let relative: String
    let path: String
    var symbol: String { AgentOutputs.symbol(relative) }
  }

  static let shownFiles = 5
  private static let images: Set<String> = ["png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "tiff", "bmp", "ico"]
  private static let code: Set<String> = ["swift", "js", "mjs", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "c", "h", "m", "cpp", "java",
                                          "kt", "html", "htm", "css", "scss", "json", "yml", "yaml", "toml", "sh", "zsh", "xml", "php", "vue", "sql"]

  static func symbol(_ path: String) -> String {
    let ext = (path as NSString).pathExtension.lowercased()
    if images.contains(ext) { return "photo" }
    if code.contains(ext) { return "chevron.left.forwardslash.chevron.right" }
    return "doc"
  }

  /// Nur Dateien im Lumi-Ordner; „außerhalb: …“ und alles, was nach dem Auflösen draußen liegt, fällt weg.
  static func files(_ run: AgentRun, workspace: AgentWorkspace = .live) -> [File] {
    run.changedFiles.compactMap { rel in
      guard !rel.hasPrefix("außerhalb: ") else { return nil }
      let path = URL(fileURLWithPath: run.directory).appendingPathComponent(rel).standardizedFileURL.path
      return workspace.contains(path) ? File(relative: rel, path: path) : nil
    }
  }

  enum Activation: Equatable { case open, reveal }

  /// Programme und Skripte nie starten, nur im Finder zeigen.
  static func activation(path: String, isExecutable: Bool, isDirectory: Bool) -> Activation {
    PaletteLogic.launchesCode(path: path, isExecutable: isExecutable, isDirectory: isDirectory) ? .reveal : .open
  }

  /// Öffnet die Datei mit ihrem Standardprogramm (HTML im Browser) oder zeigt sie im Finder.
  @MainActor static func activate(_ file: File, workspace: AgentWorkspace = .live) {
    guard workspace.contains(file.path) else { return }
    let url = URL(fileURLWithPath: file.path)
    if PaletteLogic.launchesCode(path: file.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    else { NSWorkspace.shared.open(url) }
  }

  @MainActor static func reveal(_ path: String, workspace: AgentWorkspace = .live) {
    guard workspace.contains(path) else { return }
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
  }

  /// Summe +/− aller Edit/Write-Schritte des Laufs.
  static func totals(_ run: AgentRun) -> (added: Int, removed: Int) {
    run.messages.reduce((0, 0)) { sum, m in
      guard m.kind == .tool, let d = AgentToolDetail.decode(m.detail), AgentToolDetail.changingTools.contains(d.name) else { return sum }
      return (sum.0 + d.added, sum.1 + d.removed)
    }
  }

  /// Erste Änderung im Verlauf (Klick auf „Änderungen“ springt dorthin).
  static func firstChange(_ run: AgentRun) -> Int? {
    run.messages.first { $0.kind == .tool && AgentToolDetail.decode($0.detail).map { AgentToolDetail.changingTools.contains($0.name) } == true }?.id
  }
}
