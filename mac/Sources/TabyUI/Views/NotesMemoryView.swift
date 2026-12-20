// Notizen, Reiter „Gedächtnis“: was Lumi über dich weiß, offen und löschbar. Erinnerungen, Skills (Titel und
// „Wann nutzen“) und Gespräche aus dem Lumi-Ordner; ein Klick öffnet die Datei zum Lesen, „Löschen“ je Eintrag.
import SwiftUI
import TabyCore

struct NotesMemoryView: View {
  var preview: VaultViewPreview?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var entries: [VaultEntry] = []
  @State private var loaded = false
  @State private var selected: String?
  @State private var text: String?
  @State private var readError: String?
  @State private var expanded: Set<MemorySection> = []
  @State private var deleting = false
  @State private var deleteBusy = false
  /// Meldung, wenn „In den Papierkorb“ scheitert: steht in der Notiz-Ansicht, nicht nur als Einblendung.
  @State private var deleteError: String?

  /// Zeilen je Abschnitt, bevor „Alle zeigen“ erscheint.
  private static let shownPerSection = 3

  init(preview: VaultViewPreview? = nil) {
    self.preview = preview
    _entries = State(initialValue: preview?.entries ?? [])
    _loaded = State(initialValue: preview != nil)
    _selected = State(initialValue: preview?.selectedPath)
    _text = State(initialValue: preview?.text)
    _deleting = State(initialValue: preview?.deleteOpen ?? false)
    _deleteError = State(initialValue: preview?.deleteError)
  }

  private var today: String { NowResolver.today(nowEnv) }

  private var memoryOn: Binding<Bool> {
    Binding(get: { model.state?.settings.vaultMemory ?? true }, set: { v in
      Task {
        _ = await model.services.updateSettings(SettingsPatch(vaultMemory: v), apiKey: nil)
        await model.refresh()
      }
    })
  }

  var body: some View {
    Group {
      if let path = selected, let e = entries.first(where: { $0.path == path }) {
        reader(e)
      } else {
        overview
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .task { await load() }
  }

  // MARK: Übersicht

  private var overview: some View {
    ListScroll {
      VStack(alignment: .leading, spacing: 4) {
        PillToggle(title: "Gedächtnis nutzen", isOn: memoryOn)
        Text("Lumi liest eine Zeile je Eintrag mit und öffnet Details nur bei Bedarf. Ordner: \(folderPath)")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        ForEach(VaultMemoryLogic.group(entries), id: \.section) { g in
          RuhigCap(text: g.section.title).padding(.top, 14)
          if g.entries.isEmpty && loaded {
            RuhigMeta(text: g.section.empty, lines: 2).padding(.vertical, 6)
          }
          let rows = expanded.contains(g.section) ? g.entries : Array(g.entries.prefix(Self.shownPerSection))
          ForEach(rows) { row($0, g.section) }
          if g.entries.count > Self.shownPerSection {
            RuhigRow {
              Text(expanded.contains(g.section) ? "" : "\(g.entries.count - Self.shownPerSection) weitere")
                .font(.system(size: 13)).foregroundStyle(Theme.tertiary)
              Spacer(minLength: 0)
              Button(expanded.contains(g.section) ? "Weniger zeigen" : "Alle zeigen") {
                withAnimation(Theme.spring) {
                  if expanded.contains(g.section) { expanded.remove(g.section) } else { expanded.insert(g.section) }
                }
              }
              .buttonStyle(RuhigLinkStyle())
            }
          }
        }
      }
    }
  }

  private var folderPath: String {
    let vault = ((model.state?.settings.markdownVaultPath ?? "") as NSString).lastPathComponent
    return "\(vault)/\(ObsidianActions.folder(model))"
  }

  private func row(_ e: VaultEntry, _ section: MemorySection) -> some View {
    RuhigRow {
      Button { open(e) } label: {
        VStack(alignment: .leading, spacing: 1) {
          Text(VaultMemoryLogic.title(e)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Text(VaultMemoryLogic.detail(e, in: section)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(VaultMemoryLogic.title(e)) lesen")
      if let at = e.modifiedAt { RuhigMeta(text: MessagesLogic.timeLabel(at, today: today)) }
      Button("Löschen") { open(e); deleting = true }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .accessibilityLabel("\(VaultMemoryLogic.title(e)) löschen")
    }
  }

  // MARK: Lesen

  private func reader(_ e: VaultEntry) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Button { withAnimation(Theme.spring) { selected = nil; text = nil; deleting = false; deleteError = nil } } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
          Text("Gedächtnis").font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(Theme.secondary).frame(height: 24).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Zurück zum Gedächtnis")
      DetailHeading(title: VaultMemoryLogic.title(e), meta: VaultMemoryLogic.folderOf(e.path))
      ListScroll {
        VStack(alignment: .leading, spacing: 18) {
          if let readError {
            Banner(symbol: "exclamationmark.circle.fill", text: readError, tint: Theme.red)
          } else if let text {
            DetailParagraphs(text: VaultMemoryLogic.readingText(text))
          }
          if let deleteError { Banner(symbol: "exclamationmark.circle.fill", text: "Nicht gelöscht: \(deleteError)", tint: Theme.red) }
          if deleting {
            NoteDeleteConfirm(entry: e, onCancel: { withAnimation(Theme.spring) { deleting = false } },
                              onConfirm: { Task { await delete(e) } })
          } else {
            Button("Löschen") { withAnimation(Theme.spring) { deleting = true } }.buttonStyle(DetailButtonStyle(kind: .danger))
          }
        }
      }
    }
    .detailRise(key: e.path)
  }

  // MARK: Laden und Löschen

  private func load() async {
    guard preview == nil else { return }
    entries = await model.services.vaultEntries(.memory)
    loaded = true
  }

  private func open(_ e: VaultEntry) {
    deleteError = nil
    withAnimation(Theme.spring) { selected = e.path }
    guard preview == nil else { return }
    Task {
      readError = nil
      text = nil
      let r = await model.services.readVaultEntry(path: e.path)
      if let err = r.errorMessage { readError = err } else { text = r.value }
    }
  }

  private func delete(_ e: VaultEntry) async {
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
