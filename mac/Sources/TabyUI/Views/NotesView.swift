// Reiter "Notizen": anlegen (Titel, Inhalt klappt auf), Karten mit Titel und
// Vorschau, antippen zum Aufklappen. Aufgeklappt: Lese-Ansicht mit anklickbaren
// Checkboxen ("- [ ]…"), "Bearbeiten" wechselt in den Editor.
// Im eigenen Fenster (DetachedNotesView) füllen Liste und Editor die Fensterfläche.
import SwiftUI
import TabyCore

extension EnvironmentValues {
  /// true im eigenen Werkzeugfenster: Notizen nutzen die volle Höhe statt der Insel-Deckel.
  var tabyDetached: Bool {
    get { self[TabyDetachedKey.self] }
    set { self[TabyDetachedKey.self] = newValue }
  }
}

private struct TabyDetachedKey: EnvironmentKey {
  static let defaultValue = false
}

/// Notizen im eigenen Fenster (ToolWindow): füllt Breite und Höhe der Fensterfläche.
public struct DetachedNotesView: View {
  let notes: [Note]
  let tasks: [TabyTask]
  var expanded: String?

  public init(notes: [Note], expanded: String? = nil, tasks: [TabyTask] = []) {
    self.notes = notes
    self.expanded = expanded
    self.tasks = tasks
  }

  public var body: some View {
    NotesView(notes: notes, expanded: expanded, tasks: tasks)
      .environment(\.tabyDetached, true)
      .padding(16)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}

struct NotesView: View {
  let notes: [Note]
  /// Aufgaben für Zuordnung und Meta; ohne Liste bleiben Meta und Menü leer.
  let tasks: [TabyTask]
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyDetached) private var detached
  @Environment(\.tabyPageWidth) private var pageWidth
  @Environment(\.tabyNow) private var nowEnv
  @State private var title = ""
  @State private var content = ""
  @State private var composing = false
  /// Ausdrücklich gewählte Notiz; ohne Wahl zeigt die breite Ansicht die erste.
  @State private var selected: String?
  /// Notiz im Bearbeiten-Modus (Doppelklick oder „Bearbeiten“).
  @State private var editingId: String?
  @State private var error: String?
  /// Gewählte Kennzeichen der Filterleiste (alle müssen passen).
  @State private var tagFilter: [String] = []
  /// Ansicht „Lumi · Obsidian · Gedächtnis“; die beiden letzten gibt es nur mit verbundenem Vault.
  @State private var mode: NotesMode
  /// Feste Vault-Daten für Snapshots.
  private let vaultPreview: VaultViewPreview?

  init(notes: [Note], expanded: String? = nil, composing: Bool = false, tasks: [TabyTask] = [],
       startEditing: Bool = false, mode: NotesMode = .lumi, vaultPreview: VaultViewPreview? = nil) {
    self.notes = notes
    _mode = State(initialValue: mode)
    self.vaultPreview = vaultPreview
    self.tasks = tasks
    _selected = State(initialValue: expanded)
    _editingId = State(initialValue: startEditing ? expanded : nil)
    _composing = State(initialValue: composing)
  }

  private var noteTagNames: [String] { TagLogic.allTags(tasks: [], notes: notes).map(\.name) }
  private var shownNotes: [Note] { notes.filter { TagLogic.matches($0.tags, selected: tagFilter) } }
  private var knownTags: [String] { TagLogic.allTags(tasks: tasks, notes: notes).map(\.name) }
  private var narrow: Bool { !detached && ListDetailLayout.isNarrow(pageWidth) }
  private var today: String { NowResolver.today(nowEnv) }

  var body: some View {
    if ObsidianLogic.isConnected(model.state) {
      let current = NotesMode.effective(mode, connected: true)
      VStack(alignment: .leading, spacing: 12) {
        modeBar(current)
        switch current {
        case .lumi: lumiBody
        case .obsidian: NotesObsidianView(preview: vaultPreview)
        case .memory: NotesMemoryView(preview: vaultPreview)
        }
      }
      // Lumi zeigt eine Obsidian-Notiz: auf die Obsidian-Ansicht schalten, sie liest den Pfad selbst.
      .onAppear { if model.focusedVaultPath != nil { mode = .obsidian } }
      .onChange(of: model.focusedVaultPath) { _, p in if p != nil { mode = .obsidian } }
    } else {
      lumiBody
    }
  }

  /// Umschalter „Lumi · Obsidian · Gedächtnis“ (Segment), rechts die Notizenzahl des Vaults.
  private func modeBar(_ current: NotesMode) -> some View {
    HStack(spacing: 10) {
      QuietSegment(items: NotesMode.allCases.map { (id: $0, title: $0.title) }, selection: $mode)
      Spacer(minLength: 0)
      if current == .obsidian, let n = model.state?.vaultNoteCount, n > 0 { RuhigMeta(text: ObsidianLogic.noteCountText(n)) }
    }
  }

  /// „Obsidian verbinden“: Ordnerwahl, dann als Vault speichern.
  private func connectVault() {
    guard let url = VaultFolderPanel.pick(vault: NSHomeDirectory(), prompt: "Als Vault verbinden") else { return }
    Task {
      _ = await model.services.updateSettings(SettingsPatch(markdownVaultPath: url.path), apiKey: nil)
      await model.refresh()
    }
  }

  @ViewBuilder private var lumiBody: some View {
    let shown = shownNotes
    let sel = ListDetailLayout.effective(selected: selected, ids: shown.map(\.id), narrow: narrow)
    ScrollViewReader { proxy in
      ListDetail(selection: sel, backTitle: "Notizen", onBack: {
        withAnimation(Theme.spring) { selected = nil; editingId = nil }
      }, list: { listColumn(shown, sel) }, detail: { detailColumn(sel) })
        .animation(Theme.spring, value: notes)
        .animation(Theme.spring, value: composing)
        .onAppear { focus(proxy) }
        .onChange(of: model.focusedNoteId) { _, _ in focus(proxy) }
        .onChange(of: noteTagNames) { _, names in tagFilter = tagFilter.filter { names.contains($0) } }
    }
  }

  /// Von außen gewählte Notiz (z. B. aus einer Aufgabe): wählen und in den Blick holen. Liegt sie hinter dem Filter, fällt er weg.
  private func focus(_ proxy: ScrollViewProxy) {
    guard let id = model.focusedNoteId else { return }
    model.focusedNoteId = nil
    guard let note = notes.first(where: { $0.id == id }) else { return }
    if !TagLogic.matches(note.tags, selected: tagFilter) { tagFilter = [] }
    withAnimation(Theme.spring) { selected = id }
    DispatchQueue.main.async { withAnimation(Theme.spring) { proxy.scrollTo(id, anchor: .top) } }
  }

  // MARK: Liste

  private func listColumn(_ shown: [Note], _ sel: String?) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      composer
      if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.red) }
      if !noteTagNames.isEmpty { tagLinks }
      ListScroll {
        VStack(alignment: .leading, spacing: 2) {
          if notes.isEmpty {
            Text("Noch keine Notizen. Schreib oben einen Titel.")
              .font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.horizontal, 12)
          } else if shown.isEmpty {
            Text("Keine Treffer. Wähle „Alle“ oder entferne ein Kennzeichen.")
              .font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.horizontal, 12)
          }
          ForEach(shown) { n in
            ListRow(title: n.title, time: MessagesLogic.timeLabel(n.updatedAt, today: today),
                    preview: rowPreview(n), selected: sel == n.id, accessibilityValue: "Notiz") {
              withAnimation(Theme.spring) { selected = n.id; if editingId != n.id { editingId = nil } }
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded {
              withAnimation(Theme.spring) { selected = n.id; editingId = n.id }
            })
            .contextMenu { noteMenu(n) }
            // Tastatur und VoiceOver: Löschen auch ohne Rechtsklick (das „···“ steht in der geöffneten Notiz).
            .accessibilityAction(named: "Notiz löschen") { Task { _ = await ViewActions.deleteNote(model, id: n.id) } }
            .id(n.id)
          }
          if !ObsidianLogic.isConnected(model.state) {
            RuhigRow {
              Text("Obsidian-Notizen hier sehen und Lumi ein Gedächtnis geben")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
              Button("Obsidian verbinden", action: connectVault).buttonStyle(RuhigLinkStyle())
            }
            .padding(.top, 10)
          }
        }
      }
      if let label = model.undoBannerLabel, ViewSupportLogic.undoVisible(label) {
        UndoBanner(label: label).transition(.opacity)
      }
    }
  }

  /// Vorschauzeile: Inhalt einzeilig (Checkboxen als ☐/☑), am Ende die Kennzeichen als „#tag“.
  private func rowPreview(_ n: Note) -> String {
    let text = NoteCheckboxes.lines(n.content).map { line in
      line.kind == .checkbox ? (line.checked ? "☑ " : "☐ ") + line.text
        : line.kind == .attachment ? "📎 " + line.text : line.text
    }.filter { !$0.isEmpty }.joined(separator: " ")
    let tags = n.tags.map { "#\($0)" }.joined(separator: " ")
    return [text, tags].filter { !$0.isEmpty }.joined(separator: "  ")
  }

  @ViewBuilder private func noteMenu(_ n: Note) -> some View {
    if !detached, let detach = model.onDetach { Button("Groß öffnen") { detach(.notes) } }
    if ObsidianLogic.isConnected(model.state) {
      Button("In Obsidian ablegen") {
        Task { await ObsidianActions.saveNote(model, title: n.title, content: n.content) }
      }
    }
    Button("Notiz löschen", role: .destructive) { Task { _ = await ViewActions.deleteNote(model, id: n.id) } }
  }

  /// Kennzeichen-Filter: waagerechte Zeile aus Textknöpfen, aktiv Akzent und 600.
  private var tagLinks: some View {
    let row = HStack(spacing: 2) {
      QuietPill(text: "Alle", selected: tagFilter.isEmpty) { tagFilter = [] }
      ForEach(noteTagNames, id: \.self) { n in
        let on = tagFilter.contains(n)
        QuietPill(text: "#\(n)", selected: on) { tagFilter = on ? tagFilter.filter { $0 != n } : tagFilter + [n] }
          .accessibilityLabel("Kennzeichen \(n)")
      }
    }
    return Group {
      if snapshotMode { row } else { ScrollView(.horizontal, showsIndicators: false) { row } }
    }
    .frame(height: 24)
    .padding(.horizontal, -6)
  }

  @Environment(\.tabySnapshot) private var snapshotMode

  private var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      QuietField(symbol: "plus", placeholder: "Neue Notiz …", text: $title, onSubmit: add) {
        QuietIconButton(symbol: composing ? "chevron.up" : "text.alignleft", label: "Text hinzufügen", size: 28) {
          withAnimation(Theme.spring) { composing.toggle() }
        }
      }
      if composing {
        TextArea(placeholder: "Inhalt (optional)", text: $content, minHeight: 64)
          .frame(maxHeight: detached ? 200 : 90)
          .transition(.move(edge: .top).combined(with: .opacity))
        // Sichtbarer Speichern-Knopf direkt unter dem Textfeld (⌘⏎), egal wie lang der Text ist.
        if composing {
          HStack {
            Spacer(minLength: 0)
            Button("Sichern", action: add).buttonStyle(DetailButtonStyle(kind: .primary))
              .keyboardShortcut(.return, modifiers: .command)
              .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
              .help("Notiz sichern (⌘⏎)")
          }
        }
      }
    }
  }

  private func add() {
    guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    let t = title, c = content
    Task {
      error = await ViewActions.addNote(model, title: t, content: c)
      if error == nil {
        title = ""
        content = ""
        withAnimation(Theme.spring) { composing = false }
      }
    }
  }

  // MARK: Detail

  @ViewBuilder private func detailColumn(_ sel: String?) -> some View {
    if let id = sel, let note = notes.first(where: { $0.id == id }) {
      NoteDetail(note: note, tasks: tasks, knownTags: knownTags, today: today,
                 editing: Binding(get: { editingId == id }, set: { editingId = $0 ? id : nil }))
        .detailRise(key: id)
    } else {
      Color.clear
    }
  }
}

/// Detail einer Notiz: Titel, Meta, Lese-Ansicht mit Checkboxen oder Editor, Knöpfe darunter.
struct NoteDetail: View {
  let note: Note
  let tasks: [TabyTask]
  let knownTags: [String]
  let today: String
  @Binding var editing: Bool
  @EnvironmentObject private var model: AppModel
  @State private var title: String
  @State private var content: String
  @State private var assignOpen = false
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.tabyDetached) private var detached

  init(note: Note, tasks: [TabyTask] = [], knownTags: [String] = [], today: String = "", editing: Binding<Bool>) {
    self.note = note
    self.tasks = tasks
    self.knownTags = knownTags
    self.today = today
    _editing = editing
    _title = State(initialValue: note.title)
    _content = State(initialValue: note.content)
  }

  private var dirty: Bool { title != note.title || content != note.content }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      heading
      if editing {
        TagEditor(tags: note.tags, known: knownTags, onChange: setTags)
      }
      if let id = note.taskId, let task = tasks.first(where: { $0.id == id }) { NoteTaskStatusBar(task: task) }
      if editing {
        NoteTextEditor(text: $content, fills: true).frame(maxHeight: .infinity, alignment: .top)
        editStatus
      } else {
        ListScroll {
          VStack(alignment: .leading, spacing: 18) {
            NoteChecklist(content: content, large: false, onToggle: toggle).frame(maxWidth: 440, alignment: .leading)
            buttons
          }
        }
      }
      if editing { buttons }
    }
    .onChange(of: note) { _, n in if !editing { title = n.title; content = n.content } }
  }

  @ViewBuilder private var heading: some View {
    if editing && !snapshot {
      TextField("", text: $title).textFieldStyle(.plain)
        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
    } else if editing {
      Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
    } else {
      let linked = TaskNotesLogic.taskTitle(for: note, in: tasks)
      let tags = note.tags.map { "#\($0)" }.joined(separator: " ")
      let meta = (["Zuletzt bearbeitet \(MessagesLogic.timeLabel(note.updatedAt, today: today))"]
        + [tags, linked.map { "Aufgabe: \($0)" } ?? ""].filter { !$0.isEmpty }).joined(separator: " · ")
      DetailHeading(title: title, meta: meta)
    }
  }

  private func setTags(_ tags: [String]) { Task { _ = await ViewActions.setNoteTags(model, id: note.id, tags: tags) } }

  private var editStatus: some View {
    let s = NoteFormatting.stats(content)
    return HStack(spacing: 6) {
      Text(NoteFormatting.saveLabel(dirty: dirty)).foregroundStyle(dirty ? Theme.orange : Theme.tertiary)
      Spacer(minLength: 4)
      Text("\(s.words) Wörter · \(s.chars) Zeichen").foregroundStyle(Theme.tertiary)
    }
    .font(.system(size: 11))
    .accessibilityElement(children: .combine)
  }

  private var buttons: some View {
    HStack(spacing: 8) {
      if editing {
        Button { content = NoteCheckboxes.appendCheckbox(to: content) } label: { Image(systemName: "checklist") }
          .help("Checkbox einfügen").accessibilityLabel("Checkbox einfügen")
          .buttonStyle(DetailButtonStyle(kind: .link))
          .keyboardShortcut("c", modifiers: [.command, .shift])
        Button(action: attachFile) { Image(systemName: "paperclip") }
          .help("Dokument anhängen").accessibilityLabel("Dokument anhängen")
          .buttonStyle(DetailButtonStyle(kind: .link))
        Button { assignOpen = true } label: { Label("Aufgabe zuordnen", systemImage: "link").labelStyle(.iconOnly) }
          .help("Aufgabe zuordnen")
          .buttonStyle(DetailButtonStyle(kind: .link))
          .fixedSize()
          .popover(isPresented: $assignOpen, arrowEdge: .bottom) {
            NoteTaskPicker(tasks: tasks, current: note.taskId) { id in
              assignOpen = false
              Task { _ = await ViewActions.setNoteTask(model, id: note.id, taskId: id) }
            }
          }
        Spacer(minLength: 0)
        Button("Abbrechen") { title = note.title; content = note.content; editing = false }
          .buttonStyle(DetailButtonStyle(kind: .link)).fixedSize()
        Button("Sichern", action: save)
          .buttonStyle(DetailButtonStyle(kind: .primary))
          .keyboardShortcut("s", modifiers: .command)
          .disabled(!dirty)
          .background {
            // ⌘⏎ sichert ebenfalls, auch mitten im Text.
            Button("", action: save).keyboardShortcut(.return, modifiers: .command)
              .disabled(!dirty).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
          }
      } else {
        Button("Bearbeiten") { editing = true }.buttonStyle(DetailButtonStyle(kind: .secondary))
        moreMenu
        Spacer(minLength: 0)
      }
    }
  }

  /// „···“: Groß öffnen und Obsidian. In Snapshots rendert ein Menü mit Verbotssymbol; dort ein schlichtes Symbol.
  @ViewBuilder private var moreMenu: some View {
    let icon = Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
      .frame(width: 28, height: 28).background(Circle().fill(Theme.surface2))
    if snapshot {
      icon
    } else {
      Menu {
        if !detached, let detach = model.onDetach { Button("Groß öffnen") { detach(.notes) } }
        Button("Löschen", role: .destructive) { Task { _ = await ViewActions.deleteNote(model, id: note.id) } }
        if ObsidianLogic.isConnected(model.state) {
          Button("In Obsidian ablegen") {
            Task { await ObsidianActions.saveNote(model, title: note.title, content: note.content) }
          }
        }
      } label: { icon }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Weitere Aktionen").accessibilityLabel("Weitere Aktionen")
    }
  }

  private func attachFile() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.prompt = "Anhängen"
    guard panel.runModal() == .OK else { return }
    for url in panel.urls { content = NoteCheckboxes.appendAttachment(url, to: content) }
  }

  private func save() {
    let t = title, c = content
    Task {
      let error = await ViewActions.updateNote(model, id: note.id, title: t, content: c)
      if error == nil { editing = false }
    }
  }

  /// Checkbox in der Lese-Ansicht umschalten und sofort speichern.
  private func toggle(_ line: Int) {
    let next = NoteCheckboxes.toggleCheckbox(in: content, line: line)
    guard next != content else { return }
    content = next
    let t = title
    Task { _ = await ViewActions.updateNote(model, id: note.id, title: t, content: next) }
  }
}
