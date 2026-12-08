// Bausteine der Einstellungen: Felder, Schalter, Notion-Quellen und die Seitenleiste.
import AppKit
import SwiftUI
import TabyCore

/// Einstellungszeile: Beschriftung (13 pt) mit Hilfe-ⓘ. Standard: Bedienelement darunter (breite Felder);
/// mit `inline` steht es rechts neben der Beschriftung (Segment, Menü, Zähler).
struct FieldRow<Content: View>: View {
  let label: String
  /// Erklärung hinter dem ⓘ neben der Beschriftung (statt einer losen Hinweiszeile unter dem Feld).
  var info: String? = nil
  var inline = false
  @ViewBuilder var content: () -> Content
  var body: some View {
    if inline {
      HStack(spacing: 12) {
        labelView
        Spacer(minLength: 8)
        content()
      }
      .frame(minHeight: 38)
    } else {
      VStack(alignment: .leading, spacing: 6) {
        labelView
        content()
      }
    }
  }

  private var labelView: some View {
    HStack(spacing: 2) {
      Text(label).font(.system(size: 13)).foregroundStyle(Theme.text)
      if let info { InfoTip(text: info) }
    }
  }
}

struct SourceRow: View {
  let source: CalendarSourceConfig
  /// Tatsächliches Schreibziel (nicht nur die gespeicherte Markierung).
  var isDefault: Bool
  let health: HealthResult?
  let onEnabled: (Bool) -> Void
  let onDefault: () -> Void
  let onCheck: () -> Void

  var body: some View {
    HoverRow { _ in
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Image(systemName: source.kind.symbol)
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondary)
            .frame(width: 24, height: 24)
          VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
              Text(source.kind.germanName).font(.system(size: 13)).foregroundStyle(Theme.text)
              if isDefault { RuhigMeta(text: "Standard", dot: .accent) }
            }
            Text(SettingsLogic.sourceDetail(source)).font(.system(size: 11)).foregroundStyle(Theme.secondary)
              .lineLimit(1).truncationMode(.middle)
          }
          Spacer(minLength: 4)
          Button(action: onCheck) { Image(systemName: "stethoscope") }
            .buttonStyle(RoundIconButtonStyle(size: 24))
            .help("Prüfen")
          if !isDefault && source.kind != .ics {
            Button("Hier eintragen", action: onDefault)
              .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
              .help("Neue Termine landen künftig in diesem Kalender")
          }
          MiniSwitch(isOn: source.enabled) { onEnabled(!source.enabled) }
            .help(source.enabled ? "An" : "Aus")
        }
        if let h = health {
          HStack(spacing: 6) {
            RuhigDot(kind: h.ok ? .accent : .warn)
            Text(h.message ?? (h.ok ? "Erreichbar" : "Fehler")).font(.system(size: 12))
              .foregroundStyle(Theme.secondary)
          }
          .padding(.leading, 32)
          .transition(.opacity)
        }
      }
    }
  }
}

/// Schalter "sw": 34 × 20, Akzent wenn an.
struct MiniSwitch: View {
  let isOn: Bool
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack(alignment: isOn ? .trailing : .leading) {
        Capsule().fill(isOn ? Theme.accent : Theme.surface3).frame(width: 34, height: 20)
        Circle().fill(.white).frame(width: 16, height: 16).padding(2)
      }
      .calm(value: isOn)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(isOn ? "An" : "Aus")
  }
}

/// Vorschlagsliste der Modelle (im Snapshot nur das Symbol).
struct ModelMenu: View {
  let models: [String]
  /// Beim Öffnen der Auswahl: lädt die Modellliste (nie vorab).
  var onOpen: () -> Void = {}
  let pick: (String) -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let icon = Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
    Group {
      if snapshot {
        icon
      } else {
        Menu {
          if models.isEmpty { Text("Keine Vorschläge") }
          ForEach(models, id: \.self) { m in Button(m) { pick(m) } }
        } label: { icon }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
          .simultaneousGesture(TapGesture().onEnded { onOpen() })
      }
    }
    .padding(.trailing, 6)
    .help("Modell auswählen")
  }
}

/// Ruhige Modellzeile: aktueller Wert in t2 und Pfeil; Klick öffnet die Modellliste (im Snapshot nur der Wert).
struct ModelValueMenu: View {
  let value: String
  let placeholder: String
  let models: [String]
  var onOpen: () -> Void = {}
  let pick: (String) -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let label = HStack(spacing: 6) {
      Text(value.isEmpty ? placeholder : value).font(.system(size: 13))
        .foregroundStyle(value.isEmpty ? Theme.tertiary : Theme.secondary).lineLimit(1).truncationMode(.middle)
      Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
    }
    Group {
      if snapshot {
        label
      } else {
        // Eigene Liste statt Menü: Zeilen färben sich beim Darüberfahren in der Themenfarbe.
        Button { open = true; onOpen() } label: { label }
          .buttonStyle(.plain)
          .fixedSize()
          .popover(isPresented: $open, arrowEdge: .bottom) {
            ScrollView {
              VStack(alignment: .leading, spacing: 2) {
                if models.isEmpty {
                  Text("Lädt …").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(8)
                }
                ForEach(models, id: \.self) { m in
                  ModelOptionRow(name: m, selected: m == value) { pick(m); open = false }
                }
              }
              .padding(8)
            }
            .frame(width: 300, height: 320)
            .background(Theme.surface1)
          }
      }
    }
    .help("Modell auswählen")
    .accessibilityLabel("Modell im Chat: \(value.isEmpty ? placeholder : value)")
  }
  @State private var open = false
}

/// Eine Zeile der Modellliste: beim Darüberfahren dunkler (Theme), die gewählte fett.
struct ModelOptionRow: View {
  let name: String
  let selected: Bool
  let action: () -> Void
  /// Nur für Vorschauen: zeigt die Zeile so, als läge die Maus darauf.
  var previewHover = false
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      Text(name).font(.system(size: 13, weight: selected ? .semibold : .regular))
        .foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover || previewHover ? Theme.surface3 : .clear))
    }
    .buttonStyle(.plain)
    .onHover { hover = $0 }
  }
}

/// Eine Notion-Quelle in der Einstellungsliste: Name, Kategorie, Link (sofort gespeichert).
struct NotionSourceRow: View {
  let source: NotionSource
  let onUpdate: (_ name: String?, _ category: NotionSourceCategory?, _ link: String?) -> Void
  let onRemove: () -> Void
  @State private var name: String
  @State private var link: String
  @Environment(\.tabySnapshot) private var snapshot

  init(source: NotionSource, onUpdate: @escaping (String?, NotionSourceCategory?, String?) -> Void,
       onRemove: @escaping () -> Void) {
    self.source = source
    self.onUpdate = onUpdate
    self.onRemove = onRemove
    _name = State(initialValue: source.name)
    _link = State(initialValue: source.link)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        RuhigField(placeholder: "Name", text: $name, icon: "pencil", showsReturn: false) { EmptyView() }
          .onChange(of: name) { _, v in onUpdate(v, nil, nil) }
        Button("✕", action: onRemove)
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
      HStack(spacing: 4) {
        Text("Art:").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        ForEach(NotionSourceCategory.allCases, id: \.self) { c in
          ChoiceChip(text: c.title, selected: source.category == c) { onUpdate(nil, c, nil) }
        }
      }
      Text("Der Name oben ist der Chip im Notion-Reiter – eigener Name oder, nach dem Einfügen des Links, der Titel aus Notion. Die Art bestimmt nur, wie die Quelle gelesen wird.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      RuhigField(placeholder: "Notion-Link oder ID", text: $link, icon: "link", showsReturn: false) { EmptyView() }
        .onChange(of: link) { _, v in onUpdate(nil, nil, v) }
    }
    .padding(.vertical, 4)
  }
}

/// Zeile der Seitenleiste im eigenen Fenster.
struct SidebarRow: View {
  let title: String
  let symbol: String
  let selected: Bool
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: symbol)
          .font(.system(size: 12))
          .foregroundStyle(selected ? Theme.text : Theme.secondary)
          .frame(width: 18)
        Text(title)
          .font(.system(size: 13, weight: selected ? .semibold : .regular))
          .foregroundStyle(selected ? Theme.text : Theme.secondary)
          .lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected || hover ? Theme.surface2 : Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { h in withAnimation(Theme.ease(0.18)) { hover = h } }
  }
}

// MARK: - Notion-Zugänge

/// Regeln der Zugangs-Karten (rein, ohne Dienst). Die Grenzen selbst kommen aus dem Kern (`NotionAccountRules`).
enum NotionAccountLogic {
  /// Neuer Zugang nur, solange der Kern noch Platz hat (höchstens 8).
  static func canAdd(count: Int) -> Bool { count < NotionAccountRules.maxCount }

  /// Der Standard-Zugang ("notion") bleibt immer bestehen.
  static func canRemove(_ account: NotionAccount) -> Bool { account.id != NotionAccount.legacyId }

  /// Name des Zugangs: leer zuerst, dann die Regeln des Kerns (Länge, Steuerzeichen, Doppelte).
  static func nameProblem(_ name: String, others: [String]) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return "Gib dem Notion-Zugang einen Namen." }
    return NotionAccountRules.nameProblem(trimmed, others: others)
  }

  /// Umbenennen: die anderen Zugänge (ohne diesen) dürfen den Namen nicht schon haben.
  static func renameProblem(_ name: String, account: NotionAccount, accounts: [NotionAccount]) -> String? {
    nameProblem(name, others: accounts.filter { $0.id != account.id }.map(\.name))
  }

  /// Anlegen: Platz, Name, Kategorie aus den Einstellungen und ein nicht leerer Zugangscode.
  /// nil = gilt. Der Code wird hier nur geprüft, nie gespeichert.
  static func addProblem(name: String, categoryId: String, token: String,
                         accounts: [NotionAccount], defs: [TaskCategoryDef]) -> String? {
    guard canAdd(count: accounts.count) else {
      return "Höchstens \(NotionAccountRules.maxCount) Notion-Zugänge. Lösche erst einen, um einen neuen anzulegen."
    }
    if let problem = nameProblem(name, others: accounts.map(\.name)) { return problem }
    if categoryId.isEmpty { return "Wähle eine Kategorie, zu der der Zugang gehören soll." }
    if let problem = NotionAccountRules.categoryProblem(categoryId, defs: defs) { return problem }
    if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Der Zugangscode fehlt." }
    return nil
  }
}

/// Ein Notion-Zugang in der Einstellungsliste: Name (inline), „Gehört zu“, Verbindung, eigene Quellen.
/// Der Zugangscode liegt nur in einem lokalen Feld und geht direkt an den Dienst.
struct NotionAccountBlock: View {
  let account: NotionAccount
  let accounts: [NotionAccount]
  let categories: [TaskCategoryDef]
  let connected: Bool
  /// Standard-Zugang: seine bisherigen Verbindungs-Wege statt des Code-Feldes.
  let legacyControls: AnyView?
  let sources: AnyView
  @EnvironmentObject var model: AppModel
  @State private var renaming = false
  @State private var nameDraft = ""
  @State private var replacing = false
  @State private var code = ""
  @State private var busy = false
  @State private var removing = false
  @State private var message: (ok: Bool, text: String)?

  private var categoryName: String { categories.first { $0.id == account.categoryId }?.name ?? "ohne Kategorie" }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      FieldRow(label: "Gehört zu:", info: "Aufgaben aus diesem Zugang erscheinen nur in der Kategorie \(categoryName).") {
        WrapLayout(spacing: 4) {
          ForEach(categories) { c in
            ChoiceChip(text: c.name, selected: c.id == account.categoryId) { assign(c.id) }
          }
        }
      }
      HStack(spacing: 6) {
        RuhigDot(kind: connected ? .accent : .warn)
        Text(connected ? "Verbunden" : "Zugangscode fehlt")
          .font(.system(size: 12)).foregroundStyle(Theme.secondary)
      }
      if let legacyControls {
        legacyControls
      } else {
        codeField
      }
      sources
      if NotionAccountLogic.canRemove(account) {
        HStack {
          Button("Zugang entfernen") { removing = true }
            .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          Spacer(minLength: 0)
        }
      }
      if let message {
        Banner(symbol: message.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", text: message.text,
               tint: message.ok ? Theme.accent : Theme.warn)
      }
    }
    .padding(.vertical, 8)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    .confirmationDialog("Aufgaben behalten oder löschen?", isPresented: $removing, titleVisibility: .visible) {
      Button("Behalten") { remove(deleteTasks: false) }
      Button("Aufgaben löschen", role: .destructive) { remove(deleteTasks: true) }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Behalten: Die Aufgaben bleiben in Lumi, nur die Verbindung zu Notion fällt weg. "
        + "Aufgaben löschen: Die Aufgaben dieses Zugangs werden auch gelöscht. "
        + "Der Zugangscode und die Quellen gehen in beiden Fällen.")
    }
  }

  @ViewBuilder private var header: some View {
    HStack(spacing: 6) {
      if renaming {
        RuhigField(placeholder: "Name", text: $nameDraft, icon: "pencil", showsReturn: false, onSubmit: { rename() }) { EmptyView() }
          .onExitCommand { renaming = false }
          .accessibilityLabel("Name des Notion-Zugangs")
        Button("Speichern") { rename() }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      } else {
        Text(account.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
        Button { nameDraft = account.name; renaming = true; message = nil } label: { Image(systemName: "pencil") }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .help("Umbenennen")
          .accessibilityLabel("Umbenennen")
      }
      Spacer(minLength: 0)
    }
  }

  /// Ohne Code: Feld und „Verbinden“. Mit Code: „Code ersetzen“ öffnet dasselbe Feld.
  @ViewBuilder private var codeField: some View {
    if connected && !replacing {
      HStack {
        Button("Code ersetzen") { replacing = true; message = nil }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Spacer(minLength: 0)
      }
    } else {
      HStack(spacing: 8) {
        InputCapsule(placeholder: "Notion-Zugangscode", text: $code, secure: true)
        Button { saveCode() } label: {
          if busy { ProgressView().controlSize(.mini) } else { Text("Verbinden") }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .disabled(busy || code.trimmingCharacters(in: .whitespaces).isEmpty)
        if replacing {
          Button("Abbrechen") { replacing = false; code = "" }
            .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        }
      }
    }
  }

  private func rename() {
    let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    if let problem = NotionAccountLogic.renameProblem(name, account: account, accounts: accounts) {
      message = (false, problem)
      return
    }
    renaming = false
    Task {
      let r = await model.services.updateNotionAccount(account.id, name: name, categoryId: nil)
      await model.refresh()
      message = r.isOk ? nil : (false, r.errorMessage ?? "Der Name konnte nicht gespeichert werden.")
    }
  }

  private func assign(_ categoryId: String) {
    guard categoryId != account.categoryId else { return }
    Task {
      let r = await model.services.updateNotionAccount(account.id, name: nil, categoryId: categoryId)
      await model.refresh()
      message = r.isOk ? nil : (false, r.errorMessage ?? "Die Kategorie konnte nicht gespeichert werden.")
    }
  }

  /// Der Code geht nur in den Dienst (Schlüsselbund); danach ist das Feld leer.
  private func saveCode() {
    busy = true
    message = nil
    Task {
      let r = await model.services.setNotionAccountToken(account.id, token: code)
      code = ""
      replacing = false
      await model.refresh()
      busy = false
      message = r.isOk ? (true, "Zugangscode gespeichert.") : (false, r.errorMessage ?? "Fehlgeschlagen.")
    }
  }

  private func remove(deleteTasks: Bool) {
    Task {
      let r = await model.services.removeNotionAccount(account.id, deleteTasks: deleteTasks)
      await model.refresh()
      if !r.isOk { message = (false, r.errorMessage ?? "Der Zugang konnte nicht entfernt werden.") }
    }
  }
}

/// „+ Notion-Zugang“: Formular für einen neuen Zugang mit eigenem Zugangscode (höchstens 8).
struct NotionAccountAdder: View {
  let accounts: [NotionAccount]
  let categories: [TaskCategoryDef]
  @EnvironmentObject var model: AppModel
  @State private var adding: Bool
  @State private var name = ""
  @State private var categoryId = ""
  @State private var code = ""
  @State private var busy = false
  @State private var message: String?

  /// `startOpen` zeigt das Formular gleich (Vorschau und Prüfungen).
  init(accounts: [NotionAccount], categories: [TaskCategoryDef], startOpen: Bool = false) {
    self.accounts = accounts
    self.categories = categories
    _adding = State(initialValue: startOpen)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if adding {
        form
      } else {
        Button { adding = true; message = nil } label: { Text("+ Notion-Zugang") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          .disabled(!NotionAccountLogic.canAdd(count: accounts.count))
      }
      if !NotionAccountLogic.canAdd(count: accounts.count) {
        Text("Höchstens \(NotionAccountRules.maxCount) Notion-Zugänge.")
          .font(.system(size: 11)).foregroundStyle(Theme.secondary)
      }
      if let message {
        Banner(symbol: "exclamationmark.triangle.fill", text: message)
      }
    }
  }

  private var form: some View {
    VStack(alignment: .leading, spacing: 8) {
      FieldRow(label: "Name") {
        InputCapsule(placeholder: "z. B. Privat", text: $name)
      }
      FieldRow(label: "Gehört zu:") {
        WrapLayout(spacing: 4) {
          ForEach(categories) { c in
            ChoiceChip(text: c.name, selected: c.id == categoryId) { categoryId = c.id }
          }
        }
      }
      FieldRow(label: "Zugangscode", info: "So geht’s: In Notion unter „Meine Integrationen“ eine neue Integration anlegen und ihren Zugangscode hier einfügen. "
        + "Danach die Datenbank oder Seite in Notion über „Verbindungen“ für diese Integration freigeben.") {
        InputCapsule(placeholder: "Notion-Zugangscode", text: $code, secure: true)
      }
      HStack(spacing: 8) {
        Button { add() } label: {
          if busy { ProgressView().controlSize(.mini) } else { Text("Anlegen") }
        }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .disabled(busy)
        Button("Abbrechen") { adding = false; name = ""; categoryId = ""; code = ""; message = nil }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
    }
    .padding(.vertical, 8)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
  }

  private func add() {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if let problem = NotionAccountLogic.addProblem(name: trimmed, categoryId: categoryId, token: code,
                                                   accounts: accounts, defs: categories) {
      message = problem
      return
    }
    busy = true
    message = nil
    Task {
      let r = await model.services.addNotionAccount(name: trimmed, categoryId: categoryId, token: code)
      code = ""
      busy = false
      await model.refresh()
      if r.isOk {
        adding = false
        name = ""
        categoryId = ""
      } else {
        message = r.errorMessage ?? "Der Zugang konnte nicht angelegt werden."
      }
    }
  }
}
