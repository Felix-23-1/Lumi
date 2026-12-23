// Verlaufsleiste des Chats (Bauplan O, Paket 5) nach dem Mockup „chat-verlauf-dokumente“: Liste links (Liste+Detail, 280 breit mit
// Rand), Menü als kleine Palette, Löschen als Dialog. Nur Bausteine des Designs „Ruhig (Flow)“ und Theme-Tokens.
import AppKit
import SwiftUI
import TabyCore

// MARK: - Leiste

struct ChatHistorySidebar: View {
  let threads: [ChatThread]
  let activeId: String
  let now: String
  @ObservedObject var ui: ChatHistoryUI
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  /// Nur Bilder: Zeile, die überfahren aussieht.
  var previewHover: String?
  /// Schmal: die Leiste füllt die Breite.
  var full = false
  /// Höhe der Leiste (Insel); nil = so hoch wie der Platz.
  var height: CGFloat?
  /// Großes Fenster (Plan X): die eine Leiste, 264 breit, zweizeilige Zeilen mit dem letzten Satz, Fuß mit der Aufbewahrung.
  var rail = false
  var retentionDays = 30
  /// Einstellung „Letzten Satz zeigen“ (`chatListPreview`); aus = nur Titel und Zeit.
  var showPreview = true
  /// Fenster: Zeile „Erweiterungen“ unten in der Leiste (Zähler = aktive Skills in t3); nil = ohne Zeile.
  var onExtensions: (() -> Void)?
  var extensionsOpen = false
  var extensionsCount = 0

  private var searching: Bool { !ui.query.trimmingCharacters(in: .whitespaces).isEmpty }
  private var sections: [ChatHistoryLogic.Section] { ChatHistoryLogic.sections(threads, now: now) }
  private var mainNew: Bool { ChatHistoryLogic.mainHasNew(threads, active: activeId, seen: ui.seenMain) }

  var body: some View {
    if rail { railBody } else { islandBody }
  }

  /// Die Leiste im großen Fenster: s1, Haarlinie rechts, Liste scrollt, Fuß bleibt stehen.
  private var railBody: some View {
    VStack(spacing: 0) {
      ListScroll {
        VStack(alignment: .leading, spacing: 0) {
          newChatRow
          searchField.padding(.top, 6)
          if searching { results } else { list }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
      }
      if let onExtensions { extensionsRow(onExtensions) }
      railFooter
    }
    .frame(width: ChatWindowLogic.railWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(Theme.surface1)
    .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
    .task(id: ui.query) { await ui.search(model: model) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Chat-Verlauf")
  }

  /// „Erweiterungen · 4“ ganz unten (wie „Anpassen“ in Claudes Seitenleiste). Gewählt: Akzentstrich links.
  private func extensionsRow(_ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: "puzzlepiece.extension").font(.system(size: 13)).frame(width: 16)
        Text(ExtensionsLogic.title).font(.system(size: 13, weight: extensionsOpen ? .semibold : .regular))
        Spacer(minLength: 0)
        if extensionsCount > 0 { Text("\(extensionsCount)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary) }
      }
      .foregroundStyle(extensionsOpen ? Theme.text : Theme.secondary)
      .padding(.horizontal, 10)
      .frame(minHeight: 34)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(extensionsOpen ? Theme.surface2 : .clear))
      .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 3, height: 16).opacity(extensionsOpen ? 1 : 0).offset(x: -8) }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 16).padding(.vertical, 4)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    .accessibilityLabel(ExtensionsLogic.title + (extensionsCount > 0 ? ", \(extensionsCount) aktive Skills" : ""))
    .accessibilityAddTraits(extensionsOpen ? [.isButton, .isSelected] : .isButton)
    .accessibilityHint("Öffnet Skills, Verbindungen und Mods")
  }

  /// Aufbewahrung in einem Satz, dazu „Ändern“ (Einstellungen › Allgemein › Chats).
  private var railFooter: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(Theme.tertiary).accessibilityHidden(true)
        Text(ChatWindowLogic.retentionFooter(days: retentionDays)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        Button("Ändern") { SettingsPage.requested = .general; model.onOpenTab?(.settings) }
          .buttonStyle(RuhigLinkStyle())
          .accessibilityHint("Öffnet die Einstellungen zur Aufbewahrung")
        Spacer(minLength: 0)
      }
      // Dasselbe Feld wie Einstellungen › Allgemein › Chats, gespeichert über dieselbe Patch-Funktion.
      Button(ChatWindowLogic.previewToggleTitle(on: showPreview)) {
        Task { _ = await model.services.updateSettings(SettingsPatch(chatListPreview: !showPreview), apiKey: nil); await model.refresh() }
      }
      .buttonStyle(RuhigLinkStyle())
      .padding(.leading, 17)
      .accessibilityLabel(ChatWindowLogic.previewToggleTitle(on: showPreview))
      .accessibilityHint(ChatWindowLogic.previewToggleHint(on: showPreview))
    }
    .padding(.horizontal, 16).padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
  }

  private var islandBody: some View {
    ListScroll {
      VStack(alignment: .leading, spacing: 0) {
        newChatRow
        searchField.padding(.top, 2)
        if searching { results } else { list }
      }
      .padding(.leading, 10)   // Platz für den Überstand der Zeilen (-10), sonst schneidet die Liste sie ab
      .padding(.trailing, full ? 0 : 14)
      .padding(.bottom, 20)
    }
    .frame(width: full ? nil : ChatHistoryLogic.sidebarWidth + 10)
    .frame(maxWidth: full ? .infinity : nil)
    .frame(height: height, alignment: .top)
    .clipped()
    .padding(.leading, full ? 0 : -10)
    .task(id: ui.query) { await ui.search(model: model) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Chat-Verlauf")
  }

  // MARK: Kopf der Liste

  private var newChatRow: some View {
    Button { Task { await ChatThreadActions.newChat(model: model) } } label: {
      HStack(spacing: 10) {
        Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 16)
        Text("Neuer Chat").font(.system(size: 13, weight: .semibold))
        Spacer(minLength: 0)
        RuhigKbd(key: "⌘N")
      }
      .foregroundStyle(Theme.accent)
      .padding(.horizontal, 10)
      .frame(minHeight: 34)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, -10)
    .padding(.top, 4)
    // Im Fenster trägt die Leiste ⌘N (der „+“ im Kopf gibt es dann nicht oder er hat ihn nicht).
    .keyboardShortcut(rail ? KeyboardShortcut("n", modifiers: .command) : nil)
    .accessibilityLabel("Neuer Chat")
  }

  private var searchField: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.tertiary).frame(width: 16)
      ZStack(alignment: .leading) {
        if ui.query.isEmpty { Text("Chats durchsuchen").foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false) }
        if snapshot {
          Text(ui.query).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $ui.query).textFieldStyle(.plain)
            .onKeyPress(.escape) { if ui.query.isEmpty { return .ignored }; ui.clearSearch(); return .handled }
            .accessibilityLabel("Chats durchsuchen")
        }
      }
      .font(.system(size: 13)).foregroundStyle(Theme.text)
      if !ui.query.isEmpty {
        Button { ui.clearSearch() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
          .buttonStyle(.plain).foregroundStyle(Theme.tertiary).help("Suche leeren").accessibilityLabel("Suche leeren")
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 34)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    .padding(.horizontal, 0)
  }

  // MARK: Liste

  private var list: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(sections) { sec in
        RuhigCap(text: sec.title).padding(.top, 14).padding(.bottom, 2)
        ForEach(sec.threads) { t in row(t) }
      }
      if threads.filter({ $0.kind != .main }).isEmpty {
        Text("Noch keine weiteren Chats. Was du hier fragst, findest du später in dieser Liste.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 18)
      }
    }
  }

  @ViewBuilder private func row(_ t: ChatThread) -> some View {
    if ui.renaming == t.id {
      ChatRenameField(ui: ui) { ui.commitRename(model: model) }
        .padding(.bottom, 2)
    } else {
      ChatHistoryRow(thread: t, current: t.id == activeId, meta: ChatHistoryLogic.meta(t, now: now),
                     newDot: t.kind == .main && mainNew, hover: previewHover == t.id,
                     twoLine: rail && showPreview, rail: rail, preview: rail && showPreview && !model.stop.locked ? t.preview : "",
                     onOpen: { openThread(t.id) }, onMenu: { ui.menu = .init(id: t.id, anchor: $0) })
        .padding(.bottom, 2)
    }
  }

  private func openThread(_ id: String) {
    ui.narrowListOpen = false
    Task { await ChatThreadActions.switchTo(id, model: model) }
  }

  // MARK: Suche

  private var results: some View {
    let g = ChatHistoryLogic.groups(ui.hits)
    let q = ui.query.trimmingCharacters(in: .whitespaces)
    return VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: "Titel").padding(.top, 14).padding(.bottom, 2)
      if g.titles.isEmpty {
        Text("Kein Chat heißt so.").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.vertical, 6)
      } else {
        ForEach(Array(g.titles.enumerated()), id: \.offset) { _, h in hitRow(h) }
      }
      if !g.messages.isEmpty {
        RuhigCap(text: "In Nachrichten", count: g.messages.count).padding(.top, 14).padding(.bottom, 2)
        ForEach(Array(g.messages.enumerated()), id: \.offset) { _, h in hitRow(h) }
      }
      if ui.hits.isEmpty && ui.searched == q {
        Text("Nichts gefunden. Gelöschte Chats sind nicht mehr durchsuchbar.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        Button("Lumi fragen: \(q)") { askLumi(q) }
          .buttonStyle(RuhigLinkStyle()).padding(.leading, -6).padding(.top, 4)
      }
    }
  }

  private func hitRow(_ h: ChatThreadHit) -> some View {
    let q = ui.query
    return Button { openThread(h.threadId) } label: {
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 8) {
          Self.marked(h.title, q, size: 13, weight: h.threadId == activeId ? .semibold : .regular, base: Theme.text).lineLimit(1)
          Spacer(minLength: 4)
          Text(ChatHistoryLogic.hitDate(h.date, now: now)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
        if !h.inTitle, !h.snippet.isEmpty {
          Self.marked(h.snippet, q, size: 12, weight: .regular, base: Theme.tertiary).lineLimit(1)
        }
      }
      .padding(.horizontal, 10).padding(.vertical, 6)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(ChatRowButtonStyle(current: h.threadId == activeId))
    .padding(.horizontal, -10).padding(.bottom, 2)
    .accessibilityLabel(h.title + (h.snippet.isEmpty ? "" : ", " + h.snippet))
  }

  /// Treffer-Wörter in Akzent und 600, wie in der Palette.
  static func marked(_ text: String, _ query: String, size: CGFloat, weight: Font.Weight, base: Color) -> Text {
    var out = Text("")
    for part in ChatHistoryLogic.marked(text, query: query) {
      out = out + Text(part.text).font(.system(size: size, weight: part.hit ? .semibold : weight)).foregroundColor(part.hit ? Theme.accent : base)
    }
    return out
  }

  private func askLumi(_ q: String) {
    ui.clearSearch()
    Task {
      await ChatThreadActions.newChat(model: model)
      ChatController.shared.ask(q, model)
    }
  }
}

// MARK: - Zeile

/// Hintergrund der Zeile: aktuell = s2 mit Akzentstrich links (wie die Seitenspalte), überfahren = s2.
struct ChatRowButtonStyle: ButtonStyle {
  var current = false
  var forceHover = false
  func makeBody(configuration: Configuration) -> some View {
    Inner(configuration: configuration, current: current, forceHover: forceHover)
  }

  private struct Inner: View {
    let configuration: Configuration
    let current: Bool
    let forceHover: Bool
    @State private var hover = false
    var body: some View {
      configuration.label
        .background(alignment: .leading) {
          ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(current || hover || forceHover ? Theme.surface2 : .clear)
            if current { Capsule().fill(Theme.accent).frame(width: 2).padding(.vertical, 8) }
          }
        }
        .onHover { hover = $0 }
    }
  }
}

struct ChatHistoryRow: View {
  let thread: ChatThread
  let current: Bool
  let meta: ChatHistoryLogic.RowMeta
  /// Neue Nachrichten im Hauptchat, während man woanders ist.
  var newDot = false
  var hover = false
  /// Großes Fenster: zweite Zeile mit dem letzten Satz (leer = einzeilig); Hermes-Chats mit dem Zeichen statt der Kapsel.
  var twoLine = false
  /// Großes Fenster ohne Vorschau: einzeilig, aber mit dem Hermes-Zeichen.
  var rail = false
  var preview = ""
  let onOpen: () -> Void
  /// Meldet die linke untere Ecke der Zeile in der Chat-Ansicht.
  let onMenu: (CGPoint) -> Void
  @Environment(\.tabySnapshot) private var snapshot
  @State private var over = false
  @State private var frame: CGRect = .zero

  /// Zweizeilig, wenn eine Vorschau da ist oder „im Vault“ unter dem Titel steht (Leiste im Fenster).
  private var twoSized: Bool { rail && (twoLine || thread.savedPath != nil) }
  private var showMore: Bool { over || hover }

  var body: some View {
    Button(action: onOpen) {
      VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 8) {
        if let dot = meta.dot ?? (newDot ? .accent : nil) { RuhigDot(kind: dot) }
        HStack(spacing: 6) {
          if rail, thread.kind == .hermes { HermesMark(size: 14) }
          Text(thread.title).font(.system(size: 13, weight: current ? .semibold : .regular)).foregroundStyle(Theme.text).lineLimit(1)
          if thread.savedPath != nil, !rail {
            Text("im Vault").font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1).layoutPriority(-1)
          }
          if thread.kind == .main {
            Text(ChatHistoryLogic.mainNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).layoutPriority(-1)
          }
        }
        Spacer(minLength: 4)
        if thread.kind == .hermes, !rail { RuhigKbd(key: "Hermes") }
        if showMore {
          Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary)
            .frame(width: 24, height: 24).contentShape(Rectangle())
            .onTapGesture { onMenu(CGPoint(x: frame.minX, y: frame.maxY)) }
            .help("Mehr zu diesem Chat").accessibilityHidden(true)
        } else if !meta.text.isEmpty {
          Text(meta.text).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
        }
      }
      if rail, !preview.isEmpty || thread.savedPath != nil {
        Text((thread.savedPath != nil ? "im Vault · " : "") + preview).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.tail)
      }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, twoSized ? 7 : 0)
      .frame(minHeight: twoSized ? 52 : 34, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(ChatRowButtonStyle(current: current, forceHover: hover))
    .padding(.horizontal, -10)
    .onHover { over = $0 }
    .background(GeometryReader { g in Color.clear.onAppear { frame = g.frame(in: .named("chatRoot")) }
      .onChange(of: g.frame(in: .named("chatRoot"))) { _, f in frame = f } })
    .overlay { if !snapshot { RightClickCatcher { onMenu(CGPoint(x: frame.minX, y: frame.maxY)) } } }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(thread.title + (meta.text.isEmpty ? "" : ", " + meta.text) + (preview.isEmpty ? "" : ", " + preview))
    .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction(named: "Menü öffnen") { onMenu(CGPoint(x: frame.minX, y: frame.maxY)) }
  }
}

/// Fängt nur den Rechtsklick; Linksklick und Hover gehen durch.
struct RightClickCatcher: NSViewRepresentable {
  let action: () -> Void
  func makeNSView(context: Context) -> NSView { View(action) }
  func updateNSView(_ nsView: NSView, context: Context) { (nsView as? View)?.action = action }

  private final class View: NSView {
    var action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { NSApp.currentEvent?.type == .rightMouseDown ? super.hitTest(point) : nil }
    override func rightMouseDown(with event: NSEvent) { action() }
  }
}

/// Umbenennen in der Zeile: Feld mit Akzentring, ⏎ speichert, Esc verwirft.
struct ChatRenameField: View {
  @ObservedObject var ui: ChatHistoryUI
  let onCommit: () -> Void
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Theme.tertiary).frame(width: 16)
      if snapshot {
        Text(ui.renameText).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        TextField("", text: $ui.renameText).textFieldStyle(.plain).focused($focused)
          .onSubmit(onCommit)
          .onKeyPress(.escape) { ui.cancelRename(); return .handled }
          .accessibilityLabel("Neuer Name")
      }
      RuhigKbd(key: "⏎")
    }
    .font(.system(size: 13)).foregroundStyle(Theme.text)
    .padding(.horizontal, 10)
    .frame(height: 34)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface2))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2))
    .padding(.horizontal, -10)
    .onAppear { focused = true }
  }
}

// MARK: - Menü

/// Kleine Palette zu einem Chat (s3, Radius 14): Umbenennen, Löschen (unten, Warnfarbe) bzw. beim Hauptchat „Verlauf leeren“.
/// „In den Vault sichern“ bleibt ohne Vault und bei Notaus sichtbar (gedimmt, mit Grund); der Dialog sagt dann, was fehlt.
struct ChatMenuPalette: View {
  struct Item: Identifiable, Equatable {
    enum Kind { case rename, continueNormal, saveVault, saveFile, copy, delete, clear }
    let kind: Kind
    var saveState: ChatSaveLogic.SaveState = .ready
    var id: String { "\(kind)" }
    var title: String {
      switch kind {
      case .rename: "Umbenennen"
      case .continueNormal: "Als normalen Chat weiterführen"
      case .saveVault: "In den Vault sichern …"
      case .saveFile: "Als Datei sichern …"
      case .copy: "Als Markdown kopieren"
      case .delete: "Löschen …"
      case .clear: "Verlauf leeren"
      }
    }
    var symbol: String {
      switch kind {
      case .rename: "pencil"
      case .continueNormal: "arrow.uturn.backward"
      case .saveVault: "tray.and.arrow.down"
      case .saveFile: "square.and.arrow.down"
      case .copy: "doc.on.doc"
      case .delete, .clear: "trash"
      }
    }
    var note: String? { kind == .clear ? "mit Rückgängig" : kind == .saveVault ? saveState.note : nil }
    var dimmed: Bool { kind == .saveVault && saveState.disabled }
  }

  static func items(for t: ChatThread, saveState: ChatSaveLogic.SaveState = .ready) -> [Item] {
    let save = [Item(kind: .saveVault, saveState: saveState), Item(kind: .saveFile), Item(kind: .copy)]
    if t.kind == .main { return save + [Item(kind: .clear)] }
    let head = t.kind == .hermes ? [Item(kind: .rename), Item(kind: .continueNormal)] : [Item(kind: .rename)]
    return head + save + [Item(kind: .delete)]
  }

  let thread: ChatThread
  var saveState: ChatSaveLogic.SaveState = .ready
  let onPick: (Item.Kind) -> Void
  let onClose: () -> Void
  @State private var selected = 0
  @FocusState private var focused: Bool

  var body: some View {
    let items = Self.items(for: thread, saveState: saveState)
    VStack(alignment: .leading, spacing: 2) {
      ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
        if i > 0, item.kind == .delete || item.kind == .clear || item.kind == .saveVault { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6) }
        let danger = item.kind == .delete || item.kind == .clear
        Button { onPick(item.kind) } label: {
          HStack(spacing: 10) {
            Image(systemName: item.symbol).font(.system(size: 13)).frame(width: 16)
            Text(item.title).font(.system(size: 13))
            Spacer(minLength: 8)
            if let n = item.note { Text(n).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
          }
          .foregroundStyle(danger ? Theme.warn : Theme.text)
          .opacity(item.dimmed ? 0.55 : 1)
          .padding(.horizontal, 10).frame(height: 34)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.text.opacity(selected == i ? 0.08 : 0)))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { selected = i } }
        .accessibilityLabel(item.title)
      }
    }
    .padding(6)
    .frame(width: 280)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
    .focusable()
    .focusEffectDisabled()
    .focused($focused)
    .onAppear { focused = true }
    .onKeyPress(.downArrow) { selected = min(items.count - 1, selected + 1); return .handled }
    .onKeyPress(.upArrow) { selected = max(0, selected - 1); return .handled }
    .onKeyPress(.return) { if items.indices.contains(selected) { onPick(items[selected].kind) }; return .handled }
    .onKeyPress(.escape) { onClose(); return .handled }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Menü zu \(thread.title)")
  }
}

// MARK: - Dialog

/// Dialog als Palette (s3, Radius 14, Haarlinie): Titel, Inhalt, Fußzeile mit „Abbrechen“ und dem einen Knopf.
struct ChatDialog<Content: View>: View {
  let title: String
  var cancelTitle: String? = "Abbrechen"
  let confirmTitle: String
  var danger = true
  var enabled = true
  var busy = false
  /// Leise Zeile links in der Fußzeile (z. B. wohin gesichert wird).
  var footerNote: String?
  let onCancel: () -> Void
  let onConfirm: () -> Void
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        content()
      }
      .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
      .frame(maxWidth: .infinity, alignment: .leading)
      Rectangle().fill(Theme.hairline).frame(height: 1)
      HStack(spacing: 8) {
        if let footerNote {
          Text(footerNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 0)
        if let cancelTitle {
          Button(cancelTitle, action: onCancel).buttonStyle(PillButtonStyle(kind: .secondary))
            .keyboardShortcut(.cancelAction).disabled(busy)
        }
        Button(confirmTitle, action: onConfirm)
          .buttonStyle(PillButtonStyle(kind: danger ? .danger : .primary)).disabled(!enabled || busy)
      }
      .padding(.horizontal, 14).frame(height: 52)
    }
    .frame(maxWidth: 492)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityLabel(title)
  }
}

/// Text im Dialog: 13 pt t2, Aufzählung mit „·“.
struct ChatDialogText: View {
  let text: String
  var body: some View { Text(text).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
}

struct ChatDialogBullets: View {
  let lines: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("·").foregroundStyle(Theme.tertiary)
          Text(l).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13)).foregroundStyle(Theme.text)
      }
    }
  }
}

/// Löschen „für immer“: sagt, was weg ist und was bleibt (Bauplan O, Abschnitt 5).
struct ChatDeleteDialog: View {
  let text: ChatHistoryLogic.DeleteText
  @ObservedObject var ui: ChatHistoryUI
  let onConfirm: () -> Void

  var body: some View {
    ChatDialog(title: text.title, confirmTitle: text.confirm, enabled: ui.canConfirm, busy: ui.deleting,
               onCancel: { ui.cancelDelete() }, onConfirm: onConfirm) {
      ChatDialogText(text: text.intro)
      if !text.removes.isEmpty { ChatDialogBullets(lines: text.removes) }
      if let r = text.running {
        Text(r).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
      }
      ChatDialogText(text: text.keeps)
      if let word = text.typeWord {
        TypeToConfirm(word: word, text: $ui.typedWord)
      }
    }
  }
}

/// „Zum Bestätigen ‚löschen‘ eintippen“: das Wort muss stimmen, sonst bleibt der Knopf aus.
struct TypeToConfirm: View {
  let word: String
  @Binding var text: String
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 16)
      ZStack(alignment: .leading) {
        if text.isEmpty { Text("Zum Bestätigen „\(word)“ eintippen").foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false) }
        if snapshot { Text(text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
        else { TextField("", text: $text).textFieldStyle(.plain).accessibilityLabel("Zum Bestätigen „\(word)“ eintippen") }
      }
      .font(.system(size: 13)).foregroundStyle(Theme.text)
    }
    .padding(.horizontal, 14).frame(height: 40)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    .padding(.top, 4)
  }
}

/// Nach dem Löschen: was Lumi nicht erreichen konnte (Sicherungen, alte Dateien, Vault).
struct ChatResultDialog: View {
  let result: ChatDeleteResult
  let onClose: () -> Void
  var body: some View {
    ChatDialog(title: result.title, cancelTitle: nil, confirmTitle: "Verstanden", danger: false, onCancel: onClose, onConfirm: onClose) {
      ChatDialogText(text: "Der Chat ist gelöscht. Das solltest du dazu wissen:")
      ChatDialogBullets(lines: result.lines)
    }
  }
}

/// Zweite Meeting-Sitzung, während Vorschläge offen sind.
struct MeetingReplaceDialog: View {
  let request: MeetingChatSession.ReplaceRequest
  let onKeep: () -> Void
  let onReplace: () -> Void
  var body: some View {
    ChatDialog(title: "Vorschläge zu „\(ChatHistoryLogic.shortTitle(request.openTitle, limit: 40))“ sind noch offen – verwerfen?",
               cancelTitle: "Behalten", confirmTitle: "Verwerfen und neu beginnen", danger: false,
               onCancel: onKeep, onConfirm: onReplace) {
      ChatDialogText(text: "Es gibt nur eine Meeting-Sitzung zur Zeit. Verwirfst du die alten Vorschläge, wird nichts angelegt; das Meeting bleibt dort, wo du es wieder aufnehmen kannst.")
    }
  }
}

/// Dunkelt den Chat hinter einem Dialog ab; ein Klick daneben schließt wie „Abbrechen“.
struct ChatScrim: View {
  let onTap: () -> Void
  var body: some View {
    Color.black.opacity(0.45).contentShape(Rectangle()).onTapGesture(perform: onTap).accessibilityHidden(true)
  }
}

// MARK: - Warteschlange

/// „Wird gesendet, sobald Lumi in ‚X‘ fertig ist · Dort abbrechen · Hingehen“: ruhige Zeile über der Eingabe.
struct ChatWaitLine: View {
  let text: String
  let onCancelThere: (() -> Void)?
  let onGo: () -> Void
  var body: some View {
    HStack(spacing: 6) {
      RuhigDot(kind: .accent)
      Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
      if let onCancelThere { Button("Dort abbrechen", action: onCancelThere).buttonStyle(RuhigLinkStyle()) }
      Button("Hingehen", action: onGo).buttonStyle(RuhigLinkStyle(muted: true))
      Spacer(minLength: 0)
    }
    .padding(.leading, 14)
    .accessibilityElement(children: .contain)
  }
}

/// Toast nach „Als normalen Chat weiterführen“: ein Satz und „Rückgängig“ (macht den Chat wieder zum Hermes-Chat).
struct HermesBackToast: View {
  var onUndo: () -> Void = {}
  var onClose: () -> Void = {}

  var body: some View {
    HStack(spacing: 10) {
      Text(ChatHermesLogic.backToastText).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
      Button("Rückgängig", action: onUndo).buttonStyle(RuhigLinkStyle(muted: true))
        .help("Macht den Chat wieder zu einem Hermes-Chat")
      Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
        .buttonStyle(RoundIconButtonStyle(size: 20)).accessibilityLabel("Hinweis schließen")
    }
    .padding(.vertical, 6).padding(.leading, 14).padding(.trailing, 6)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.5), radius: 16, y: 12)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(ChatHermesLogic.backToastText)
  }
}
