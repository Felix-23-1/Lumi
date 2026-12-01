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
  }

  /// Zerlegt Agententext in Blöcke; Inline-Formatierung macht `inline` (AttributedString).
  static func blocks(_ text: String) -> [Block] {
    let lines = text.components(separatedBy: "\n")
    var out: [Block] = [], para: [String] = [], items: [String] = [], ordered = false
    func flushPara() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] } }
    func flushList() { if !items.isEmpty { out.append(.list(items, ordered: ordered)); items = [] } }
    var i = 0
    while i < lines.count {
      let raw = lines[i], t = raw.trimmingCharacters(in: .whitespaces)
      let bare = t.trimmingCharacters(in: CharacterSet(charactersIn: "`")).trimmingCharacters(in: .whitespaces)
      i += 1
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
      if isRule(bare) { flushPara(); flushList(); continue }
      if t.isEmpty { flushPara(); flushList(); continue }
      if let h = heading(t) { flushPara(); flushList(); out.append(.heading(h.0, h.1)); continue }
      if let item = listItem(t) {
        flushPara()
        if !items.isEmpty, item.ordered != ordered { flushList() }
        ordered = item.ordered
        items.append(item.text)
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
  static func inline(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
  }
}

/// Agententext als Markdown; `streaming` hängt einen blinkenden Cursor an.
struct AgentMarkdownView: View {
  let text: String
  var size: CGFloat = 13
  var color: Color = Theme.text
  var streaming = false
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let blocks = AgentMarkdown.blocks(text)
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
        blockView(block, last: index == blocks.count - 1)
      }
      if streaming, !(blocks.last.map(isParagraph) ?? false) { caret(Text("")) }
    }
    .textSelection(.enabled)
    .tint(Theme.accent)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func isParagraph(_ b: AgentMarkdown.Block) -> Bool { if case .paragraph = b { true } else { false } }

  @ViewBuilder private func blockView(_ block: AgentMarkdown.Block, last: Bool) -> some View {
    switch block {
    case .heading(let level, let t):
      Text(AgentMarkdown.inline(t))
        .font(.system(size: level == 1 ? size + 3 : (level == 2 ? size + 2 : size), weight: .semibold))
        .foregroundStyle(color)
    case .paragraph(let t):
      if streaming && last { caret(Text(AgentMarkdown.inline(t))) } else {
        Text(AgentMarkdown.inline(t)).font(.system(size: size)).foregroundStyle(color)
      }
    case .code(let code):
      codeBlock(code)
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

  @ViewBuilder private func caret(_ base: Text) -> some View {
    if snapshot {
      (base + Text("▍").foregroundColor(Theme.accent)).font(.system(size: size)).foregroundStyle(color)
    } else {
      TimelineView(.periodic(from: .now, by: 0.55)) { ctx in
        let on = Int(ctx.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
        (base + Text("▍").foregroundColor(on ? Theme.accent : .clear)).font(.system(size: size)).foregroundStyle(color)
      }
    }
  }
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
