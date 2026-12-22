// Seite „Aufgaben“: die Kategorien für Aufgaben und Ordner. Änderungen gehen über das Formular der
// Einstellungen und werden automatisch gespeichert (wie die anderen Karten).
import SwiftUI
import TabyCore

struct TaskCategoriesCard: View {
  @Binding var categories: [TaskCategoryDef]
  @State private var adding = false
  @State private var newName = ""
  @State private var newSymbol = "tag.fill"
  @State private var renaming: String?
  @State private var renameDraft = ""
  @State private var error: String?
  /// Bereich, dessen Farbwahl offen ist.
  @State private var paletteFor: String?

  init(categories: Binding<[TaskCategoryDef]>, paletteOpen: String? = nil) {
    _categories = categories
    _paletteFor = State(initialValue: paletteOpen)
  }

  @EnvironmentObject private var model: AppModel

  private var builtInIds: Set<String> { Set(TaskCategoryDef.builtIn.map(\.id)) }
  /// Notion-Zugänge aus dem gespeicherten Stand (für den Schutz beim Löschen und den Hinweis).
  private var notionAccounts: [NotionAccount] { model.state?.settings.notionAccounts ?? [] }

  /// „Notion: Geschäftlich“ bzw. „kein Notion“ für die Kategorie.
  private func notionText(_ categoryId: String) -> String {
    let names = (model.state?.settings.notionAccounts ?? []).filter { $0.categoryId == categoryId }.map(\.name)
    return names.isEmpty ? "kein Notion" : "Notion: " + names.joined(separator: ", ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "tag", title: "Kategorien",
                    info: "Arbeit und Privat bleiben immer vorn und lassen sich nur umbenennen. Eigene Kategorien kannst du "
        + "sortieren, umbenennen und löschen. Aufgaben und Ordner behalten ihre Kategorie, auch wenn sie gelöscht wird; "
        + "dann zählen sie als ohne Kategorie. Höchstens \(TaskCategoryRules.maxCount) Kategorien. Jede Kategorie ist auch ein Bereich "
        + "im Umschalter von Heute: Tippe auf den Punkt, um die Farbe zu wählen; ⌥1 bis ⌥9 wählt den Bereich direkt.")
      VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(categories.enumerated()), id: \.element.id) { i, def in
          row(i, def)
        }
        // Zugang mit fehlender Kategorie: seine Aufgaben zählen als „ohne Kategorie“.
        ForEach(TaskCategoryLogic.accountsWithoutCategory(notionAccounts, defs: categories), id: \.id) { account in
          Banner(symbol: "exclamationmark.triangle",
                 text: "Notion-Zugang „\(account.name)“: Kategorie fehlt, seine Aufgaben zählen als ohne Kategorie.")
        }
      }
      if adding {
        addForm
      } else {
        Button { adding = true; error = nil } label: { Label("Kategorie", systemImage: "plus") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          .disabled(categories.count >= TaskCategoryRules.maxCount)
      }
      if let error {
        Banner(symbol: "exclamationmark.triangle.fill", text: error)
      }
    }
    .tabyCard()
  }

  /// Farbwahl: sechs feste Plätze; die Farbe steht in Heute immer mit dem Namen des Bereichs.
  @ViewBuilder private func palette(_ def: TaskCategoryDef) -> some View {
    HStack(spacing: 6) {
      ForEach(Array(AreaPalette.slots.enumerated()), id: \.offset) { slot, info in
        Button {
          var list = categories
          TaskCategoryLogic.setColor(def.id, slot: slot, in: &list)
          categories = list
          paletteFor = nil
        } label: {
          ZStack {
            Circle().fill(Theme.area(slot)).frame(width: 14, height: 14)
            if def.colorSlot == slot { Circle().strokeBorder(Theme.text, lineWidth: 1.5).frame(width: 20, height: 20) }
          }
          .frame(width: 24, height: 24).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(info.name)
        .accessibilityLabel("Farbe \(info.name)")
        .accessibilityAddTraits(def.colorSlot == slot ? .isSelected : [])
      }
      Text(AreaPalette.slot(def.colorSlot).name).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.leading, 4)
    }
    .padding(.leading, 26)
  }

  @ViewBuilder private func row(_ i: Int, _ def: TaskCategoryDef) -> some View {
    let custom = !builtInIds.contains(def.id)
    VStack(alignment: .leading, spacing: 4) {
      rowContent(i, def, custom: custom)
      if paletteFor == def.id { palette(def) }
    }
  }

  @ViewBuilder private func rowContent(_ i: Int, _ def: TaskCategoryDef, custom: Bool) -> some View {
    HStack(spacing: 8) {
      Button { paletteFor = paletteFor == def.id ? nil : def.id } label: {
        AreaDot(slot: def.colorSlot, size: 12).frame(width: 18, height: 22).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Farbe: \(AreaPalette.slot(def.colorSlot).name)")
      .accessibilityLabel("Farbe von \(def.name): \(AreaPalette.slot(def.colorSlot).name)")
      Image(systemName: def.symbol).font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 18)
      if renaming == def.id {
        RuhigField(placeholder: "Name", text: $renameDraft, icon: "pencil", showsReturn: false, onSubmit: { rename(def) }) { EmptyView() }
          .onExitCommand { renaming = nil }
          .accessibilityLabel("Kategorie umbenennen")
        Button("Speichern") { rename(def) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      } else {
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 6) {
            Text(def.name).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
            Text(def.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.tertiary).lineLimit(1)
            if i < 9 { Text("⌥\(i + 1)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
              .help("Kürzel in Heute: Bereich direkt wählen") }
          }
          // Welche Notion-Zugänge zu dieser Kategorie gehören (nur Anzeige); die Einrichtung liegt unter Verbindungen.
          HStack(spacing: 6) {
            Text(notionText(def.id)).font(.system(size: 10)).foregroundStyle(Theme.tertiary).lineLimit(1)
            Button { SettingsEntry.show(.connections) } label: {
              Text("Zugang einrichten").font(.system(size: 11)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
          }
        }
        Spacer(minLength: 0)
        if custom {
          Button { move(def.id, up: true) } label: { Image(systemName: "chevron.up") }
            .buttonStyle(RoundIconButtonStyle(size: 22))
            .disabled(i <= TaskCategoryDef.builtIn.count)
            .help("Nach oben")
            .accessibilityLabel("Nach oben")
          Button { move(def.id, up: false) } label: { Image(systemName: "chevron.down") }
            .buttonStyle(RoundIconButtonStyle(size: 22))
            .disabled(i + 1 >= categories.count)
            .help("Nach unten")
            .accessibilityLabel("Nach unten")
        }
        Button { renameDraft = def.name; renaming = def.id; error = nil } label: { Image(systemName: "pencil") }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .help("Umbenennen")
          .accessibilityLabel("Umbenennen")
        if custom {
          Button { delete(def.id) } label: { Image(systemName: "trash") }
            .buttonStyle(RoundIconButtonStyle(size: 22, tint: Theme.warn.opacity(0.8)))
            .help("Löschen")
            .accessibilityLabel("Löschen")
        }
      }
    }
    .padding(.vertical, 2)
  }

  private var addForm: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        RuhigField(placeholder: "Name, z. B. Sport", text: $newName, icon: "tag", showsReturn: false, onSubmit: add) { EmptyView() }
          .onExitCommand { adding = false; newName = ""; error = nil }
          .accessibilityLabel("Name der neuen Kategorie")
        Button("Anlegen", action: add)
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        Button("Abbrechen") { adding = false; newName = ""; error = nil }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
      WrapLayout(spacing: 4) {
        ForEach(TaskCategoryLogic.symbols, id: \.self) { s in
          Button { newSymbol = s } label: { Image(systemName: s).font(.system(size: 11)) }
            .buttonStyle(RoundIconButtonStyle(size: 22, filled: newSymbol == s))
            .accessibilityLabel("Symbol \(s)")
        }
      }
    }
  }

  private func add() {
    var list = categories
    if let err = TaskCategoryLogic.add(name: newName, symbol: newSymbol, to: &list) { error = err; return }
    categories = list
    adding = false
    newName = ""
    newSymbol = "tag.fill"
    error = nil
  }

  private func rename(_ def: TaskCategoryDef) {
    var list = categories
    if let err = TaskCategoryLogic.rename(def.id, to: renameDraft, in: &list) { error = err; return }
    categories = list
    renaming = nil
    error = nil
  }

  private func move(_ id: String, up: Bool) {
    var list = categories
    TaskCategoryLogic.move(id, up: up, in: &list)
    categories = list
  }

  private func delete(_ id: String) {
    var list = categories
    if let err = TaskCategoryLogic.delete(id, in: &list, notionAccounts: notionAccounts) { error = err; return }
    categories = list
    error = nil
  }
}
