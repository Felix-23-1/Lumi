// ⌘K-Palette (MOCKUP-SPEC §8): Befehle, Seiten, Aufgaben, Notizen, Termine, Mails, Nachrichten, Dateien und Vault.
// Die Daten holt GlobalSearchView; SearchPanel zeigt sie als Palette.
import AppKit
import SwiftUI
import TabyCore

struct GlobalSearchView: View {
  let onClose: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var query = ""
  @State private var hits: [SearchHit] = []
  @State private var files: [FileHit] = []
  @State private var chats: [ChatThreadHit] = []
  @State private var fileNotes: [String: String] = [:]

  private var appleOn: Bool {
    guard let s = model.state else { return false }
    return FileSearch.appleActive(model: s.settings.llmModel, available: s.appleIntelligenceAvailable)
  }

  var body: some View {
    SearchPanel(query: $query, hits: hits, files: files, chats: chats, appleOn: appleOn, fileNotes: fileNotes,
                onSummarize: summarize, onOpen: openHit, onClose: onClose, onAction: perform, areas: (model.state?.settings.taskCategories ?? []))
      .task(id: query) { await runSearch() }
  }

  /// Befehle, Seiten und "Lumi fragen" der Palette; Treffer und Dateien öffnet das Feld selbst.
  private func perform(_ action: PaletteLogic.Action) {
    onClose()
    switch action {
    case .page(let tab): model.onOpenTab?(tab)
    case .newTask: model.onOpenTab?(.tasks)
    case .area(let id):
      TodayAreaStore.choose(id, now: NowResolver.now(nil))
      model.onOpenTab?(.today)
    case .focus:
      Task {
        _ = await model.services.startFocus(taskId: nil, minutes: 25)
        await model.refresh()
      }
    case .ask(let text):
      ChatController.shared.ask(text, model)
      model.onOpenTab?(.chat)
    case .chat(let h):
      model.onOpenTab?(.chat)
      Task { await ChatThreadActions.switchTo(h.threadId, model: model) }
    case .extensions(let tab, let mode):
      ChatController.shared.open(extensions: tab, skills: mode)
      model.onOpenTab?(.chat)
    case .hit, .file: break
    }
  }

  private func runSearch() async {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { hits = []; files = []; chats = []; return }
    // Verzögerung: tippt man weiter, wird diese Aufgabe abgebrochen und nicht gesucht.
    try? await Task.sleep(nanoseconds: ViewSupportLogic.debounceNanos)
    guard !Task.isCancelled else { return }
    hits = await model.services.search(q)
    guard !Task.isCancelled else { return }
    chats = await model.services.chatSearchThreads(q, limit: 5)
    guard !Task.isCancelled else { return }
    files = await model.services.findFiles(q)
  }

  private func summarize(_ file: FileHit) {
    fileNotes[file.path] = "Fasst zusammen…"
    Task {
      let r = await model.services.summarizeFile(file.path)
      fileNotes[file.path] = r.value ?? r.errorMessage ?? "Zusammenfassung nicht möglich."
    }
  }

  /// Suchtreffer öffnet seinen Reiter in der Notch und schließt die Suche.
  private func openHit(_ hit: SearchHit) {
    // Vault-Treffer: die Markdown-Datei in der Standard-App öffnen (id trägt den Pfad).
    if hit.id.hasPrefix(CoreServices.vaultHitPrefix) {
      onClose()
      NSWorkspace.shared.open(URL(fileURLWithPath: String(hit.id.dropFirst(CoreServices.vaultHitPrefix.count))))
      return
    }
    // Mail- und Chat-Treffer kommen als Notiz-Art mit Präfix (Vertrag kennt keine eigene Art).
    let tab: TabyTab? = hit.title.hasPrefix("Mail: ") ? .mail
      : hit.title.hasPrefix("Chat: ") ? .messages : ViewSupportLogic.tab(for: hit.kind)
    guard let tab else { return }
    onClose()
    // Direkt zur Aufgabe bzw. Notiz springen, nicht nur den Reiter öffnen.
    if tab == .tasks { model.focusedTaskId = hit.id }
    if tab == .notes { model.focusedNoteId = hit.id }
    model.onOpenTab?(tab)
  }
}

// MARK: - Logik

enum PaletteLogic {
  private static let launchable: Set<String> = ["app", "command", "tool", "sh", "zsh", "bash", "terminal", "workflow", "action",
                                                "scpt", "applescript", "pkg", "dmg", "jar", "py", "pl", "rb", "js", "exe", "bat"]

  /// Programme und Skripte: Return zeigt sie im Finder, statt sie zu starten.
  static func launchesCode(path: String, isExecutable: Bool, isDirectory: Bool) -> Bool {
    launchable.contains((path as NSString).pathExtension.lowercased()) || (isExecutable && !isDirectory)
  }

  static func launchesCode(path: String) -> Bool {
    var dir: ObjCBool = false
    let exists = FileManager.default.fileExists(atPath: path, isDirectory: &dir)
    return launchesCode(path: path, isExecutable: exists && FileManager.default.isExecutableFile(atPath: path),
                        isDirectory: dir.boolValue)
  }

  enum Action {
    case page(TabyTab), newTask, focus, area(String), ask(String), hit(SearchHit), file(FileHit), chat(ChatThreadHit)
    /// Seite „Erweiterungen“ im Chat: Reiter und, bei Skills, ein gleich offenes Formular.
    case extensions(ExtensionTab, SkillsMode?)
  }

  struct Item: Identifiable {
    let id: String
    let group: String
    let symbol: String
    let title: String
    var meta: String?
    let action: Action
    var score = 0
  }

  static let maxHits = 8
  static let groupOrder = ["Vorschläge", "Seiten", "Befehle", "Aufgaben", "Notizen", "Termine", "Mails", "Nachrichten", "Chats", "Gedächtnis", "Dateien"]

  static func words(_ q: String) -> [String] {
    q.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// Alle Wörter müssen im Titel vorkommen; beginnt der Titel mit dem ersten Wort +3, sonst +2. nil = kein Treffer.
  static func score(title: String, query: String) -> Int? {
    let w = words(query), t = title.lowercased()
    guard let first = w.first, w.allSatisfy({ t.contains($0) }) else { return nil }
    return t.hasPrefix(first) ? 3 : 2
  }

  static let commands: [Item] = [
    Item(id: "cmd-task", group: "Befehle", symbol: "plus", title: "Neue Aufgabe anlegen", meta: "Befehl", action: .newTask),
    Item(id: "cmd-focus", group: "Befehle", symbol: "timer", title: "Fokus starten (25 Min)", meta: "Befehl", action: .focus),
    Item(id: "cmd-ask", group: "Befehle", symbol: "bubble.left", title: "Frage an Lumi stellen", meta: "Befehl", action: .page(.chat)),
  ]

  static let pages: [Item] = [TabyTab.tasks, .calendar, .notes, .mail, .today, .chat, .messages, .agents, .settings].map {
    Item(id: "page-\($0.rawValue)", group: "Seiten", symbol: symbol($0), title: $0.title, meta: "Seite", action: .page($0))
  } + extensionItems

  /// ⌘K → „Erweiterungen“, „Skill installieren“, „Verbindungen“: öffnen die Seite im passenden Reiter.
  static let extensionItems: [Item] = [
    Item(id: "ext-page", group: "Seiten", symbol: "puzzlepiece.extension", title: ExtensionsLogic.title, meta: "Skills, Verbindungen, Mods",
         action: .extensions(.skills, nil)),
    Item(id: "ext-install", group: "Seiten", symbol: "square.and.arrow.down", title: "Skill installieren", meta: ExtensionsLogic.title,
         action: .extensions(.skills, .install)),
    Item(id: "ext-connections", group: "Seiten", symbol: "link", title: "Verbindungen", meta: ExtensionsLogic.title,
         action: .extensions(.connections, nil)),
  ]

  static func symbol(_ t: TabyTab) -> String {
    switch t {
    case .tasks: "checkmark.circle"
    case .calendar: "calendar"
    case .notes: "note.text"
    case .mail: "envelope"
    case .today: "sun.max"
    case .chat: "bubble.left"
    case .messages: "message"
    case .agents: "sparkles"
    default: "gearshape"
    }
  }

  /// Gruppe und Anzeigetitel eines Treffers: Mail- und Chat-Treffer kommen als Notiz mit Präfix.
  static func classify(_ h: SearchHit) -> (group: String, title: String, symbol: String) {
    if h.kind == .note, h.title.hasPrefix("Mail: ") { return ("Mails", String(h.title.dropFirst(6)), "envelope") }
    if h.kind == .note, h.title.hasPrefix("Chat: ") { return ("Nachrichten", String(h.title.dropFirst(6)), "message") }
    switch h.kind {
    case .task: return ("Aufgaben", h.title, "checkmark.circle")
    case .note: return ("Notizen", h.title, "note.text")
    case .event: return ("Termine", h.title, "calendar")
    case .memory: return ("Gedächtnis", h.title, "brain")
    }
  }

  /// Leere Eingabe: Vorschläge und Seiten. Mit Text: gewertete Treffer (höchstens 8) in Gruppen, zuletzt "Lumi fragen".
  static func items(query: String, hits: [SearchHit], files: [FileHit], chats: [ChatThreadHit] = [],
                    areas: [TaskCategoryDef] = []) -> [Item] {
    let q = query.trimmingCharacters(in: .whitespaces)
    if q.isEmpty {
      return commands.map { var i = $0; i = Item(id: i.id, group: "Vorschläge", symbol: i.symbol, title: i.title, meta: nil, action: i.action); return i }
        + pages.filter { [.tasks, .calendar, .notes, .mail].contains(tab($0)) }
    }
    var all: [Item] = []
    let areaItems = areas.isEmpty ? [] : ([(TodayAreaLogic.all, "Alle")] + areas.map { ($0.id, $0.name) }).map {
      Item(id: "area-\($0.0)", group: "Befehle", symbol: "circle.grid.2x2", title: "Bereich: \($0.1)", meta: "Heute", action: .area($0.0))
    }
    for c in commands + areaItems + pages {
      if var s = score(title: c.title, query: q) { s += 1; var i = c; i.score = s; all.append(i) }
    }
    for h in hits {
      let c = classify(h)
      var i = Item(id: "hit-\(h.id)", group: c.group, symbol: c.symbol, title: c.title,
                   meta: ViewSupportLogic.searchDate(h.date) ?? h.snippet, action: .hit(h))
      i.score = (score(title: c.title, query: q) ?? 1) + (h.kind == .task ? 1 : 0)
      all.append(i)
    }
    for c in chats {
      var i = Item(id: "chat-\(c.threadId)-\(c.snippet.hashValue)", group: "Chats", symbol: "bubble.left", title: c.title,
                   meta: c.inTitle || c.snippet.isEmpty ? ViewSupportLogic.searchDate(c.date) ?? "Chat" : c.snippet, action: .chat(c))
      i.score = (score(title: c.title, query: q) ?? 1)
      all.append(i)
    }
    for f in files {
      var i = Item(id: "file-\(f.path)", group: "Dateien", symbol: "doc", title: f.name,
                   meta: f.share.map { "\($0) · \(URL(fileURLWithPath: f.path).deletingLastPathComponent().lastPathComponent)" }
                     ?? ViewSupportLogic.searchDate(f.modifiedAt), action: .file(f))
      i.score = score(title: f.name, query: q) ?? 1
      all.append(i)
    }
    let top = all.enumerated().sorted { ($0.element.score, -$0.offset) > ($1.element.score, -$1.offset) }
      .prefix(maxHits).map(\.element)
    let grouped = groupOrder.flatMap { g in top.filter { $0.group == g } }
    return grouped + [Item(id: "ask", group: "", symbol: "sparkles", title: "Lumi fragen: \(q)", meta: nil, action: .ask(q))]
  }

  private static func tab(_ i: Item) -> TabyTab? { if case .page(let t) = i.action { t } else { nil } }
}

// MARK: - Palette

/// Palette: 540 breit, s3, Radius 14; Eingabezeile 48, Zeilen 36, Auswahl gleitet in 180 ms.
struct SearchPanel: View {
  @Binding var query: String
  let hits: [SearchHit]
  /// Dateien (Spotlight, lokal). Zusammenfassen gibt es nur mit Apple Intelligence.
  let files: [FileHit]
  /// Treffer im Verlauf der Chats (Titel und Nachrichten).
  var chats: [ChatThreadHit] = []
  let appleOn: Bool
  /// Zusammenfassung oder Hinweis je Dateipfad, zeigt die Zeile darunter.
  let fileNotes: [String: String]
  let onSummarize: (FileHit) -> Void
  /// Treffer öffnet den Reiter des Treffers (Aufgabe, Notiz, Termin, Mail, Nachricht).
  let onOpen: (SearchHit) -> Void
  let onClose: () -> Void
  /// Befehle, Seiten und "Lumi fragen".
  var onAction: (PaletteLogic.Action) -> Void = { _ in }
  /// Bereiche für „Bereich: Arbeit“ (Heute umschalten).
  var areas: [TaskCategoryDef] = []

  @State private var selected = 0
  @State private var shown = false
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.accessibilityReduceMotion) private var reduce

  private static let rowH: CGFloat = 36, headH: CGFloat = 28

  private var items: [PaletteLogic.Item] { PaletteLogic.items(query: query, hits: hits, files: files, chats: chats, areas: areas) }
  private var typed: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
  private var noHits: Bool { typed && items.count == 1 }

  var body: some View {
    let items = items
    VStack(spacing: 0) {
      inputRow
      Rectangle().fill(Theme.hairline).frame(height: 1)
      list(Array(items.dropLast()))
      if let ask = items.last {
        row(ask, items.count - 1)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Theme.text.opacity(selected == items.count - 1 ? 0.08 : 0)).padding(.horizontal, 6))
          .padding(.bottom, 6)
          .calm(value: selected)
      }
      if case .file(let f)? = item(at: selected, in: items)?.action, let note = fileNotes[f.path] {
        Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
          .fixedSize(horizontal: false, vertical: true)
      }
      Rectangle().fill(Theme.hairline).frame(height: 1)
      Text("↑↓ wählen · ⏎ öffnen · Esc zurück")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).frame(height: 30)
    }
    .frame(maxWidth: 540)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
    .scaleEffect(shown || reduce ? 1 : 0.97)
    .opacity(shown ? 1 : 0)
    .frame(maxWidth: .infinity)
    .onAppear { shown = true; focused = true }
    .calm(Theme.snappy, value: shown)
    .onChange(of: query) { _, _ in selected = 0 }
    .onChange(of: items.count) { _, n in if selected >= n { selected = max(0, n - 1) } }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Suche")
  }

  private var inputRow: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(Theme.tertiary).frame(width: 20)
      ZStack(alignment: .leading) {
        if query.isEmpty {
          Text("Aufgaben, Notizen, Termine, Mails, Befehle …").foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false)
        }
        if snapshot {
          Text(query).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $query).textFieldStyle(.plain).focused($focused)
            .onSubmit { activate(selected) }
            .onKeyPress(.downArrow) { move(1); return .handled }
            .onKeyPress(.upArrow) { move(-1); return .handled }
            .onKeyPress(.escape) { onClose(); return .handled }
            .accessibilityLabel("Suchen")
        }
      }
      .font(.system(size: 15)).foregroundStyle(Theme.text)
      Button(action: onClose) { RuhigKbd(key: "Esc") }
        .buttonStyle(.plain).help("Suche schließen").accessibilityLabel("Suche schließen")
    }
    .padding(.horizontal, 16).frame(height: 48)
  }

  /// Gruppen mit Kopf und Zeilen; die Auswahl liegt als eine Fläche darunter und gleitet per Versatz.
  private func list(_ items: [PaletteLogic.Item]) -> some View {
    var y: CGFloat = 6
    var rows: [(PaletteLogic.Item, Int, CGFloat)] = []
    var heads: [(String, CGFloat)] = []
    var last: String?
    for (i, it) in items.enumerated() {
      if it.group != last, !it.group.isEmpty { heads.append((it.group, y)); y += Self.headH }
      if it.group.isEmpty, last != nil { y += 6 }
      last = it.group
      rows.append((it, i, y)); y += Self.rowH
    }
    let offset = rows.first { $0.1 == selected }?.2 ?? 0
    let hit = rows.contains { $0.1 == selected }
    let content = ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.text.opacity(hit ? 0.08 : 0))
        .frame(height: Self.rowH).padding(.horizontal, 6).offset(y: offset)
        .calm(value: offset)
      ForEach(heads, id: \.0) { h in
        RuhigCap(text: h.0).padding(.horizontal, 16).frame(height: Self.headH, alignment: .bottom).padding(.bottom, 0)
          .offset(y: h.1)
      }
      ForEach(rows, id: \.0.id) { r in row(r.0, r.1).offset(y: r.2).id(r.0.id) }
      if noHits {
        Text("Nichts gefunden.").font(.system(size: 13)).foregroundStyle(Theme.tertiary)
          .padding(.horizontal, 16).frame(height: Self.rowH).offset(y: 6)
      }
    }
    .frame(height: y + 6 + (noHits ? Self.rowH : 0), alignment: .topLeading)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    let total = y + 6 + (noHits ? Self.rowH : 0)
    return Group {
      if snapshot { content.frame(height: total, alignment: .top).clipped() } else {
        ScrollViewReader { proxy in
          ScrollView { content }
            .frame(height: min(330, total))
            .onChange(of: selected) { _, s in
              if let it = item(at: s, in: items) { withAnimation(Theme.snappy) { proxy.scrollTo(it.id) } }
            }
        }
      }
    }
  }

  private func row(_ it: PaletteLogic.Item, _ index: Int) -> some View {
    let on = index == selected
    let fileHit: FileHit? = if case .file(let f) = it.action { f } else { nil }
    return Button { activate(index) } label: {
      HStack(spacing: 10) {
        Image(systemName: it.symbol).font(.system(size: 14)).foregroundStyle(on ? Theme.text : Theme.secondary).frame(width: 16)
        Self.highlighted(it.title, query: query).lineLimit(1)
        Spacer(minLength: 8)
        if let f = fileHit, on {
          Button("Im Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.path)]) }
            .buttonStyle(RuhigLinkStyle())
          if appleOn { Button("Zusammenfassen") { onSummarize(f) }.buttonStyle(RuhigLinkStyle()) }
        } else if let m = it.meta, !m.isEmpty {
          Text(m).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
      }
      .padding(.horizontal, 16).frame(height: Self.rowH)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 0)
    .onHover { h in if h { selected = index } }
    .accessibilityLabel(it.title)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  /// Titel mit Treffer-Teilen in Akzent + 600.
  static func highlighted(_ title: String, query: String) -> Text {
    var a = AttributedString(title)
    a.font = .system(size: 13)
    a.foregroundColor = Theme.text
    for w in PaletteLogic.words(query) {
      if let r = a.range(of: w, options: .caseInsensitive) {
        a[r].foregroundColor = Theme.accent
        a[r].font = .system(size: 13, weight: .semibold)
      }
    }
    return Text(a)
  }

  private func item(at i: Int, in items: [PaletteLogic.Item]) -> PaletteLogic.Item? {
    items.indices.contains(i) ? items[i] : nil
  }

  private func move(_ d: Int) {
    let n = items.count
    guard n > 0 else { return }
    selected = (selected + d + n) % n
  }

  private func activate(_ i: Int) {
    guard let it = item(at: i, in: items) else { return }
    switch it.action {
    case .hit(let h): onOpen(h)
    case .file(let f):
      let url = URL(fileURLWithPath: f.path)
      if PaletteLogic.launchesCode(path: f.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      else { NSWorkspace.shared.open(url) }
      onClose()
    default: onAction(it.action)
    }
  }
}
