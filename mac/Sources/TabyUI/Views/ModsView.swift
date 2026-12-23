// Reiter "Mods" (Paket 3): Bibliothek mit Kurzbefehl- und Skript-Mods.
// Einschalten = Freigabe der aktuellen Fassung samt Rechten; bei Skript-Mods
// sieht man vorher Rechte und Code. Teilen per `.tabymod`-Datei.
import AppKit
import SwiftUI
import TabyCore

enum ModsLogic {
  enum Status: Equatable { case active, off, needsApproval }

  static func status(_ m: ModInfo) -> Status {
    if m.enabled && m.approved { return .active }
    if m.enabled && !m.approved { return .needsApproval }
    return .off
  }

  static func statusText(_ s: Status) -> String {
    switch s {
    case .active: "Aktiv"
    case .off: "Aus"
    case .needsApproval: "Neue Fassung – Freigabe nötig"
    }
  }

  static func triggerText(_ t: ModTrigger) -> String {
    switch t {
    case .focusStarted: "bei Fokus-Start"
    case .focusFinished: "nach dem Fokus"
    case .dayStarted: "beim Briefing"
    case .dayEnded: "beim Tagesabschluss"
    case .hourly: "stündlich"
    }
  }

  /// Was der Nutzer beim Einschalten freigibt (deutsch, für die Freigabe-Karte).
  static func grants(_ m: ModManifest) -> [String] {
    switch m.kind {
    case .shortcut:
      return ["Kurzbefehl „\(m.shortcutName ?? m.name)“ ausführen (kann alles, was der Kurzbefehl kann)"]
    case .script:
      let warning = ModPermission.exfiltrationWarning(m.permissions).map { [$0] } ?? []
      return (m.permissions.isEmpty ? ["Keine besonderen Rechte"] : m.permissions.map(ModPermission.describe)) + warning
    case .skill:
      let tools = m.tools ?? []
      return ["Anleitung ans Modell schicken"] + (tools.isEmpty ? ["Nur lesende Werkzeuge"] : tools.map { "Werkzeug „\($0)“" })
    }
  }

  /// Ab vier Mods trennt der Reiter „Meine Mods“ und „Bibliothek“.
  static func splitView(_ count: Int) -> Bool { count > 3 }

  /// Frisch hinzugefügt: noch nie freigegeben und aus.
  static func isNew(_ m: ModInfo) -> Bool { !m.approved && !m.enabled }

  static func sorted(_ mods: [ModInfo]) -> [ModInfo] {
    mods.sorted { a, b in
      let ra = rank(status(a)), rb = rank(status(b))
      return ra != rb ? ra < rb : a.manifest.name.localizedCaseInsensitiveCompare(b.manifest.name) == .orderedAscending
    }
  }

  private static func rank(_ s: Status) -> Int {
    switch s {
    case .needsApproval: 0
    case .active: 1
    case .off: 2
    }
  }
}

struct ModsView: View {
  let state: AppState
  /// In „Erweiterungen › Mods“: ohne Skills (die haben ihren Reiter), ohne eigenen Scrollbereich und ohne eigene Rückgängig-Leiste.
  var embedded = false
  /// Eingebettet: „Skill ohne Code anlegen“ öffnet das Formular im Reiter Skills.
  var onNewSkill: (() -> Void)? = nil
  @EnvironmentObject private var model: AppModel
  @State private var adding = false
  @State private var addingSkill = false
  @StateObject private var skillForm = SkillsPageModel(mode: .new)
  @State private var message: (ok: Bool, text: String)?
  @State private var reviewing: String?
  @State private var catalog: [CatalogMod] = []
  @State private var showLibrary = false

  /// Die Mods dieser Ansicht: eingebettet ohne Skills.
  private var mods: [ModInfo] { embedded ? state.mods.filter { $0.manifest.kind != .skill } : state.mods }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text("Mods erweitern Lumi um Kurzbefehle und Werkzeuge. Skills sind Anleitungen für das Modell.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Menu {
          Button("Aus Kurzbefehl …") { withAnimation(Theme.ease(0.32)) { adding.toggle() } }
          Button("Mod importieren …") { importMod() }
          Button("Skill ohne Code anlegen") {
            if let onNewSkill { onNewSkill() } else { withAnimation(Theme.ease(0.32)) { addingSkill.toggle() } }
          }
        } label: {
          Label("Hinzufügen", systemImage: "plus")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .foregroundStyle(Theme.accent)
        .help("Mod aus Kurzbefehl, importieren (.tabymod) oder Skill anlegen")
        .accessibilityLabel("Hinzufügen")
      }
      if let m = message {
        Banner(symbol: m.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill", text: m.text,
               tint: m.ok ? Theme.accent : Theme.warn)
      }
      scrolled {
        VStack(alignment: .leading, spacing: 22) {
          if adding { AddShortcutModForm { done in withAnimation(Theme.ease(0.32)) { adding = !done } } }
          if addingSkill { NewSkillForm(skills: skillForm, mods: state.mods, stopped: model.stop.locked) }
          if mods.isEmpty && !adding && !addingSkill {
            EmptyState(symbol: "puzzlepiece.extension", title: "Noch keine Mods",
                       subtitle: "Füge einen Mod aus einem Kurzbefehl hinzu oder sag im Chat: „Bau mir einen Mod, der…“")
          }
          if !mods.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
              RuhigCap(text: "Installiert", count: mods.count).padding(.bottom, 6)
              ForEach(ModsLogic.sorted(mods)) { m in
                ModCard(mod: m, reviewing: reviewing == m.id,
                        onReview: { withAnimation(Theme.ease(0.32)) { reviewing = reviewing == m.id ? nil : m.id } },
                        onMessage: showMessage)
                  .transition(Theme.rowTransition)
              }
            }
          }
          if !catalog.isEmpty {
            if showLibrary || mods.isEmpty { librarySection }
            else {
              Button("Bibliothek durchsuchen") { withAnimation(Theme.ease(0.32)) { showLibrary = true } }
                .buttonStyle(PillButtonStyle(kind: .secondary))
            }
          }
          Text("Tipp: Im Chat „Bau mir einen Mod, der…“ – Lumi schreibt ihn, du prüfst Rechte und Code und schaltest ihn ein.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .calm(Theme.ease(0.32), value: state.mods)
    .task { let all = await model.services.modCatalog(); catalog = embedded ? all.filter { $0.manifest.kind != .skill } : all }
    .onChange(of: skillForm.mode) { _, m in
      guard m == .list else { return }
      withAnimation(Theme.ease(0.32)) { addingSkill = false }
      if let t = skillForm.toast { showMessage(t.ok, t.text); skillForm.toast = nil }
    }
    .safeAreaInset(edge: .bottom) {
      if !embedded, let label = model.undoBannerLabel, ViewSupportLogic.undoVisible(label) {
        UndoBanner(label: label).transition(.opacity)
      }
    }
  }

  /// Mit eigenem Scrollbereich in der Schiene; eingebettet scrollt die Seite.
  @ViewBuilder private func scrolled<C: View>(@ViewBuilder _ content: @escaping () -> C) -> some View {
    if embedded { content() } else { CappedScroll(maxHeight: 300) { content() } }
  }

  /// Fertige Mods zum Hinzufügen; erscheinen installiert in der Liste darüber (ausgeschaltet).
  @ViewBuilder private var librarySection: some View {
    if !catalog.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        RuhigCap(text: "Bibliothek", count: catalog.count).padding(.bottom, 6)
        ForEach(catalog) { entry in
          CatalogRow(entry: entry, installed: state.mods.contains { $0.id == entry.id }, onMessage: showMessage)
        }
      }
    }
  }

  private func showMessage(_ ok: Bool, _ text: String) {
    withAnimation(Theme.ease(0.32)) { message = (ok, text) }
  }

  private func importMod() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.message = "Mod-Datei (.tabymod) wählen"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      let r = await model.services.importMod(from: url.path)
      await model.refresh()
      switch r {
      case .ok(let m): message = (true, "„\(m.manifest.name)“ importiert – prüfen und einschalten.")
      case .failure(_, let e): message = (false, e)
      }
    }
  }
}

/// Eintrag der Bibliothek: Name, Beschreibung, Rechte und Auslöser; „Hinzufügen“ legt ihn ausgeschaltet an.
struct CatalogRow: View {
  let entry: CatalogMod
  let installed: Bool
  let onMessage: (Bool, String) -> Void
  @EnvironmentObject private var model: AppModel
  @State private var busy = false

  private var m: ModManifest { entry.manifest }

  var body: some View {
    RuhigRow(minHeight: 44) {
      VStack(alignment: .leading, spacing: 2) {
        Text(m.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Text(m.description).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
        Text("Darf: " + ModsLogic.grants(m).joined(separator: " · ")
             + (m.triggers.isEmpty ? "" : "  ·  Läuft: " + m.triggers.map(ModsLogic.triggerText).joined(separator: ", ")))
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.vertical, 6)
      Spacer(minLength: 4)
      if installed {
        RuhigMeta(text: "Installiert", dot: .accent)
      } else {
        Button("Hinzufügen") { add() }
          .buttonStyle(RuhigLinkStyle())
          .disabled(busy)
      }
    }
  }

  private func add() {
    busy = true
    Task {
      let r = await model.services.installCatalogMod(entry.id)
      await model.refresh()
      busy = false
      if case .failure(_, let e) = r {
        onMessage(false, e)
      } else {
        onMessage(true, "„\(m.name)“ hinzugefügt – prüfen und freigeben, dann einschalten.")
        model.react(.itemAdded)
      }
    }
  }
}

private struct ModCard: View {
  let mod: ModInfo
  let reviewing: Bool
  let onReview: () -> Void
  let onMessage: (Bool, String) -> Void
  @EnvironmentObject private var model: AppModel
  @State private var busy = false
  @State private var testOutput: String?
  @State private var confirmRemove = false

  private var status: ModsLogic.Status { ModsLogic.status(mod) }
  private var m: ModManifest { mod.manifest }

  /// Zweite Zeile: Beschreibung; dritte: Werkzeug, Auslöser und Hinweis auf neue Mods in t3.
  private var tags: String {
    var t: [String] = []
    if ModsLogic.isNew(mod) { t.append("Hinzugefügt – zum Benutzen einschalten") }
    if m.tool != nil { t.append("Werkzeug fürs Modell") }
    t += m.triggers.map(ModsLogic.triggerText)
    return t.joined(separator: " · ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      RuhigRow(minHeight: 44) {
        VStack(alignment: .leading, spacing: 1) {
          Text(m.name).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Text(m.description).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(2)
          if !tags.isEmpty { Text(tags).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1) }
        }
        .padding(.vertical, 6)
        Spacer(minLength: 4)
        if status == .needsApproval { RuhigMeta(text: ModsLogic.statusText(status), dot: .warn) }
        Menu {
          Button("Testen") { test() }.disabled(busy || status != .active)
          Button("Teilen …") { share() }
          Button("Löschen", role: .destructive) { confirmRemove = true }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .disabled(busy)
        .help("Testen, teilen, löschen")
        .accessibilityLabel("Weitere Optionen")
        MiniToggle(isOn: status == .active) { on in
          if on && status != .active { onReview() } else { setEnabled(false) }
        }
      }
      if let e = mod.lastError {
        Text("Letzter Fehler: \(e)").font(.system(size: 12)).foregroundStyle(Theme.warn).lineLimit(2)
      }
      if !(m.settings ?? []).isEmpty { ModSettingsFields(mod: mod, onMessage: onMessage) }
      if reviewing { approval.transition(.move(edge: .top).combined(with: .opacity)) }
      if let out = testOutput {
        Text(out).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
          .lineLimit(4).textSelection(.enabled)
          .padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      }
    }
    .confirmationDialog("Mod löschen?", isPresented: $confirmRemove, titleVisibility: .visible) {
      Button("Löschen", role: .destructive) { remove() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("„\(mod.manifest.name)“ wird entfernt. Rückgängig geht nicht.")
    }
  }

  /// Freigabe-Karte: was der Mod darf, bei Skripten auch der Code.
  private var approval: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Beim Einschalten erlaubst du:").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      ForEach(ModsLogic.grants(m), id: \.self) { g in
        Label(g, systemImage: "checkmark.shield").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      }
      if let code = mod.code {
        Text(code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Theme.secondary)
          .lineLimit(12).textSelection(.enabled)
          .padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      }
      HStack {
        Spacer()
        Button("Abbrechen", action: onReview).buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Freigeben & einschalten") { setEnabled(true) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      }
    }
    .padding(.vertical, 4)
  }

  private func setEnabled(_ on: Bool) {
    busy = true
    Task {
      let r = await model.services.setModEnabled(mod.id, on)
      await model.refresh()
      busy = false
      if case .failure(_, let e) = r { onMessage(false, e) } else if on { onReview(); model.react(.celebrate) }
    }
  }

  private func test() {
    busy = true
    Task {
      let r = await model.services.runMod(mod.id, input: nil)
      busy = false
      withAnimation(Theme.ease(0.32)) {
        switch r {
        case .ok(let out): testOutput = out.isEmpty ? "(keine Ausgabe)" : out
        case .failure(_, let e): testOutput = "Fehler: \(e)"
        }
      }
      await model.refresh()
    }
  }

  private func share() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Hier speichern"
    panel.message = "Ordner für die Mod-Datei wählen"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      let r = await model.services.exportMod(mod.id, to: url.path)
      switch r {
      case .ok(let path):
        onMessage(true, "Gespeichert: \(path)")
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
      case .failure(_, let e): onMessage(false, e)
      }
    }
  }

  private func remove() {
    busy = true
    Task {
      let r = await model.services.deleteMod(mod.id)
      await model.refresh()
      busy = false
      model.react(r.isOk ? .itemDeleted : .failed(r.errorMessage ?? "Löschen fehlgeschlagen."))
      onMessage(r.isOk, r.isOk ? "Mod gelöscht." : (r.errorMessage ?? "Löschen fehlgeschlagen."))
    }
  }
}

/// Kleiner Schalter, der nur meldet – der Zustand kommt immer vom Kern.
/// Vom Mod deklarierte Einstellungen (Text, Zahl, Ja/Nein). Ändern braucht keine neue Freigabe.
private struct ModSettingsFields: View {
  let mod: ModInfo
  let onMessage: (Bool, String) -> Void
  @EnvironmentObject private var model: AppModel
  @State private var values: [String: String] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(mod.manifest.settings ?? [], id: \.key) { setting in
        HStack(spacing: 8) {
          Text(setting.label).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Spacer(minLength: 4)
          if setting.kind == .toggle {
            Toggle("", isOn: Binding(get: { values[setting.key] == "true" },
                                     set: { save(setting.key, $0 ? "true" : "false") }))
              .labelsHidden()
          } else {
            TextField("", text: Binding(get: { values[setting.key] ?? "" }, set: { values[setting.key] = $0 }))
              .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.text)
              .padding(.horizontal, 10).frame(width: 150, height: 28)
              .background(Capsule().fill(Theme.surface2))
              .onSubmit { save(setting.key, values[setting.key] ?? "") }
          }
        }
      }
    }
    .padding(.vertical, 4)
    .onAppear {
      for setting in mod.manifest.settings ?? [] {
        values[setting.key] = mod.settingValues[setting.key] ?? setting.defaultValue ?? ""
      }
    }
  }

  private func save(_ key: String, _ value: String) {
    values[key] = value
    Task {
      let r = await model.services.setModSetting(mod.id, key: key, value: value)
      if case .failure(_, let e) = r { onMessage(false, e) }
      await model.refresh()
    }
  }
}

/// Schalter ("sw"): Kapsel 34 × 20, an = Akzent. `label` ist die Beschriftung für die Sprachausgabe.
struct MiniToggle: View {
  let isOn: Bool
  var label: String? = nil
  let onChange: (Bool) -> Void
  var body: some View {
    Button { onChange(!isOn) } label: {
      Capsule().fill(isOn ? Theme.accent : Theme.surface3)
        .frame(width: 34, height: 20)
        .overlay(alignment: isOn ? .trailing : .leading) {
          Circle().fill(.white).frame(width: 16, height: 16).padding(2)
        }
        .calm(Theme.ease(0.32), value: isOn)
    }
    .buttonStyle(.plain)
    .help(label ?? (isOn ? "Ausschalten" : "Prüfen & einschalten"))
    .accessibilityLabel(label ?? (isOn ? "Ausschalten" : "Prüfen und einschalten"))
    .accessibilityValue(label == nil ? "" : (isOn ? "an" : "aus"))
    .accessibilityAddTraits(.isButton)
  }
}

/// Neuer Kurzbefehl-Mod: Kurzbefehl wählen, Beschreibung, wann er läuft.
private struct AddShortcutModForm: View {
  let onDone: (Bool) -> Void
  @EnvironmentObject private var model: AppModel
  @State private var shortcuts: [String] = []
  @State private var selected = ""
  @State private var description = ""
  @State private var asTool = true
  @State private var triggers: Set<ModTrigger> = []
  @State private var error: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      RuhigCap(text: "Kurzbefehl als Mod")
      if shortcuts.isEmpty {
        Text(error ?? "Lade Kurzbefehle…").font(.system(size: 12)).foregroundStyle(error == nil ? Theme.tertiary : Theme.warn)
      } else {
        CappedScroll(maxHeight: 96) {
          WrapLayout(spacing: 4) {
            ForEach(shortcuts, id: \.self) { s in
              ChoiceChip(text: s, selected: selected == s) {
                selected = s
                if description.isEmpty { description = s }
              }
            }
          }
        }
      }
      RuhigField(placeholder: "Was macht er? (z. B. „Schaltet Nicht stören ein“)", text: $description, icon: "pencil", showsReturn: false) { EmptyView() }
      PillToggle(title: "Lumi darf ihn im Chat benutzen", isOn: $asTool)
      HStack(spacing: 4) {
        Text("Automatisch:").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        ForEach(ModTrigger.allCases, id: \.self) { t in
          ChoiceChip(text: ModsLogic.triggerText(t), selected: triggers.contains(t)) {
            if triggers.contains(t) { triggers.remove(t) } else { triggers.insert(t) }
          }
        }
      }
      HStack {
        Spacer()
        Button("Abbrechen") { onDone(true) }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Hinzufügen") { add() }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(selected.isEmpty)
      }
    }
    .task {
      switch await model.services.listShortcuts() {
      case .ok(let list): shortcuts = list; if list.isEmpty { error = "Keine Kurzbefehle gefunden. Leg einen in der App „Kurzbefehle“ an." }
      case .failure(_, let e): error = e
      }
    }
  }

  private func add() {
    Task {
      let r = await model.services.createShortcutMod(
        shortcutName: selected, description: description.isEmpty ? selected : description, asTool: asTool,
        triggers: ModTrigger.allCases.filter { triggers.contains($0) })
      await model.refresh()
      if case .failure(_, let e) = r { error = e } else { model.react(.itemAdded); onDone(true) }
    }
  }
}
