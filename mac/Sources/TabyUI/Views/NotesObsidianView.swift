// Notizen, Reiter „Obsidian“: Notizen aus dem Notizen-Ordner des Vaults suchen und lesen; „Neue Notiz“ und „Anhängen“
// schreiben nur in den Lumi-Ordner (mit Nachfrage, außer „Lumi darf Notizen ohne Nachfrage ablegen“ ist an).
import SwiftUI
import TabyCore

/// Feste Daten für Vorschauen und Snapshots; ohne sie lädt die Ansicht über `services`.
struct VaultViewPreview {
  var entries: [VaultEntry]
  var selectedPath: String?
  var text: String?
  var appendOpen = false
  var deleteOpen = false
  var deleteError: String?
}

/// Ein Ablege-Wunsch, der auf die Bestätigung wartet.
private struct PendingSave: Equatable {
  var title: String
  var content: String
  var append: Bool
}

struct NotesObsidianView: View {
  var preview: VaultViewPreview?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyDetached) private var detached
  @Environment(\.tabyPageWidth) private var pageWidth
  @Environment(\.tabyNow) private var nowEnv
  @State private var entries: [VaultEntry] = []
  @State private var loaded = false
  @State private var query = ""
  @State private var selected: String?
  @State private var text: String?
  @State private var readError: String?
  @State private var newTitle = ""
  @State private var newContent = ""
  @State private var composing = false
  @State private var appendOpen = false
  @State private var appendText = ""
  @State private var pending: PendingSave?
  @State private var deleting = false
  @State private var deleteBusy = false
  /// Meldung, wenn „In den Papierkorb“ scheitert: steht in der Notiz-Ansicht, nicht nur als Einblendung.
  @State private var deleteError: String?
  /// Von Lumi gezeigte Notiz, die nicht im Notizen-Ordner liegt (z. B. im Lumi-Ordner).
  @State private var pinned: VaultEntry?

  init(preview: VaultViewPreview? = nil) {
    self.preview = preview
    _entries = State(initialValue: preview?.entries ?? [])
    _loaded = State(initialValue: preview != nil)
    _selected = State(initialValue: preview?.selectedPath)
    _text = State(initialValue: preview?.text)
    _appendOpen = State(initialValue: preview?.appendOpen ?? false)
    _deleting = State(initialValue: preview?.deleteOpen ?? false)
    _deleteError = State(initialValue: preview?.deleteError)
  }

  private var narrow: Bool { !detached && ListDetailLayout.isNarrow(pageWidth) }
  private var today: String { NowResolver.today(nowEnv) }
  private var autoSave: Bool { model.state?.settings.vaultAutoSave ?? false }
  private var allEntries: [VaultEntry] {
    guard let pinned, !entries.contains(where: { $0.path == pinned.path }) else { return entries }
    return [pinned] + entries
  }
  private var shown: [VaultEntry] { VaultMemoryLogic.filter(allEntries, query: query) }

  var body: some View {
    let sel = ListDetailLayout.effective(selected: selected, ids: shown.map(\.path), narrow: narrow)
    ListDetail(selection: sel, backTitle: "Obsidian", onBack: {
      withAnimation(Theme.spring) { selected = nil; text = nil }
    }, list: { listColumn(sel) }, detail: { detailColumn(sel) })
      .task { await load() }
      .onAppear { applyFocus() }
      .onChange(of: model.focusedVaultPath) { _, _ in applyFocus() }
      .task(id: sel) { await read(sel); if preview == nil { deleting = false; deleteError = nil } }
      .confirmationDialog("In Obsidian ablegen?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                          titleVisibility: .visible, presenting: pending) { p in
        Button(p.append ? "Anhängen" : "Ablegen") { Task { await run(p) } }
        Button("Abbrechen", role: .cancel) {}
      } message: { p in
        Text("Lumi legt „\(p.title)“ im Lumi-Ordner „\(ObsidianActions.folder(model))“ ab. Die Notizen im Notizen-Ordner bleiben unverändert.")
      }
  }

  // MARK: Laden

  private func load() async {
    guard preview == nil else { return }
    entries = await model.services.vaultEntries(.notes)
    loaded = true
  }

  /// Von außen gezeigte Notiz („Zeig mir …“): wählen, den Wert danach zurücksetzen.
  private func applyFocus() {
    guard let path = model.focusedVaultPath else { return }
    model.focusedVaultPath = nil
    query = ""
    pinned = VaultEntry(path: path, title: ObsidianLogic.fileTitle(path))
    withAnimation(Theme.spring) { selected = path; appendOpen = false }
  }

  private func read(_ path: String?) async {
    guard preview == nil else { return }
    readError = nil
    guard let path else { text = nil; return }
    let r = await model.services.readVaultEntry(path: path)
    if let e = r.errorMessage { text = nil; readError = e } else { text = r.value }
  }

  // MARK: Liste

  private func listColumn(_ sel: String?) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      composer
      RuhigField(placeholder: "In Obsidian suchen …", text: $query, icon: "magnifyingglass", showsReturn: false)
      ListScroll {
        VStack(alignment: .leading, spacing: 2) {
          if loaded && entries.isEmpty {
            Text("Keine Notizen im Notizen-Ordner.")
              .font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.horizontal, 12)
          } else if loaded && shown.isEmpty {
            Text("Keine Treffer.").font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.horizontal, 12)
          }
          ForEach(shown) { e in
            ListRow(title: VaultMemoryLogic.title(e), time: e.modifiedAt.map { MessagesLogic.timeLabel($0, today: today) } ?? "",
                    preview: e.snippet, selected: sel == e.path, accessibilityValue: "Obsidian-Notiz") {
              withAnimation(Theme.spring) { selected = e.path; appendOpen = false }
            }
          }
        }
      }
    }
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      QuietField(symbol: "plus", placeholder: "Neue Notiz …", text: $newTitle, onSubmit: add) {
        QuietIconButton(symbol: composing ? "chevron.up" : "text.alignleft", label: "Text hinzufügen", size: 28) {
          withAnimation(Theme.spring) { composing.toggle() }
        }
      }
      if composing {
        TextArea(placeholder: "Inhalt (optional)", text: $newContent, minHeight: 64)
          .frame(maxHeight: 90)
          .transition(.move(edge: .top).combined(with: .opacity))
        if composing {
          HStack {
            Spacer(minLength: 0)
            Button("Ablegen", action: add).buttonStyle(DetailButtonStyle(kind: .primary))
              .keyboardShortcut(.return, modifiers: .command)
              .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
              .help("Notiz in Obsidian ablegen (⌘⏎)")
          }
        }
      }
    }
  }

  private func add() {
    let t = newTitle.trimmingCharacters(in: .whitespaces)
    guard !t.isEmpty else { return }
    request(PendingSave(title: t, content: newContent, append: false))
  }

  // MARK: Detail

  @ViewBuilder private func detailColumn(_ sel: String?) -> some View {
    if let sel, let e = entries.first(where: { $0.path == sel }) {
      VStack(alignment: .leading, spacing: 10) {
        DetailHeading(title: VaultMemoryLogic.title(e), meta: meta(e))
        ListScroll {
          VStack(alignment: .leading, spacing: 18) {
            if let readError {
              Banner(symbol: "exclamationmark.circle.fill", text: readError, tint: Theme.red)
            } else if let text {
              DetailParagraphs(text: VaultMemoryLogic.readingText(text))
            }
            if let deleteError { Banner(symbol: "exclamationmark.circle.fill", text: "Nicht gelöscht: \(deleteError)", tint: Theme.red) }
            actions(e)
          }
        }
      }
      .detailRise(key: sel)
    } else {
      Color.clear
    }
  }

  private func meta(_ e: VaultEntry) -> String {
    let folder = VaultMemoryLogic.folderOf(e.path)
    let when = e.modifiedAt.map { "zuletzt geändert \(MessagesLogic.timeLabel($0, today: today))" }
    return [folder.isEmpty ? nil : folder, when].compactMap { $0 }.joined(separator: " · ")
  }

  @ViewBuilder private func actions(_ e: VaultEntry) -> some View {
    if appendOpen {
      VStack(alignment: .leading, spacing: 8) {
        TextArea(placeholder: "Text zum Anhängen", text: $appendText, minHeight: 64).frame(maxHeight: 110)
        Text("Lumi hängt den Text an die Notiz gleichen Namens im Lumi-Ordner an. Die Originalnotiz bleibt unverändert.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
          Button("Abbrechen") { appendOpen = false; appendText = "" }
            .buttonStyle(DetailButtonStyle(kind: .link)).fixedSize()
          Button("Anhängen") {
            request(PendingSave(title: VaultMemoryLogic.title(e), content: appendText, append: true))
          }
          .buttonStyle(DetailButtonStyle(kind: .primary))
          .disabled(appendText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .frame(maxWidth: 440, alignment: .leading)
    } else {
      if deleting {
        NoteDeleteConfirm(entry: e, onCancel: { withAnimation(Theme.spring) { deleting = false } },
                          onConfirm: { Task { await deleteNote(e) } })
      } else {
        HStack(spacing: 8) {
          Button("Anhängen") { withAnimation(Theme.spring) { appendOpen = true } }
            .buttonStyle(DetailButtonStyle(kind: .secondary))
          Button("Löschen") { withAnimation(Theme.spring) { deleting = true } }.buttonStyle(DetailButtonStyle(kind: .danger))
        }
      }
    }
  }

  // MARK: Ablegen

  private func request(_ p: PendingSave) {
    if autoSave { Task { await run(p) } } else { pending = p }
  }

  private func run(_ p: PendingSave) async {
    pending = nil
    let error = await ObsidianActions.saveNote(model, title: p.title, content: p.content, append: p.append)
    guard error == nil else { return }
    if p.append { appendText = ""; appendOpen = false } else { newTitle = ""; newContent = ""; composing = false }
    await load()
  }

  // MARK: Löschen

  private func deleteNote(_ e: VaultEntry) async {
    guard !deleteBusy else { return }
    deleteBusy = true
    defer { deleteBusy = false }
    deleteError = nil
    if preview == nil, let err = await ObsidianActions.deleteNote(model, path: e.path, title: VaultMemoryLogic.title(e)) {
      withAnimation(Theme.spring) { deleting = false; deleteError = err }
      return
    }
    deleting = false
    guard preview == nil else { return }
    withAnimation(Theme.spring) { selected = nil; text = nil }
    await load()
  }
}
